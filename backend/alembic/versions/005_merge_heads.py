"""Merge the tenancy and permission reconciliation migration branches.

Revision ID: 005_merge
Revises: 005, 005_permissions
"""

from collections.abc import Sequence

# revision identifiers, used by Alembic.
revision: str = "005_merge"
down_revision: tuple[str, str] = ("005", "005_permissions")
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    # Both parent revisions are additive and must be present before revision 006.
    pass


def downgrade() -> None:
    # Merge revisions contain no schema operations.
    pass
