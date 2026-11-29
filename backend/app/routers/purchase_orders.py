"""Tenant-scoped purchase-order API.

This router uses the synchronous SQLAlchemy session configured by app.database.
Every operation derives tenant ownership from the authenticated database user;
request headers are never treated as proof of tenant membership.
"""

from datetime import UTC, date, datetime
from decimal import Decimal
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, Query, status
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.auth import get_current_user, require_admin
from app.database import get_db
from app.models import (
    POApproval,
    PurchaseOrder,
    PurchaseOrderItem,
    Tenant,
    TransactionLog,
    User,
    Vendor,
)

router = APIRouter(prefix="/api/v1/purchase-orders", tags=["Purchase Orders"])


class PurchaseOrderItemCreate(BaseModel):
    # Product association remains disabled until products have tenant ownership.
    product_id: int | None = None
    description: str = Field(min_length=1, max_length=2000)
    quantity: Decimal = Field(gt=0)
    unit_price: Decimal = Field(gt=0)


class PurchaseOrderCreate(BaseModel):
    vendor_id: int
    items: list[PurchaseOrderItemCreate] = Field(min_length=1, max_length=500)
    expected_delivery_date: date | None = None
    shipping_address: str | None = Field(default=None, max_length=2000)


class PurchaseOrderApprove(BaseModel):
    approved: bool
    comments: str | None = Field(default=None, max_length=2000)


def require_tenant_id(current_user: User) -> int:
    tenant_id = current_user.tenant_id
    if tenant_id is None:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="User is not assigned to an active tenant",
        )
    return tenant_id


def generate_po_number() -> str:
    """Generate a collision-resistant identifier without COUNT(*) races."""
    return f"PO-{date.today():%Y%m}-{uuid4().hex.upper()}"


def check_segregation_of_duties(requester_id: int, approver_id: int) -> bool:
    return requester_id != approver_id


def get_approval_level(total_amount: Decimal | float) -> int:
    amount = Decimal(str(total_amount))
    if amount < Decimal("1000"):
        return 1
    if amount < Decimal("10000"):
        return 2
    return 3


def _audit(
    db: Session,
    *,
    tenant_id: int,
    user_id: int,
    entity_id: int,
    action: str,
    values: dict,
) -> None:
    db.add(
        TransactionLog(
            transaction_id=f"purchase_order_{entity_id}_{uuid4().hex}",
            entity_type="purchase_order",
            entity_id=entity_id,
            action=action,
            new_values=values,
            user_id=user_id,
            tenant_id=tenant_id,
            status="completed",
        )
    )


@router.post("/", response_model=dict, status_code=status.HTTP_201_CREATED)
def create_purchase_order(
    po_data: PurchaseOrderCreate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    tenant_id = require_tenant_id(current_user)
    tenant = (
        db.query(Tenant)
        .filter(
            Tenant.id == tenant_id,
            Tenant.is_active.is_(True),
            Tenant.deleted_at.is_(None),
        )
        .first()
    )
    if tenant is None:
        raise HTTPException(status_code=403, detail="Tenant is inactive or unavailable")

    vendor = (
        db.query(Vendor)
        .filter(
            Vendor.id == po_data.vendor_id,
            Vendor.tenant_id == tenant_id,
            Vendor.is_active.is_(True),
        )
        .first()
    )
    if vendor is None:
        raise HTTPException(status_code=404, detail="Vendor not found")

    if any(item.product_id is not None for item in po_data.items):
        raise HTTPException(
            status_code=409,
            detail=(
                "Product links are unavailable until product tenant ownership "
                "is enforced"
            ),
        )

    subtotal = sum(
        (item.quantity * item.unit_price for item in po_data.items),
        start=Decimal("0.00"),
    ).quantize(Decimal("0.01"))
    tax_amount = (subtotal * Decimal("0.10")).quantize(Decimal("0.01"))
    total_amount = subtotal + tax_amount
    po = PurchaseOrder(
        tenant_id=tenant_id,
        po_number=generate_po_number(),
        vendor_id=vendor.id,
        requester_id=current_user.id,
        subtotal=subtotal,
        tax_amount=tax_amount,
        total_amount=total_amount,
        currency=tenant.currency,
        status="pending_approval",
        approval_level=get_approval_level(total_amount),
        expected_delivery_date=po_data.expected_delivery_date,
        shipping_address=po_data.shipping_address,
    )

    try:
        db.add(po)
        db.flush()
        for item_data in po_data.items:
            db.add(
                PurchaseOrderItem(
                    po_id=po.id,
                    product_id=None,
                    description=item_data.description,
                    quantity=item_data.quantity,
                    unit_price=item_data.unit_price,
                    total_price=(item_data.quantity * item_data.unit_price).quantize(
                        Decimal("0.01")
                    ),
                )
            )
        _audit(
            db,
            tenant_id=tenant_id,
            user_id=current_user.id,
            entity_id=po.id,
            action="create",
            values={"po_number": po.po_number, "total_amount": str(total_amount)},
        )
        db.commit()
        db.refresh(po)
    except Exception:
        db.rollback()
        raise

    return {"id": po.id, "po_number": po.po_number, "status": po.status}


@router.get("/{po_id}", response_model=dict)
def get_purchase_order(
    po_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    tenant_id = require_tenant_id(current_user)
    po = (
        db.query(PurchaseOrder)
        .filter(PurchaseOrder.id == po_id, PurchaseOrder.tenant_id == tenant_id)
        .first()
    )
    if po is None:
        raise HTTPException(status_code=404, detail="Purchase order not found")
    return {
        "id": po.id,
        "po_number": po.po_number,
        "vendor_id": po.vendor_id,
        "status": po.status,
        "total_amount": str(po.total_amount),
        "currency": po.currency,
        "approval_level": po.approval_level,
        "created_at": po.created_at,
    }


@router.post("/{po_id}/approve", response_model=dict)
def approve_purchase_order(
    po_id: int,
    approval_data: PurchaseOrderApprove,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_admin),
):
    tenant_id = require_tenant_id(current_user)
    po = (
        db.query(PurchaseOrder)
        .filter(PurchaseOrder.id == po_id, PurchaseOrder.tenant_id == tenant_id)
        .with_for_update()
        .first()
    )
    if po is None:
        raise HTTPException(status_code=404, detail="Purchase order not found")
    if not check_segregation_of_duties(po.requester_id, current_user.id):
        raise HTTPException(
            status_code=403,
            detail="Requester cannot approve their own purchase order",
        )
    if po.status not in {"pending_approval", "draft"}:
        raise HTTPException(
            status_code=409, detail="Purchase order is not awaiting approval"
        )

    try:
        db.add(
            POApproval(
                po_id=po.id,
                approver_id=current_user.id,
                level=po.approval_level,
                status="approved" if approval_data.approved else "rejected",
                comments=approval_data.comments,
                approved_at=(datetime.now(UTC) if approval_data.approved else None),
            )
        )
        if not approval_data.approved:
            po.status = "rejected"
        elif po.approval_level <= 1:
            po.status = "approved"
            po.approver_id = current_user.id
            po.approved_at = datetime.now(UTC)
        else:
            po.approval_level -= 1
            po.status = "pending_approval"

        _audit(
            db,
            tenant_id=tenant_id,
            user_id=current_user.id,
            entity_id=po.id,
            action="approve" if approval_data.approved else "reject",
            values={"status": po.status, "approved_by": current_user.id},
        )
        db.commit()
        db.refresh(po)
    except Exception:
        db.rollback()
        raise
    return {"id": po.id, "status": po.status, "approval_level": po.approval_level}


@router.get("/", response_model=list[dict])
def list_purchase_orders(
    skip: int = Query(default=0, ge=0),
    limit: int = Query(default=100, ge=1, le=500),
    status_filter: str | None = None,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    tenant_id = require_tenant_id(current_user)
    query = db.query(PurchaseOrder).filter(PurchaseOrder.tenant_id == tenant_id)
    if status_filter:
        query = query.filter(PurchaseOrder.status == status_filter)
    orders = (
        query.order_by(PurchaseOrder.created_at.desc()).offset(skip).limit(limit).all()
    )
    return [
        {
            "id": po.id,
            "po_number": po.po_number,
            "vendor_id": po.vendor_id,
            "status": po.status,
            "total_amount": str(po.total_amount),
            "currency": po.currency,
            "created_at": po.created_at,
        }
        for po in orders
    ]
