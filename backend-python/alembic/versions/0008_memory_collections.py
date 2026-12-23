"""Add owner-scoped BEN memory collections.

Revision ID: 0008_memory_collections
Revises: 0007_world
"""
from alembic import op
import sqlalchemy as sa

revision = "0008_memory_collections"
down_revision = "0007_world"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "memory_collections",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("name", sa.String(length=80), nullable=False),
        sa.Column("description", sa.Text(), nullable=True),
        sa.Column("is_favorite", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("legacy_id", sa.String(length=64), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_index(
        "uq_memory_collections_user_legacy",
        "memory_collections",
        ["user_id", "legacy_id"],
        unique=True,
        sqlite_where=sa.text("legacy_id IS NOT NULL"),
        postgresql_where=sa.text("legacy_id IS NOT NULL"),
    )
    op.create_index(
        "ix_memory_collections_user_updated",
        "memory_collections",
        ["user_id", "updated_at", "id"],
    )
    op.create_table(
        "memory_collection_items",
        sa.Column("collection_id", sa.Integer(), sa.ForeignKey("memory_collections.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("memory_id", sa.Integer(), sa.ForeignKey("memories.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_index("ix_memory_collection_items_memory", "memory_collection_items", ["memory_id"])


def downgrade() -> None:
    op.drop_index("ix_memory_collection_items_memory", table_name="memory_collection_items")
    op.drop_table("memory_collection_items")
    op.drop_index("ix_memory_collections_user_updated", table_name="memory_collections")
    op.drop_index("uq_memory_collections_user_legacy", table_name="memory_collections")
    op.drop_table("memory_collections")
