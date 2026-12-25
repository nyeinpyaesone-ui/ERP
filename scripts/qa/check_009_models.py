#!/usr/bin/env python3
"""Static check: every table/column/index created by migration 009 exists in the
SQLAlchemy metadata in ``app.models`` and vice versa for those five tables.

This guards the verified finding where migration 009 created five tables with
no ORM models, so the next ``alembic revision --autogenerate`` emitted
``DROP TABLE`` statements. It runs without a database and is invoked from CI.
"""

from __future__ import annotations

import ast
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "backend"))

from app.models import Base  # noqa: E402

MIGRATION = ROOT / "backend" / "alembic" / "versions" / "009_add_tenancy_support.py"

EXPECTED_TABLES = {
    "vendors": {
        "id",
        "tenant_id",
        "name",
        "contact_email",
        "contact_phone",
        "address",
        "tax_id",
        "payment_terms",
        "is_active",
        "rating",
        "created_at",
        "updated_at",
    },
    "purchase_orders": {
        "id",
        "tenant_id",
        "po_number",
        "vendor_id",
        "requester_id",
        "approver_id",
        "subtotal",
        "tax_amount",
        "total_amount",
        "currency",
        "status",
        "approval_level",
        "approved_at",
        "ordered_at",
        "received_at",
        "expected_delivery_date",
        "actual_delivery_date",
        "shipping_address",
        "created_at",
        "updated_at",
    },
    "purchase_order_items": {
        "id",
        "po_id",
        "product_id",
        "description",
        "quantity",
        "unit_price",
        "total_price",
        "received_quantity",
    },
    "po_approvals": {
        "id",
        "po_id",
        "approver_id",
        "level",
        "status",
        "comments",
        "approved_at",
        "created_at",
    },
    "transaction_logs": {
        "id",
        "transaction_id",
        "entity_type",
        "entity_id",
        "action",
        "old_values",
        "new_values",
        "user_id",
        "tenant_id",
        "status",
        "error_message",
        "created_at",
    },
}

EXPECTED_INDEXES = {
    "vendors": {"ix_vendors_tenant_id"},
    "purchase_orders": {
        "ix_purchase_orders_po_number",
        "ix_purchase_orders_status",
        "ix_purchase_orders_vendor_id",
        "ix_purchase_orders_tenant_id",
    },
    "purchase_order_items": set(),
    "po_approvals": set(),
    "transaction_logs": {
        "ix_transaction_logs_transaction_id",
        "ix_transaction_logs_entity",
        "ix_transaction_logs_tenant_id",
    },
}


def main() -> int:
    errors: list[str] = []
    migration_source = MIGRATION.read_text(encoding="utf-8")
    ast.parse(migration_source, filename=str(MIGRATION))

    for table_name, expected_columns in EXPECTED_TABLES.items():
        table = Base.metadata.tables.get(table_name)
        if table is None:
            errors.append(f"missing ORM model/table: {table_name}")
            continue
        actual_columns = {column.name for column in table.columns}
        if actual_columns != expected_columns:
            errors.append(
                f"{table_name} columns differ: missing={sorted(expected_columns - actual_columns)} "
                f"extra={sorted(actual_columns - expected_columns)}"
            )
        actual_indexes = {index.name for index in table.indexes}
        if actual_indexes != EXPECTED_INDEXES[table_name]:
            errors.append(
                f"{table_name} indexes differ: missing={sorted(EXPECTED_INDEXES[table_name] - actual_indexes)} "
                f"extra={sorted(actual_indexes - EXPECTED_INDEXES[table_name])}"
            )
        if f'"{table_name}"' not in migration_source:
            errors.append(f"migration 009 does not mention {table_name}")

    tenants = Base.metadata.tables.get("tenants")
    if tenants is None:
        errors.append("missing ORM model/table: tenants")
    elif "ix_tenants_id" in {index.name for index in tenants.indexes}:
        errors.append(
            "tenants.id must not create ix_tenants_id (migration 009 creates no such index)"
        )

    if errors:
        for error in errors:
            print(f"ERROR: {error}", file=sys.stderr)
        return 1
    print("Migration 009 / ORM model drift check passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
