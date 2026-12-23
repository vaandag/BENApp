"""Add encrypted device push tokens and delivery receipts.

Revision ID: 0015_notification_push_delivery
Revises: 0014_media_review_audit
"""
from alembic import op
import sqlalchemy as sa

revision = "0015_notification_push_delivery"
down_revision = "0014_media_review_audit"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        "notification_devices",
        sa.Column("push_provider", sa.String(length=16), nullable=True),
    )
    op.add_column(
        "notification_devices",
        sa.Column("push_token_hash", sa.String(length=64), nullable=True),
    )
    op.add_column(
        "notification_devices",
        sa.Column("push_token_encrypted", sa.Text(), nullable=True),
    )
    op.create_unique_constraint(
        "uq_notification_devices_push_token_hash",
        "notification_devices",
        ["push_token_hash"],
    )
    op.create_table(
        "notification_push_deliveries",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column(
            "notification_id",
            sa.Integer(),
            sa.ForeignKey("notifications.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "device_id",
            sa.Integer(),
            sa.ForeignKey("notification_devices.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("provider", sa.String(length=16), nullable=False),
        sa.Column("status", sa.String(length=16), server_default="pending", nullable=False),
        sa.Column("attempts", sa.Integer(), server_default="0", nullable=False),
        sa.Column("provider_message_id", sa.String(length=255), server_default="", nullable=False),
        sa.Column("last_error", sa.String(length=255), server_default="", nullable=False),
        sa.Column(
            "next_attempt_at",
            sa.DateTime(timezone=True),
            server_default=sa.func.now(),
            nullable=False,
        ),
        sa.Column("last_attempt_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("delivered_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.func.now(),
            nullable=False,
        ),
        sa.UniqueConstraint(
            "notification_id",
            "device_id",
            name="uq_notification_push_delivery",
        ),
    )
    op.create_index(
        "ix_notification_push_delivery_status_created",
        "notification_push_deliveries",
        ["status", "created_at"],
        unique=False,
    )


def downgrade() -> None:
    op.drop_index(
        "ix_notification_push_delivery_status_created",
        table_name="notification_push_deliveries",
    )
    op.drop_table("notification_push_deliveries")
    op.drop_constraint(
        "uq_notification_devices_push_token_hash",
        "notification_devices",
        type_="unique",
    )
    op.drop_column("notification_devices", "push_token_encrypted")
    op.drop_column("notification_devices", "push_token_hash")
    op.drop_column("notification_devices", "push_provider")
