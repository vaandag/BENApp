"""Add World region cache, regional rooms and regional chat.

Revision ID: 0010_regions
Revises: 0009_password_recovery
"""
from alembic import op
import sqlalchemy as sa

revision = "0010_regions"
down_revision = "0009_password_recovery"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "world_region_cache",
        sa.Column("lat_bucket", sa.Integer(), primary_key=True),
        sa.Column("lng_bucket", sa.Integer(), primary_key=True),
        sa.Column("region", sa.String(length=160), nullable=False),
        sa.Column("country", sa.String(length=2), nullable=False, server_default="TR"),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_table(
        "regional_rooms",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("slug", sa.String(length=180), nullable=False, unique=True),
        sa.Column("name", sa.String(length=160), nullable=False),
        sa.Column("country", sa.String(length=2), nullable=False, server_default="TR"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_table(
        "regional_messages",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("room_id", sa.Integer(), sa.ForeignKey("regional_rooms.id", ondelete="CASCADE"), nullable=False),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("body", sa.Text(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_index("ix_regional_messages_room_id", "regional_messages", ["room_id", "id"])
    op.create_index("ix_regional_messages_user_id", "regional_messages", ["user_id", "id"])


def downgrade() -> None:
    op.drop_index("ix_regional_messages_user_id", table_name="regional_messages")
    op.drop_index("ix_regional_messages_room_id", table_name="regional_messages")
    op.drop_table("regional_messages")
    op.drop_table("regional_rooms")
    op.drop_table("world_region_cache")
