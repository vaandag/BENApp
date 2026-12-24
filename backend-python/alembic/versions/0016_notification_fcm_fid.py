"""Add explicit target type for push registration tokens.

Revision ID: 0016_notification_fcm_fid
Revises: 0015_notification_push_delivery
"""
from alembic import op
import sqlalchemy as sa

revision = "0016_notification_fcm_fid"
down_revision = "0015_notification_push_delivery"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        "notification_devices",
        sa.Column("push_token_type", sa.String(length=16), nullable=True),
    )


def downgrade() -> None:
    op.drop_column("notification_devices", "push_token_type")
