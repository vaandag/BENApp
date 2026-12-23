"""Add V369-compatible Economy ledgers and progression.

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
        "coin_transactions",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("from_user", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=True),
        sa.Column("to_user", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=True),
        sa.Column("amount", sa.Integer(), nullable=False),
        sa.Column("type", sa.String(length=32), nullable=False),
        sa.Column("idempotency_key", sa.String(length=128), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_index("ix_coin_transactions_from_user", "coin_transactions", ["from_user", "id"])
    op.create_index("ix_coin_transactions_to_user", "coin_transactions", ["to_user", "id"])
    op.create_index(
        "uq_coin_transactions_sender_request",
        "coin_transactions",
        ["from_user", "idempotency_key"],
        unique=True,
        postgresql_where=sa.text("idempotency_key IS NOT NULL"),
        sqlite_where=sa.text("idempotency_key IS NOT NULL"),
    )

    op.create_table(
        "coin_ledger",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("amount", sa.Integer(), nullable=False),
        sa.Column("entry_type", sa.String(length=16), nullable=False),
        sa.Column("reference_type", sa.String(length=48), nullable=False),
        sa.Column("reference_id", sa.Integer(), nullable=False),
        sa.Column("idempotency_key", sa.String(length=160), nullable=False, unique=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.CheckConstraint("amount <> 0", name="ck_coin_ledger_amount_nonzero"),
        sa.CheckConstraint("entry_type IN ('purchase','refund','adjustment')", name="ck_coin_ledger_entry_type"),
    )
    op.create_index("ix_coin_ledger_user_id", "coin_ledger", ["user_id", "id"])

    op.create_table(
        "creator_earnings_ledger",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("live_gift_id", sa.Integer(), sa.ForeignKey("live_gifts.id", ondelete="CASCADE"), nullable=False, unique=True),
        sa.Column("creator_user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("sender_user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("live_id", sa.Integer(), sa.ForeignKey("lives.id", ondelete="CASCADE"), nullable=False),
        sa.Column("gift_key", sa.String(length=48), nullable=False),
        sa.Column("quantity", sa.Integer(), nullable=False),
        sa.Column("gross_coin_amount", sa.Integer(), nullable=False),
        sa.Column("status", sa.String(length=16), nullable=False, server_default="pending"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.CheckConstraint("quantity BETWEEN 1 AND 99", name="ck_creator_earnings_quantity"),
        sa.CheckConstraint("gross_coin_amount > 0", name="ck_creator_earnings_gross"),
        sa.CheckConstraint("status IN ('pending','settled','reversed','legacy')", name="ck_creator_earnings_status"),
    )
    op.create_index("ix_creator_earnings_creator_created", "creator_earnings_ledger", ["creator_user_id", "id"])
    op.create_index("ix_creator_earnings_live", "creator_earnings_ledger", ["live_id"])

    op.create_table(
        "coin_purchases",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("store", sa.String(length=16), nullable=False),
        sa.Column("product_id", sa.String(length=160), nullable=False),
        sa.Column("provider_transaction_id", sa.String(length=255), nullable=False),
        sa.Column("purchase_token_hash", sa.String(length=64), nullable=False),
        sa.Column("coin_amount", sa.Integer(), nullable=False),
        sa.Column("quantity", sa.Integer(), nullable=False, server_default="1"),
        sa.Column("status", sa.String(length=16), nullable=False, server_default="credited"),
        sa.Column("environment", sa.String(length=32), nullable=True),
        sa.Column("consumption_status", sa.String(length=16), nullable=False, server_default="not_required"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("verified_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.UniqueConstraint("store", "provider_transaction_id", name="uq_coin_purchases_store_transaction"),
        sa.UniqueConstraint("store", "purchase_token_hash", name="uq_coin_purchases_store_token_hash"),
        sa.CheckConstraint("store IN ('apple','google')", name="ck_coin_purchases_store"),
        sa.CheckConstraint("coin_amount > 0", name="ck_coin_purchases_coin_amount"),
        sa.CheckConstraint("quantity BETWEEN 1 AND 100", name="ck_coin_purchases_quantity"),
        sa.CheckConstraint("status IN ('credited','refunded','revoked')", name="ck_coin_purchases_status"),
        sa.CheckConstraint("consumption_status IN ('not_required','pending','completed')", name="ck_coin_purchases_consumption"),
    )
    op.create_index("ix_coin_purchases_user_created", "coin_purchases", ["user_id", "id"])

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
    op.drop_index("ix_coin_purchases_user_created", table_name="coin_purchases")
    op.drop_table("coin_purchases")
    op.drop_index("ix_creator_earnings_live", table_name="creator_earnings_ledger")
    op.drop_index("ix_creator_earnings_creator_created", table_name="creator_earnings_ledger")
    op.drop_table("creator_earnings_ledger")
    op.drop_index("ix_coin_ledger_user_id", table_name="coin_ledger")
    op.drop_table("coin_ledger")
    op.drop_index("uq_coin_transactions_sender_request", table_name="coin_transactions")
    op.drop_index("ix_coin_transactions_to_user", table_name="coin_transactions")
    op.drop_index("ix_coin_transactions_from_user", table_name="coin_transactions")
    op.drop_table("coin_transactions")
