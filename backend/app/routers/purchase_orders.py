from datetime import UTC, date, datetime
from decimal import ROUND_HALF_UP, Decimal

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import func, text
from sqlalchemy.orm import Session

from app.database import get_db
from app.models import POApproval, PurchaseOrder, PurchaseOrderItem, User, Vendor
from app.services.permissions import require_permission
from app.services.transaction_service import TransactionService

router = APIRouter(tags=["Purchase Orders"])

TAX_RATE = Decimal("0.10")
CENT = Decimal("0.01")


class PurchaseOrderItemCreate(BaseModel):
    product_id: int | None = None
    description: str = Field(min_length=1)
    quantity: Decimal = Field(gt=0)
    unit_price: Decimal = Field(gt=0)


class PurchaseOrderCreate(BaseModel):
    vendor_id: int
    items: list[PurchaseOrderItemCreate] = Field(min_length=1)
    expected_delivery_date: date | None = None
    shipping_address: str | None = None


class PurchaseOrderApprove(BaseModel):
    approved: bool
    comments: str | None = None


def _tenant_id(current_user: User) -> int:
    tenant_id = getattr(current_user, "tenant_id", None)
    if tenant_id is None:
        raise HTTPException(
            status_code=403, detail="Authenticated user has no tenant assignment"
        )
    return int(tenant_id)


def _money(value: Decimal) -> Decimal:
    return value.quantize(CENT, rounding=ROUND_HALF_UP)


def generate_po_number(db: Session) -> str:
    """Generate a transaction-safe PO number.

    The transaction-scoped PostgreSQL advisory lock serializes allocation
    across workers. The caller must invoke this inside the transaction that
    inserts the corresponding purchase order, holding the lock until commit
    or rollback.
    """
    db.execute(text("SELECT pg_advisory_xact_lock(731942018)"))
    count = db.query(func.count(PurchaseOrder.id)).scalar() or 0
    return f"PO-{date.today().strftime('%Y%m')}-{count + 1:05d}"


def check_segregation_of_duties(
    db: Session, requester_id: int, approver_id: int | None
) -> bool:
    """Requester cannot approve their own purchase order."""
    if approver_id is not None and requester_id == approver_id:
        return False
    return True


def get_approval_level(total_amount: Decimal) -> int:
    """Determine approval level based on amount thresholds."""
    if total_amount < Decimal("1000"):
        return 1
    if total_amount < Decimal("10000"):
        return 2
    return 3


def _get_po_for_tenant(db: Session, po_id: int, tenant_id: int) -> PurchaseOrder:
    po = (
        db.query(PurchaseOrder)
        .filter(PurchaseOrder.id == po_id, PurchaseOrder.tenant_id == tenant_id)
        .first()
    )
    if po is None:
        raise HTTPException(status_code=404, detail="Purchase order not found")
    return po


@router.post("/")
def create_purchase_order(
    po_data: PurchaseOrderCreate,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_permission("purchase_orders", "create")),
):
    """Create a purchase order for the authenticated user's tenant."""
    tenant_id = _tenant_id(current_user)
    vendor = (
        db.query(Vendor)
        .filter(Vendor.id == po_data.vendor_id, Vendor.tenant_id == tenant_id)
        .first()
    )
    if vendor is None:
        raise HTTPException(status_code=404, detail="Vendor not found")

    with TransactionService.transaction(db):
        po_number = generate_po_number(db)
        line_totals = [
            _money(item.quantity * item.unit_price) for item in po_data.items
        ]
        subtotal = _money(sum(line_totals, Decimal("0")))
        tax_amount = _money(subtotal * TAX_RATE)
        total_amount = _money(subtotal + tax_amount)
        approval_level = get_approval_level(total_amount)

        po = PurchaseOrder(
            tenant_id=tenant_id,
            po_number=po_number,
            vendor_id=vendor.id,
            requester_id=current_user.id,
            subtotal=subtotal,
            tax_amount=tax_amount,
            total_amount=total_amount,
            status="pending_approval",
            approval_level=approval_level,
            expected_delivery_date=po_data.expected_delivery_date,
            shipping_address=po_data.shipping_address,
        )
        db.add(po)
        db.flush()

        for item_data, total_price in zip(po_data.items, line_totals, strict=True):
            db.add(
                PurchaseOrderItem(
                    po_id=po.id,
                    product_id=item_data.product_id,
                    description=item_data.description,
                    quantity=item_data.quantity,
                    unit_price=item_data.unit_price,
                    total_price=total_price,
                )
            )

        TransactionService.log_transaction(
            db=db,
            entity_type="purchase_order",
            entity_id=po.id,
            action="create",
            new_values={"po_number": po_number, "total_amount": str(total_amount)},
            user_id=current_user.id,
            tenant_id=po.tenant_id,
        )
        db.flush()
        return {
            "id": po.id,
            "po_number": po_number,
            "status": po.status,
            "subtotal": str(subtotal),
            "tax_amount": str(tax_amount),
            "total_amount": str(total_amount),
        }


@router.get("/{po_id}")
def get_purchase_order(
    po_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_permission("purchase_orders", "read")),
):
    """Return one purchase order from the caller's tenant only."""
    tenant_id = _tenant_id(current_user)
    po = _get_po_for_tenant(db, po_id, tenant_id)
    return {
        "id": po.id,
        "po_number": po.po_number,
        "vendor_id": po.vendor_id,
        "status": po.status,
        "subtotal": str(po.subtotal),
        "tax_amount": str(po.tax_amount),
        "total_amount": str(po.total_amount),
        "approval_level": po.approval_level,
        "approved_at": po.approved_at,
        "created_at": po.created_at,
    }


@router.post("/{po_id}/approve")
def approve_purchase_order(
    po_id: int,
    approval_data: PurchaseOrderApprove,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_permission("purchase_orders", "update")),
):
    """Approve or reject a purchase order with segregation-of-duties enforcement."""
    tenant_id = _tenant_id(current_user)
    with TransactionService.transaction(db):
        po = _get_po_for_tenant(db, po_id, tenant_id)
        if not check_segregation_of_duties(db, po.requester_id, current_user.id):
            raise HTTPException(
                status_code=403,
                detail="Requester cannot approve their own purchase order",
            )

        now = datetime.now(UTC)
        db.add(
            POApproval(
                po_id=po.id,
                approver_id=current_user.id,
                level=po.approval_level,
                status="approved" if approval_data.approved else "rejected",
                comments=approval_data.comments,
                approved_at=now if approval_data.approved else None,
            )
        )

        if approval_data.approved:
            if po.approval_level <= 1:
                po.status = "approved"
                po.approved_at = now
                po.approver_id = current_user.id
            else:
                po.approval_level -= 1
                po.status = "pending_approval"
        else:
            po.status = "rejected"

        TransactionService.log_transaction(
            db=db,
            entity_type="purchase_order",
            entity_id=po.id,
            action="approve",
            new_values={
                "status": po.status,
                "approved_by": current_user.id,
                "approved": approval_data.approved,
            },
            user_id=current_user.id,
            tenant_id=po.tenant_id,
        )
        db.flush()
        return {
            "id": po.id,
            "status": po.status,
            "approval_level": po.approval_level,
        }


@router.get("/")
def list_purchase_orders(
    skip: int = 0,
    limit: int = 100,
    status_filter: str | None = None,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_permission("purchase_orders", "read")),
):
    """List purchase orders isolated to the caller's tenant."""
    tenant_id = _tenant_id(current_user)
    query = db.query(PurchaseOrder).filter(PurchaseOrder.tenant_id == tenant_id)
    if status_filter:
        query = query.filter(PurchaseOrder.status == status_filter)
    pos = query.order_by(PurchaseOrder.id.desc()).offset(skip).limit(limit).all()
    return [
        {
            "id": po.id,
            "po_number": po.po_number,
            "vendor_id": po.vendor_id,
            "status": po.status,
            "total_amount": str(po.total_amount),
            "created_at": po.created_at,
        }
        for po in pos
    ]
