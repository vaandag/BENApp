"""Add V369 BEN World events, featured places, ads and reminders.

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
    op.execute("CREATE EXTENSION IF NOT EXISTS postgis")

    op.create_table(
        "world_events",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("organizer_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("title", sa.String(length=90), nullable=False),
        sa.Column("description", sa.Text(), nullable=False, server_default=""),
        sa.Column("category", sa.String(length=32), nullable=False),
        sa.Column("location_name", sa.String(length=160), nullable=False),
        sa.Column("latitude", sa.Float(), nullable=False),
        sa.Column("longitude", sa.Float(), nullable=False),
        sa.Column("starts_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("ends_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("capacity", sa.Integer(), nullable=True),
        sa.Column("status", sa.String(length=16), nullable=False, server_default="pending"),
        sa.Column("moderation_note", sa.String(length=500), nullable=False, server_default=""),
        sa.Column("reviewed_by", sa.Integer(), sa.ForeignKey("users.id", ondelete="SET NULL"), nullable=True),
        sa.Column("reviewed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.CheckConstraint("category IN ('concert','festival','meetup','exhibition','sports','walking','workshop','community','other')", name="ck_world_events_category"),
        sa.CheckConstraint("latitude BETWEEN -90 AND 90", name="ck_world_events_latitude"),
        sa.CheckConstraint("longitude BETWEEN -180 AND 180", name="ck_world_events_longitude"),
        sa.CheckConstraint("capacity IS NULL OR capacity BETWEEN 2 AND 100000", name="ck_world_events_capacity"),
        sa.CheckConstraint("status IN ('pending','active','rejected','cancelled')", name="ck_world_events_status"),
        sa.CheckConstraint("ends_at > starts_at", name="ck_world_events_dates"),
    )
    op.create_index("ix_world_events_organizer_id", "world_events", ["organizer_id", "created_at"])
    op.create_index("ix_world_events_status_start", "world_events", ["status", "starts_at", "ends_at"])
    op.create_index("ix_world_events_location", "world_events", ["latitude", "longitude", "ends_at"])

    op.create_table(
        "world_event_attendees",
        sa.Column("event_id", sa.Integer(), sa.ForeignKey("world_events.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("status", sa.String(length=16), nullable=False, server_default="interested"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.CheckConstraint("status IN ('going','interested')", name="ck_world_event_attendees_status"),
    )
    op.create_index("ix_world_event_attendees_user_status", "world_event_attendees", ["user_id", "status"])

    op.create_table(
        "world_event_chat_messages",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("event_id", sa.Integer(), sa.ForeignKey("world_events.id", ondelete="CASCADE"), nullable=False),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("body", sa.String(length=2000), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_index("ix_world_event_chat_messages_event_id", "world_event_chat_messages", ["event_id", "id"])
    op.create_index("ix_world_event_chat_messages_user_id", "world_event_chat_messages", ["user_id"])

    op.create_table(
        "world_event_reminders",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("event_id", sa.Integer(), sa.ForeignKey("world_events.id", ondelete="CASCADE"), nullable=False),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("reminder_type", sa.String(length=8), nullable=False),
        sa.Column("due_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("delivered_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.UniqueConstraint("event_id", "user_id", "reminder_type", name="uq_world_event_reminder"),
        sa.CheckConstraint("reminder_type IN ('24h','1h')", name="ck_world_event_reminder_type"),
    )
    op.create_index("ix_world_event_reminders_due", "world_event_reminders", ["delivered_at", "due_at", "id"])
    op.create_index("ix_world_event_reminders_user", "world_event_reminders", ["user_id", "event_id"])

    op.create_table(
        "world_featured_places",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("title", sa.String(length=160), nullable=False),
        sa.Column("kind", sa.String(length=32), nullable=False),
        sa.Column("category", sa.String(length=80), nullable=False),
        sa.Column("address", sa.String(length=300), nullable=False),
        sa.Column("description", sa.Text(), nullable=False, server_default=""),
        sa.Column("latitude", sa.Float(), nullable=False),
        sa.Column("longitude", sa.Float(), nullable=False),
        sa.Column("image_url", sa.Text(), nullable=False, server_default=""),
        sa.Column("action_label", sa.String(length=48), nullable=False, server_default=""),
        sa.Column("action_url", sa.Text(), nullable=False, server_default=""),
        sa.Column("starts_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("ends_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("status", sa.String(length=16), nullable=False, server_default="draft"),
        sa.Column("created_by", sa.Integer(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.CheckConstraint("kind IN ('featured_place','public_point','event_zone','editorial')", name="ck_world_featured_places_kind"),
        sa.CheckConstraint("status IN ('draft','active','paused','ended')", name="ck_world_featured_places_status"),
        sa.CheckConstraint("latitude BETWEEN -90 AND 90", name="ck_world_featured_places_latitude"),
        sa.CheckConstraint("longitude BETWEEN -180 AND 180", name="ck_world_featured_places_longitude"),
        sa.CheckConstraint("ends_at > starts_at", name="ck_world_featured_places_dates"),
    )
    op.create_index("ix_world_featured_places_status_dates", "world_featured_places", ["status", "starts_at", "ends_at"])
    op.create_index("ix_world_featured_places_location", "world_featured_places", ["latitude", "longitude"])

    op.create_table(
        "map_ad_campaigns",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("business_name", sa.String(length=160), nullable=False),
        sa.Column("category", sa.String(length=80), nullable=False),
        sa.Column("address", sa.String(length=300), nullable=False),
        sa.Column("description", sa.Text(), nullable=False),
        sa.Column("latitude", sa.Float(), nullable=False),
        sa.Column("longitude", sa.Float(), nullable=False),
        sa.Column("image_url", sa.Text(), nullable=False, server_default=""),
        sa.Column("website_url", sa.Text(), nullable=False, server_default=""),
        sa.Column("starts_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("ends_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("status", sa.String(length=16), nullable=False, server_default="draft"),
        sa.Column("created_by", sa.Integer(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.CheckConstraint("status IN ('draft','active','paused','ended')", name="ck_map_ad_campaigns_status"),
        sa.CheckConstraint("latitude BETWEEN -90 AND 90", name="ck_map_ad_campaigns_latitude"),
        sa.CheckConstraint("longitude BETWEEN -180 AND 180", name="ck_map_ad_campaigns_longitude"),
        sa.CheckConstraint("ends_at > starts_at", name="ck_map_ad_campaigns_dates"),
    )
    op.create_index("ix_map_ad_campaigns_status_dates", "map_ad_campaigns", ["status", "starts_at", "ends_at"])
    op.create_index("ix_map_ad_campaigns_location", "map_ad_campaigns", ["latitude", "longitude"])


def downgrade() -> None:
    op.drop_index("ix_map_ad_campaigns_location", table_name="map_ad_campaigns")
    op.drop_index("ix_map_ad_campaigns_status_dates", table_name="map_ad_campaigns")
    op.drop_table("map_ad_campaigns")
    op.drop_index("ix_world_featured_places_location", table_name="world_featured_places")
    op.drop_index("ix_world_featured_places_status_dates", table_name="world_featured_places")
    op.drop_table("world_featured_places")
    op.drop_index("ix_world_event_reminders_user", table_name="world_event_reminders")
    op.drop_index("ix_world_event_reminders_due", table_name="world_event_reminders")
    op.drop_table("world_event_reminders")
    op.drop_index("ix_world_event_chat_messages_user_id", table_name="world_event_chat_messages")
    op.drop_index("ix_world_event_chat_messages_event_id", table_name="world_event_chat_messages")
    op.drop_table("world_event_chat_messages")
    op.drop_index("ix_world_event_attendees_user_status", table_name="world_event_attendees")
    op.drop_table("world_event_attendees")
    op.drop_index("ix_world_events_location", table_name="world_events")
    op.drop_index("ix_world_events_status_start", table_name="world_events")
    op.drop_index("ix_world_events_organizer_id", table_name="world_events")
    op.drop_table("world_events")
