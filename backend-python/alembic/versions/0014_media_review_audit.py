"""Record final media moderation review timestamps.

Revision ID: 0014_media_review_audit
Revises: 0013_media_prescreen
"""
from alembic import op
import sqlalchemy as sa

revision = "0014_media_review_audit"
down_revision = "0013_media_prescreen"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        "media_assets",
        sa.Column("reviewed_at", sa.DateTime(timezone=True), nullable=True),
    )


def downgrade() -> None:
    op.drop_column("media_assets", "reviewed_at")
