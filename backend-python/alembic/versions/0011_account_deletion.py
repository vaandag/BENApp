"""Add one-time account deletion confirmation codes.

Revision ID: 0011_account_deletion
Revises: 0010_regions
"""
from alembic import op
import sqlalchemy as sa

revision = "0011_account_deletion"
down_revision = "0010_regions"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "account_deletion_codes",
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("code_hash", sa.Text(), nullable=False),
        sa.Column("attempts", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_index("ix_account_deletion_codes_expires_at", "account_deletion_codes", ["expires_at"])


def downgrade() -> None:
    op.drop_index("ix_account_deletion_codes_expires_at", table_name="account_deletion_codes")
    op.drop_table("account_deletion_codes")
