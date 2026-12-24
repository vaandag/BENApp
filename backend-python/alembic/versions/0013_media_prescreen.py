"""Add automated media prescreen metadata.

Revision ID: 0013_media_prescreen
Revises: 0012_clans
"""
from alembic import op
import sqlalchemy as sa

revision = "0013_media_prescreen"
down_revision = "0012_clans"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        "media_assets",
        sa.Column("moderation_provider", sa.String(length=80), nullable=False, server_default="manual-review"),
    )
    op.add_column(
        "media_assets",
        sa.Column("moderation_flagged", sa.Boolean(), nullable=True),
    )
    op.add_column(
        "media_assets",
        sa.Column("moderation_categories", sa.JSON(), nullable=False, server_default=sa.text("'{}'")),
    )
    op.add_column(
        "media_assets",
        sa.Column("moderation_checked_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.add_column(
        "media_assets",
        sa.Column("moderation_error", sa.String(length=120), nullable=False, server_default=""),
    )


def downgrade() -> None:
    op.drop_column("media_assets", "moderation_error")
    op.drop_column("media_assets", "moderation_checked_at")
    op.drop_column("media_assets", "moderation_categories")
    op.drop_column("media_assets", "moderation_flagged")
    op.drop_column("media_assets", "moderation_provider")
