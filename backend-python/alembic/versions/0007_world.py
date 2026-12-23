"""Add BEN World events, featured places and map advertisements.

Revision ID: 0007_world
Revises: 0006_economy
"""
from alembic import op
import sqlalchemy as sa

revision = "0007_world"
down_revision = "0006_economy"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "world_events",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("organizer_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("title", sa.String(length=160), nullable=False),
        sa.Column("description", sa.Text(), nullable=False, server_default=""),
        sa.Column("category", sa.String(length=48), nullable=False),
        sa.Column("venue", sa.String(length=200), nullable=False, server_default=""),
        sa.Column("lat", sa.Float(), nullable=False),
        sa.Column("lng", sa.Float(), nullable=False),
        sa.Column("starts_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("ends_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("status", sa.String(length=16), nullable=False, server_default="pending"),
        sa.Column("moderation_note", sa.Text(), nullable=False, server_default=""),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_index("ix_world_events_organizer_id", "world_events", ["organizer_id"])
    op.create_index("ix_world_events_map", "world_events", ["status", "lat", "lng", "starts_at"])
    op.create_table(
        "world_event_attendees",
        sa.Column("event_id", sa.Integer(), sa.ForeignKey("world_events.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("status", sa.String(length=16), nullable=False, server_default="interested"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_table(
        "world_event_chat_messages",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("event_id", sa.Integer(), sa.ForeignKey("world_events.id", ondelete="CASCADE"), nullable=False),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("body", sa.String(length=500), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_index("ix_world_event_chat_event_id", "world_event_chat_messages", ["event_id", "id"])
    op.create_index("ix_world_event_chat_user_id", "world_event_chat_messages", ["user_id"])
    op.create_table(
        "world_event_reports",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("event_id", sa.Integer(), sa.ForeignKey("world_events.id", ondelete="CASCADE"), nullable=False),
        sa.Column("reporter_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("reason", sa.String(length=32), nullable=False),
        sa.Column("details", sa.Text(), nullable=False, server_default=""),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_index("ix_world_event_reports_event_id", "world_event_reports", ["event_id"])
    op.create_index("ix_world_event_reports_reporter_id", "world_event_reports", ["reporter_id"])
    op.create_table(
        "featured_places",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("title", sa.String(length=160), nullable=False),
        sa.Column("description", sa.Text(), nullable=False, server_default=""),
        sa.Column("category", sa.String(length=48), nullable=False),
        sa.Column("lat", sa.Float(), nullable=False),
        sa.Column("lng", sa.Float(), nullable=False),
        sa.Column("address", sa.String(length=255), nullable=False, server_default=""),
        sa.Column("image_url", sa.Text(), nullable=False, server_default=""),
        sa.Column("target_url", sa.Text(), nullable=False, server_default=""),
        sa.Column("status", sa.String(length=16), nullable=False, server_default="active"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_index("ix_featured_places_map", "featured_places", ["status", "lat", "lng"])
    op.create_table(
        "map_ad_campaigns",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("business_name", sa.String(length=160), nullable=False),
        sa.Column("title", sa.String(length=160), nullable=False),
        sa.Column("description", sa.Text(), nullable=False, server_default=""),
        sa.Column("category", sa.String(length=48), nullable=False, server_default="business"),
        sa.Column("lat", sa.Float(), nullable=False),
        sa.Column("lng", sa.Float(), nullable=False),
        sa.Column("radius_meters", sa.Integer(), nullable=False, server_default="500"),
        sa.Column("image_url", sa.Text(), nullable=False, server_default=""),
        sa.Column("target_url", sa.Text(), nullable=False, server_default=""),
        sa.Column("status", sa.String(length=16), nullable=False, server_default="draft"),
        sa.Column("starts_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("ends_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_by", sa.Integer(), sa.ForeignKey("users.id", ondelete="SET NULL"), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_index("ix_map_ad_campaigns_map_status", "map_ad_campaigns", ["status", "lat", "lng"])


def downgrade() -> None:
    op.drop_index("ix_map_ad_campaigns_map_status", table_name="map_ad_campaigns")
    op.drop_table("map_ad_campaigns")
    op.drop_index("ix_featured_places_map", table_name="featured_places")
    op.drop_table("featured_places")
    op.drop_index("ix_world_event_reports_reporter_id", table_name="world_event_reports")
    op.drop_index("ix_world_event_reports_event_id", table_name="world_event_reports")
    op.drop_table("world_event_reports")
    op.drop_index("ix_world_event_chat_user_id", table_name="world_event_chat_messages")
    op.drop_index("ix_world_event_chat_event_id", table_name="world_event_chat_messages")
    op.drop_table("world_event_chat_messages")
    op.drop_table("world_event_attendees")
    op.drop_index("ix_world_events_map", table_name="world_events")
    op.drop_index("ix_world_events_organizer_id", table_name="world_events")
    op.drop_table("world_events")
