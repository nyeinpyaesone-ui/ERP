"""Purchase-order model and security regression tests."""

from datetime import date
from decimal import Decimal

import pytest
from fastapi import HTTPException
from sqlalchemy.orm import configure_mappers

from app.models import (
    POApproval,
    PurchaseOrder,
    PurchaseOrderItem,
    Tenant,
    TransactionLog,
    User,
    Vendor,
)
from app.routers.purchase_orders import (
    check_segregation_of_duties,
    generate_po_number,
    get_approval_level,
    require_tenant_id,
)


def test_tenancy_and_purchase_order_mappers_are_valid():
    configure_mappers()

    tenant = Tenant(
        name="Example Company",
        subdomain="example",
        schema_name="tenant_example",
        subscription_start=date(2026, 1, 1),
        subscription_end=date(2027, 1, 1),
    )
    vendor = Vendor(tenant_id=1, name="Example Vendor")
    po = PurchaseOrder(
        tenant_id=1,
        po_number=generate_po_number(),
        vendor_id=1,
        requester_id=1,
        subtotal=Decimal("100.00"),
        tax_amount=Decimal("10.00"),
        total_amount=Decimal("110.00"),
    )
    item = PurchaseOrderItem(
        po_id=1,
        description="Office supplies",
        quantity=Decimal("2"),
        unit_price=Decimal("50"),
        total_price=Decimal("100"),
    )
    approval = POApproval(po_id=1, approver_id=2, level=1, status="pending")
    audit = TransactionLog(
        transaction_id="test-transaction-id",
        entity_type="purchase_order",
        entity_id=1,
        action="create",
        tenant_id=1,
    )

    assert tenant.subdomain == "example"
    assert vendor.tenant_id == po.tenant_id == 1
    assert item.po_id == 1
    assert approval.status == "pending"
    assert audit.entity_type == "purchase_order"


def test_po_number_is_unique_and_well_formed():
    numbers = {generate_po_number() for _ in range(100)}
    assert len(numbers) == 100
    assert all(number.startswith(f"PO-{date.today():%Y%m}-") for number in numbers)


@pytest.mark.parametrize(
    ("amount", "expected"),
    [
        (Decimal("0"), 1),
        (Decimal("999.99"), 1),
        (Decimal("1000"), 2),
        (Decimal("9999.99"), 2),
        (Decimal("10000"), 3),
    ],
)
def test_approval_levels(amount, expected):
    assert get_approval_level(amount) == expected


def test_requester_cannot_approve_own_purchase_order():
    assert check_segregation_of_duties(requester_id=7, approver_id=7) is False
    assert check_segregation_of_duties(requester_id=7, approver_id=8) is True


def test_tenant_id_must_come_from_authenticated_user():
    user = User(id=10, email="user@example.test", tenant_id=42)
    assert require_tenant_id(user) == 42

    unassigned_user = User(id=11, email="unassigned@example.test", tenant_id=None)
    with pytest.raises(HTTPException) as exc:
        require_tenant_id(unassigned_user)
    assert exc.value.status_code == 403
