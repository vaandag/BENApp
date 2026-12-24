"""Add one-time password recovery codes.

Revision ID: 0009_password_recovery
Revises: 0008_memory_collections
"""
from alembic import op
import sqlalchemy as sa

revision = "0009_password_recovery"
down_revision = "0008_memory_collections"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "password_recovery_codes",
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("code_hash", sa.Text(), nullable=False),
        sa.Column("attempts", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_index("ix_password_recovery_codes_expires_at", "password_recovery_codes", ["expires_at"])


def downgrade() -> None:
    op.drop_index("ix_password_recovery_codes_expires_at", table_name="password_recovery_codes")
    op.drop_table("password_recovery_codes")
