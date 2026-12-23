from datetime import datetime

from sqlalchemy import (
    CheckConstraint,
    DateTime,
    ForeignKey,
    Integer,
    String,
    UniqueConstraint,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column, synonym

from app.models.base import Base


class CoinTransaction(Base):
    __tablename__ = "coin_transactions"
    __table_args__ = (
        UniqueConstraint(
            "from_user",
            "idempotency_key",
            name="uq_coin_transactions_sender_idempotency",
        ),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    from_user: Mapped[int | None] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), nullable=True, index=True)
    to_user: Mapped[int | None] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), nullable=True, index=True)
    amount: Mapped[int] = mapped_column(Integer, nullable=False)
    type: Mapped[str] = mapped_column(String(32), nullable=False)
    idempotency_key: Mapped[str | None] = mapped_column(String(128), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())


class CoinLedger(Base):
    __tablename__ = "coin_ledger"
    __table_args__ = (
        CheckConstraint("amount <> 0", name="ck_coin_ledger_amount_nonzero"),
        CheckConstraint(
            "entry_type IN ('purchase','refund','adjustment')",
            name="ck_coin_ledger_entry_type",
        ),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True)
    amount: Mapped[int] = mapped_column(Integer, nullable=False)
    entry_type: Mapped[str] = mapped_column(String(16), nullable=False)
    reference_type: Mapped[str] = mapped_column(String(48), nullable=False)
    reference_id: Mapped[int] = mapped_column(Integer, nullable=False)
    idempotency_key: Mapped[str] = mapped_column(String(160), nullable=False, unique=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())

    # Internal compatibility for callers migrating from the first API draft.
    delta = synonym("amount")
    transaction_type = synonym("entry_type")


class CreatorEarningsLedger(Base):
    __tablename__ = "creator_earnings_ledger"
    __table_args__ = (
        CheckConstraint("quantity BETWEEN 1 AND 99", name="ck_creator_earnings_quantity"),
        CheckConstraint("gross_coin_amount > 0", name="ck_creator_earnings_gross"),
        CheckConstraint(
            "status IN ('pending','settled','reversed','legacy')",
            name="ck_creator_earnings_status",
        ),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    live_gift_id: Mapped[int] = mapped_column(ForeignKey("live_gifts.id", ondelete="CASCADE"), nullable=False, unique=True)
    creator_user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True)
    sender_user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), nullable=False)
    live_id: Mapped[int] = mapped_column(ForeignKey("lives.id", ondelete="CASCADE"), nullable=False, index=True)
    gift_key: Mapped[str] = mapped_column(String(48), nullable=False)
    quantity: Mapped[int] = mapped_column(Integer, nullable=False, default=1, server_default="1")
    gross_coin_amount: Mapped[int] = mapped_column(Integer, nullable=False)
    status: Mapped[str] = mapped_column(String(16), nullable=False, default="pending", server_default="pending")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())


class CoinPurchase(Base):
    __tablename__ = "coin_purchases"
    __table_args__ = (
        UniqueConstraint("store", "provider_transaction_id", name="uq_coin_purchases_store_transaction"),
        UniqueConstraint("store", "purchase_token_hash", name="uq_coin_purchases_store_token_hash"),
        CheckConstraint("store IN ('apple','google')", name="ck_coin_purchases_store"),
        CheckConstraint("coin_amount > 0", name="ck_coin_purchases_coin_amount"),
        CheckConstraint("quantity BETWEEN 1 AND 100", name="ck_coin_purchases_quantity"),
        CheckConstraint(
            "status IN ('credited','refunded','revoked')",
            name="ck_coin_purchases_status",
        ),
        CheckConstraint(
            "consumption_status IN ('not_required','pending','completed')",
            name="ck_coin_purchases_consumption",
        ),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True)
    store: Mapped[str] = mapped_column(String(16), nullable=False)
    product_id: Mapped[str] = mapped_column(String(160), nullable=False)
    provider_transaction_id: Mapped[str] = mapped_column(String(255), nullable=False)
    purchase_token_hash: Mapped[str] = mapped_column(String(64), nullable=False)
    coin_amount: Mapped[int] = mapped_column(Integer, nullable=False)
    quantity: Mapped[int] = mapped_column(Integer, nullable=False, default=1, server_default="1")
    status: Mapped[str] = mapped_column(String(16), nullable=False, default="credited", server_default="credited")
    environment: Mapped[str | None] = mapped_column(String(32), nullable=True)
    consumption_status: Mapped[str] = mapped_column(String(16), nullable=False, default="not_required", server_default="not_required")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())
    verified_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())


class LiveGiftCatalog(Base):
    __tablename__ = "live_gift_catalog"

    gift_key: Mapped[str] = mapped_column(String(48), primary_key=True)
    title: Mapped[str] = mapped_column(String(80), nullable=False)
    coin_cost: Mapped[int] = mapped_column(Integer, nullable=False)
    enabled: Mapped[bool] = mapped_column(nullable=False, default=True, server_default="true")
