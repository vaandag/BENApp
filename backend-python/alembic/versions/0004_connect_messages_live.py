"""Add direct messages and live-session signaling tables.

Revision ID: 0004_connect
Revises: 0003_social_connect
"""
from alembic import op
import sqlalchemy as sa

revision = "0004_connect"
down_revision = "0003_social_connect"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "messages",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("sender_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("receiver_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("body", sa.Text(), nullable=False),
        sa.Column("is_read", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("edited_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_index("ix_messages_sender_id", "messages", ["sender_id", "id"])
    op.create_index("ix_messages_receiver_id", "messages", ["receiver_id", "id"])
    op.create_index("ix_messages_pair", "messages", ["sender_id", "receiver_id", "id"])

    op.create_table(
        "lives",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("title", sa.String(length=160), nullable=False),
        sa.Column("place", sa.String(length=200), nullable=False, server_default=""),
        sa.Column("status", sa.String(length=16), nullable=False, server_default="live"),
        sa.Column("viewers", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("host_peer_id", sa.String(length=100), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_index("ix_lives_user_id", "lives", ["user_id", "status"])
    op.create_table(
        "live_peers",
        sa.Column("peer_id", sa.String(length=100), primary_key=True),
        sa.Column("live_id", sa.Integer(), sa.ForeignKey("lives.id", ondelete="CASCADE"), nullable=False),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("role", sa.String(length=12), nullable=False),
        sa.Column("joined_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("last_seen_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_index("ix_live_peers_live_id", "live_peers", ["live_id", "last_seen_at"])
    op.create_index("ix_live_peers_user_id", "live_peers", ["user_id", "live_id"])
    op.create_table(
        "live_signals",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("live_id", sa.Integer(), sa.ForeignKey("lives.id", ondelete="CASCADE"), nullable=False),
        sa.Column("from_peer", sa.String(length=100), nullable=False),
        sa.Column("to_peer", sa.String(length=100), nullable=False),
        sa.Column("kind", sa.String(length=16), nullable=False),
        sa.Column("payload", sa.Text(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_index("ix_live_signals_live_id", "live_signals", ["live_id", "id"])
    op.create_index("ix_live_signals_to_peer", "live_signals", ["live_id", "to_peer", "id"])
    op.create_table(
        "live_gifts",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("live_id", sa.Integer(), sa.ForeignKey("lives.id", ondelete="CASCADE"), nullable=False),
        sa.Column("sender_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("receiver_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("gift_key", sa.String(length=48), nullable=False),
        sa.Column("amount", sa.Integer(), nullable=False),
        sa.Column("idempotency_key", sa.String(length=128), nullable=True),
        sa.Column("quantity", sa.Integer(), nullable=False, server_default="1"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.CheckConstraint("quantity BETWEEN 1 AND 99", name="ck_live_gifts_quantity"),
    )
    op.create_index("ix_live_gifts_live_id", "live_gifts", ["live_id", "id"])
    op.create_index("ix_live_gifts_sender_id", "live_gifts", ["sender_id"])
    op.create_index("ix_live_gifts_receiver_id", "live_gifts", ["receiver_id"])
    op.create_index(
        "uq_live_gifts_sender_request",
        "live_gifts",
        ["sender_id", "idempotency_key"],
        unique=True,
        postgresql_where=sa.text("idempotency_key IS NOT NULL"),
        sqlite_where=sa.text("idempotency_key IS NOT NULL"),
    )

    op.create_table(
        "live_chat_messages",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("live_id", sa.Integer(), sa.ForeignKey("lives.id", ondelete="CASCADE"), nullable=False),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("body", sa.String(length=300), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_index("ix_live_chat_messages_live_id", "live_chat_messages", ["live_id", "id"])


def downgrade() -> None:
    op.drop_index("uq_live_gifts_sender_request", table_name="live_gifts")
    op.drop_index("ix_live_gifts_receiver_id", table_name="live_gifts")
    op.drop_index("ix_live_gifts_sender_id", table_name="live_gifts")
    op.drop_index("ix_live_gifts_live_id", table_name="live_gifts")
    op.drop_table("live_gifts")
    op.drop_index("ix_live_chat_messages_live_id", table_name="live_chat_messages")
    op.drop_table("live_chat_messages")
    op.drop_index("ix_live_signals_to_peer", table_name="live_signals")
    op.drop_index("ix_live_signals_live_id", table_name="live_signals")
    op.drop_table("live_signals")
    op.drop_index("ix_live_peers_user_id", table_name="live_peers")
    op.drop_index("ix_live_peers_live_id", table_name="live_peers")
    op.drop_table("live_peers")
    op.drop_index("ix_lives_user_id", table_name="lives")
    op.drop_table("lives")
    op.drop_index("ix_messages_pair", table_name="messages")
    op.drop_index("ix_messages_receiver_id", table_name="messages")
    op.drop_index("ix_messages_sender_id", table_name="messages")
    op.drop_table("messages")
