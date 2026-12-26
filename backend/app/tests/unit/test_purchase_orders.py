from datetime import UTC
from decimal import Decimal
from types import SimpleNamespace
from unittest.mock import Mock

import pytest
from fastapi import HTTPException

from app.models import POApproval, PurchaseOrder, TransactionLog, User, Vendor
from app.routers import purchase_orders

pytestmark = pytest.mark.unit


def _user(tenant_id: int | None = 7, user_id: int = 42) -> SimpleNamespace:
    return SimpleNamespace(id=user_id, tenant_id=tenant_id, role="user")


def _po(**overrides) -> SimpleNamespace:
    values = {
        "id": 11,
        "tenant_id": 7,
        "po_number": "PO-202601-00001",
        "vendor_id": 3,
        "requester_id": 42,
        "approver_id": None,
        "subtotal": Decimal("15.02"),
        "tax_amount": Decimal("1.50"),
        "total_amount": Decimal("16.52"),
        "status": "pending_approval",
        "approval_level": 2,
        "approved_at": None,
        "created_at": None,
    }
    values.update(overrides)
    return SimpleNamespace(**values)


def test_requires_non_null_tenant_assignment() -> None:
    with pytest.raises(HTTPException) as error:
        purchase_orders._tenant_id(_user(tenant_id=None))
    assert error.value.status_code == 403


def test_approval_level_thresholds() -> None:
    assert purchase_orders.get_approval_level(Decimal("999.99")) == 1
    assert purchase_orders.get_approval_level(Decimal("1000")) == 2
    assert purchase_orders.get_approval_level(Decimal("9999.99")) == 2
    assert purchase_orders.get_approval_level(Decimal("10000")) == 3


def test_generate_po_number_uses_count() -> None:
    db = Mock()
    db.query.return_value.scalar.return_value = 4
    number = purchase_orders.generate_po_number(db)
    assert number.startswith("PO-")
    assert number.endswith("-00005")
    db.execute.assert_called_once()


def test_generate_po_number_handles_empty_table() -> None:
    db = Mock()
    db.query.return_value.scalar.return_value = None
    assert purchase_orders.generate_po_number(db).endswith("-00001")
    db.execute.assert_called_once()


def test_segregation_of_duties_blocks_requester_and_allows_other() -> None:
    db = Mock()
    assert purchase_orders.check_segregation_of_duties(db, 1, 1) is False
    assert purchase_orders.check_segregation_of_duties(db, 1, 2) is True
    assert purchase_orders.check_segregation_of_duties(db, 1, None) is True


def test_create_purchase_order_calculates_decimal_totals(db: Mock) -> None:
    vendor = SimpleNamespace(id=3, tenant_id=7)
    db.query.return_value.first.return_value = vendor
    db.query.return_value.scalar.return_value = 0
    actor = _user()

    result = purchase_orders.create_purchase_order(
        purchase_orders.PurchaseOrderCreate(
            vendor_id=3,
            items=[
                purchase_orders.PurchaseOrderItemCreate(
                    description="Widget",
                    quantity=Decimal("1.5"),
                    unit_price=Decimal("10.01"),
                )
            ],
        ),
        db,
        actor,
    )

    added = [call.args[0] for call in db.add.call_args_list]
    po = next(item for item in added if isinstance(item, PurchaseOrder))
    line = added[1]
    audit = next(item for item in added if isinstance(item, TransactionLog))

    assert po.tenant_id == 7
    assert po.requester_id == 42
    assert po.subtotal == Decimal("15.02")
    assert po.tax_amount == Decimal("1.50")
    assert po.total_amount == Decimal("16.52")
    assert po.approval_level == 1
    assert line.total_price == Decimal("15.02")
    assert audit.action == "create"
    assert audit.tenant_id == 7
    assert result["total_amount"] == "16.52"
    db.commit.assert_called_once_with()


def test_create_purchase_order_rejects_foreign_vendor(db: Mock) -> None:
    db.query.return_value.first.return_value = None
    with pytest.raises(HTTPException) as error:
        purchase_orders.create_purchase_order(
            purchase_orders.PurchaseOrderCreate(
                vendor_id=99,
                items=[
                    purchase_orders.PurchaseOrderItemCreate(
                        description="Widget",
                        quantity=Decimal("1"),
                        unit_price=Decimal("1"),
                    )
                ],
            ),
            db,
            _user(),
        )
    assert error.value.status_code == 404
    db.add.assert_not_called()
    db.commit.assert_not_called()


def test_list_is_tenant_scoped_and_serializes_rows(db: Mock) -> None:
    db.query.return_value.all.return_value = [_po()]
    rows = purchase_orders.list_purchase_orders(db=db, current_user=_user())
    assert rows[0]["id"] == 11
    assert "tenant_id" not in rows[0]
    filter_args = db.query.return_value.filter.call_args.args
    assert any(
        getattr(getattr(arg, "right", None), "value", None) == 7 for arg in filter_args
    )


def test_get_purchase_order_hides_foreign_tenant(db: Mock) -> None:
    db.query.return_value.first.return_value = None
    with pytest.raises(HTTPException) as error:
        purchase_orders.get_purchase_order(11, db, _user())
    assert error.value.status_code == 404
    db.query.assert_called_once_with(PurchaseOrder)


def test_get_purchase_order_returns_own_tenant(db: Mock) -> None:
    db.query.return_value.first.return_value = _po()
    result = purchase_orders.get_purchase_order(11, db, _user())
    assert result["po_number"] == "PO-202601-00001"
    assert result["total_amount"] == "16.52"


def test_approve_blocks_requester_self_approval(db: Mock) -> None:
    db.query.return_value.first.return_value = _po()
    with pytest.raises(HTTPException) as error:
        purchase_orders.approve_purchase_order(
            11,
            purchase_orders.PurchaseOrderApprove(approved=True),
            db,
            _user(user_id=42),
        )
    assert error.value.status_code == 403
    db.add.assert_not_called()
    db.commit.assert_not_called()
    db.rollback.assert_called_once_with()


def test_approve_decrements_level_then_finalizes_with_utc_timestamp(db: Mock) -> None:
    po = _po(approval_level=2)
    db.query.return_value.first.return_value = po
    approver = _user(user_id=99)

    first = purchase_orders.approve_purchase_order(
        11,
        purchase_orders.PurchaseOrderApprove(approved=True, comments="ok"),
        db,
        approver,
    )
    assert first == {"id": 11, "status": "pending_approval", "approval_level": 1}
    assert po.approved_at is None
    db.commit.assert_called_once_with()

    db.reset_mock()
    db.query.return_value.first.return_value = po
    second = purchase_orders.approve_purchase_order(
        11,
        purchase_orders.PurchaseOrderApprove(approved=True),
        db,
        approver,
    )
    assert second == {"id": 11, "status": "approved", "approval_level": 1}
    assert po.status == "approved"
    assert po.approver_id == 99
    assert po.approved_at is not None
    assert po.approved_at.tzinfo == UTC
    approval = next(
        call.args[0]
        for call in db.add.call_args_list
        if isinstance(call.args[0], POApproval)
    )
    assert approval.status == "approved"
    assert approval.approver_id == 99
    assert approval.level == 1
    db.commit.assert_called_once_with()


def test_rejection_sets_rejected_status(db: Mock) -> None:
    po = _po()
    db.query.return_value.first.return_value = po
    result = purchase_orders.approve_purchase_order(
        11,
        purchase_orders.PurchaseOrderApprove(approved=False, comments="no budget"),
        db,
        _user(user_id=99),
    )
    assert result["status"] == "rejected"
    assert po.approved_at is None


def test_user_model_has_tenant_id() -> None:
    user = User(id=1, tenant_id=7, email="a@example.com", role="user")
    assert user.tenant_id == 7
    vendor = Vendor(id=3, tenant_id=7, name="Acme")
    assert vendor.tenant_id == 7
