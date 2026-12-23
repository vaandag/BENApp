from datetime import datetime

from sqlalchemy import (
    CheckConstraint,
    DateTime,
    Float,
    ForeignKey,
    Integer,
    String,
    Text,
    UniqueConstraint,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column, synonym

from app.models.base import Base


class WorldEvent(Base):
    __tablename__ = "world_events"
    __table_args__ = (
        CheckConstraint("latitude BETWEEN -90 AND 90", name="ck_world_events_latitude"),
        CheckConstraint("longitude BETWEEN -180 AND 180", name="ck_world_events_longitude"),
        CheckConstraint("ends_at > starts_at", name="ck_world_events_dates"),
        CheckConstraint(
            "status IN ('pending','active','rejected','cancelled')",
            name="ck_world_events_status",
        ),
        CheckConstraint(
            "capacity IS NULL OR capacity BETWEEN 2 AND 100000",
            name="ck_world_events_capacity",
        ),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    organizer_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True)
    title: Mapped[str] = mapped_column(String(90), nullable=False)
    description: Mapped[str] = mapped_column(Text, nullable=False, default="", server_default="")
    category: Mapped[str] = mapped_column(String(24), nullable=False)
    location_name: Mapped[str] = mapped_column(String(160), nullable=False)
    latitude: Mapped[float] = mapped_column(Float, nullable=False)
    longitude: Mapped[float] = mapped_column(Float, nullable=False)
    starts_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    ends_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    capacity: Mapped[int | None] = mapped_column(Integer, nullable=True)
    status: Mapped[str] = mapped_column(String(16), nullable=False, default="pending", server_default="pending")
    moderation_note: Mapped[str] = mapped_column(Text, nullable=False, default="", server_default="")
    reviewed_by: Mapped[int | None] = mapped_column(ForeignKey("users.id", ondelete="SET NULL"), nullable=True)
    reviewed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())

    title = synonym("business_name")
    target_url = synonym("website_url")

    # Internal aliases keep older service code readable while the public API
    # and database use the V369 column names.
    venue = synonym("location_name")
    lat = synonym("latitude")
    lng = synonym("longitude")


class WorldEventAttendee(Base):
    __tablename__ = "world_event_attendees"
    __table_args__ = (
        CheckConstraint("status IN ('going','interested')", name="ck_world_event_attendees_status"),
    )

    event_id: Mapped[int] = mapped_column(ForeignKey("world_events.id", ondelete="CASCADE"), primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    status: Mapped[str] = mapped_column(String(16), nullable=False, default="interested", server_default="interested")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())


class WorldEventChatMessage(Base):
    __tablename__ = "world_event_chat_messages"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    event_id: Mapped[int] = mapped_column(ForeignKey("world_events.id", ondelete="CASCADE"), nullable=False, index=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True)
    body: Mapped[str] = mapped_column(Text, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())


class WorldEventReminder(Base):
    __tablename__ = "world_event_reminders"
    __table_args__ = (
        UniqueConstraint("event_id", "user_id", "reminder_type", name="uq_world_event_reminder_recipient"),
        CheckConstraint("reminder_type IN ('24h','1h')", name="ck_world_event_reminders_type"),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    event_id: Mapped[int] = mapped_column(ForeignKey("world_events.id", ondelete="CASCADE"), nullable=False)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), nullable=False)
    reminder_type: Mapped[str] = mapped_column(String(8), nullable=False)
    due_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    delivered_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())


class FeaturedPlace(Base):
    __tablename__ = "world_featured_places"
    __table_args__ = (
        CheckConstraint(
            "kind IN ('featured_place','public_point','event_zone','editorial')",
            name="ck_world_featured_places_kind",
        ),
        CheckConstraint("status IN ('draft','active','paused','ended')", name="ck_world_featured_places_status"),
        CheckConstraint("lat BETWEEN -90 AND 90", name="ck_world_featured_places_lat"),
        CheckConstraint("lng BETWEEN -180 AND 180", name="ck_world_featured_places_lng"),
        CheckConstraint("ends_at > starts_at", name="ck_world_featured_places_dates"),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    title: Mapped[str] = mapped_column(String(120), nullable=False)
    kind: Mapped[str] = mapped_column(String(24), nullable=False, default="featured_place", server_default="featured_place")
    category: Mapped[str] = mapped_column(String(60), nullable=False)
    address: Mapped[str] = mapped_column(String(300), nullable=False)
    description: Mapped[str] = mapped_column(Text, nullable=False, default="", server_default="")
    lat: Mapped[float] = mapped_column(Float, nullable=False)
    lng: Mapped[float] = mapped_column(Float, nullable=False)
    image_url: Mapped[str] = mapped_column(Text, nullable=False, default="", server_default="")
    action_label: Mapped[str] = mapped_column(String(48), nullable=False, default="", server_default="")
    action_url: Mapped[str] = mapped_column(Text, nullable=False, default="", server_default="")
    starts_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    ends_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    status: Mapped[str] = mapped_column(String(16), nullable=False, default="draft", server_default="draft")
    created_by: Mapped[int] = mapped_column(Integer, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())

    target_url = synonym("action_url")


class MapAdCampaign(Base):
    __tablename__ = "map_ad_campaigns"
    __table_args__ = (
        CheckConstraint("lat BETWEEN -90 AND 90", name="ck_map_ad_campaigns_lat"),
        CheckConstraint("lng BETWEEN -180 AND 180", name="ck_map_ad_campaigns_lng"),
        CheckConstraint("status IN ('draft','active','paused','ended')", name="ck_map_ad_campaigns_status"),
        CheckConstraint("ends_at > starts_at", name="ck_map_ad_campaigns_dates"),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    business_name: Mapped[str] = mapped_column(String(120), nullable=False)
    category: Mapped[str] = mapped_column(String(60), nullable=False)
    address: Mapped[str] = mapped_column(String(300), nullable=False)
    description: Mapped[str] = mapped_column(String(500), nullable=False)
    lat: Mapped[float] = mapped_column(Float, nullable=False)
    lng: Mapped[float] = mapped_column(Float, nullable=False)
    image_url: Mapped[str] = mapped_column(Text, nullable=False, default="", server_default="")
    website_url: Mapped[str] = mapped_column(Text, nullable=False, default="", server_default="")
    starts_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    ends_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    status: Mapped[str] = mapped_column(String(16), nullable=False, default="draft", server_default="draft")
    created_by: Mapped[int] = mapped_column(Integer, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())
