"""Add moderated private media storage records.

Revision ID: 0005_media
Revises: 0004_connect
"""
from alembic import op
import sqlalchemy as sa

revision = "0005_media"
down_revision = "0004_connect"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "media_assets",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("owner_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("upload_id", sa.String(length=128), nullable=False),
        sa.Column("stored_name", sa.String(length=96), nullable=False, unique=True),
        sa.Column("original_name", sa.String(length=255), nullable=False),
        sa.Column("mime_type", sa.String(length=80), nullable=False),
        sa.Column("byte_size", sa.Integer(), nullable=False),
        sa.Column("sha256", sa.String(length=64), nullable=False),
        sa.Column("status", sa.String(length=16), nullable=False, server_default="pending"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("approved_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("reviewed_by", sa.Integer(), sa.ForeignKey("users.id", ondelete="SET NULL"), nullable=True),
        sa.UniqueConstraint("owner_id", "upload_id", name="uq_media_owner_upload"),
    )
    op.create_index("ix_media_assets_owner_id", "media_assets", ["owner_id", "id"])
    op.create_index("ix_media_assets_status_created", "media_assets", ["status", "created_at"])


def downgrade() -> None:
    op.drop_index("ix_media_assets_status_created", table_name="media_assets")
    op.drop_index("ix_media_assets_owner_id", table_name="media_assets")
    op.drop_table("media_assets")
