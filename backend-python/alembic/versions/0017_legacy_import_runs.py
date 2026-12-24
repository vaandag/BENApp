"""Add an audit marker for one-time offline legacy data imports.

Revision ID: 0017_legacy_import_runs
Revises: 0016_notification_fcm_fid
"""

from alembic import op
import sqlalchemy as sa


revision = "0017_legacy_import_runs"
down_revision = "0016_notification_fcm_fid"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "legacy_import_runs",
        sa.Column("source_inventory_sha256", sa.String(length=64), primary_key=True),
        sa.Column("source_schema_sha256", sa.String(length=64), nullable=False),
        sa.Column("contract_sha256", sa.String(length=64), nullable=False),
        sa.Column("source_total_rows", sa.BigInteger(), nullable=False),
        sa.Column("inserted_rows", sa.BigInteger(), nullable=False),
        sa.Column("skipped_rows", sa.BigInteger(), nullable=False),
        sa.Column(
            "imported_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.func.now(),
        ),
    )


def downgrade() -> None:
    op.drop_table("legacy_import_runs")
