"""Add transactional coin and XP ledgers.

Revision ID: 0006_economy
Revises: 0005_media
"""
from alembic import op
import sqlalchemy as sa

revision = "0006_economy"
down_revision = "0005_media"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "coin_ledger",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("delta", sa.Integer(), nullable=False),
        sa.Column("balance_after", sa.Integer(), nullable=False),
        sa.Column("transaction_type", sa.String(length=32), nullable=False),
        sa.Column("reference_type", sa.String(length=32), nullable=False, server_default=""),
        sa.Column("reference_id", sa.String(length=128), nullable=False, server_default=""),
        sa.Column("idempotency_key", sa.String(length=128), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.UniqueConstraint("user_id", "idempotency_key", name="uq_coin_ledger_user_idempotency"),
    )
    op.create_index("ix_coin_ledger_user_id", "coin_ledger", ["user_id", "id"])

    op.create_table(
        "creator_earnings_ledger",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("creator_user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("sender_user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="SET NULL"), nullable=True),
        sa.Column("live_id", sa.Integer(), sa.ForeignKey("lives.id", ondelete="SET NULL"), nullable=True),
        sa.Column("coin_amount", sa.Integer(), nullable=False),
        sa.Column("creator_amount", sa.Integer(), nullable=False),
        sa.Column("platform_amount", sa.Integer(), nullable=False),
        sa.Column("idempotency_key", sa.String(length=128), nullable=False, unique=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_index("ix_creator_earnings_creator_id", "creator_earnings_ledger", ["creator_user_id", "id"])

    op.create_table(
        "coin_purchases",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("platform", sa.String(length=16), nullable=False),
        sa.Column("product_id", sa.String(length=120), nullable=False),
        sa.Column("transaction_id", sa.String(length=255), nullable=False, unique=True),
        sa.Column("status", sa.String(length=16), nullable=False, server_default="pending"),
        sa.Column("raw_receipt_hash", sa.String(length=64), nullable=False),
        sa.Column("coin_amount", sa.Integer(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_index("ix_coin_purchases_user_id", "coin_purchases", ["user_id", "id"])

    op.create_table(
        "live_gift_catalog",
        sa.Column("gift_key", sa.String(length=48), primary_key=True),
        sa.Column("title", sa.String(length=80), nullable=False),
        sa.Column("coin_cost", sa.Integer(), nullable=False),
        sa.Column("enabled", sa.Boolean(), nullable=False, server_default=sa.true()),
    )

    op.create_table(
        "xp_ledger",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("amount", sa.Integer(), nullable=False),
        sa.Column("reason", sa.String(length=48), nullable=False),
        sa.Column("event_key", sa.String(length=160), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.UniqueConstraint("user_id", "event_key", name="uq_xp_ledger_user_event"),
    )
    op.create_index("ix_xp_ledger_user_id", "xp_ledger", ["user_id", "id"])

    op.create_table(
        "user_badges",
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("badge_key", sa.String(length=80), primary_key=True),
        sa.Column("awarded_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("source", sa.String(length=48), nullable=False, server_default="system"),
    )


def downgrade() -> None:
    op.drop_table("user_badges")
    op.drop_index("ix_xp_ledger_user_id", table_name="xp_ledger")
    op.drop_table("xp_ledger")
    op.drop_table("live_gift_catalog")
    op.drop_index("ix_coin_purchases_user_id", table_name="coin_purchases")
    op.drop_table("coin_purchases")
    op.drop_index("ix_creator_earnings_creator_id", table_name="creator_earnings_ledger")
    op.drop_table("creator_earnings_ledger")
    op.drop_index("ix_coin_ledger_user_id", table_name="coin_ledger")
    op.drop_table("coin_ledger")
