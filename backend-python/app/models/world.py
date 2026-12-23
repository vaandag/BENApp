from datetime import datetime

from sqlalchemy import (
    CheckConstraint,
    DateTime,
    Float,
    ForeignKey,
    Index,
    Integer,
    Text,
    UniqueConstraint,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column, synonym

from app.models.base import Base


class WorldEvent(Base):
    __tablename__ = "world_events"
    __table_args__ = (
        CheckConstraint(
            "category IN ('concert','festival','meetup','exhibition','sports','walking','workshop','community','other')",
            name="ck_world_events_category",
        ),
        CheckConstraint("latitude BETWEEN -90 AND 90", name="ck_world_events_latitude"),
        CheckConstraint("longitude BETWEEN -180 AND 180", name="ck_world_events_longitude"),
        CheckConstraint(
            "capacity IS NULL OR capacity BETWEEN 2 AND 100000",
            name="ck_world_events_capacity",
        ),
        CheckConstraint(
            "status IN ('pending','active','rejected','cancelled')",
            name="ck_world_events_status",
        ),
        CheckConstraint("ends_at > starts_at", name="ck_world_events_dates"),
        Index("ix_world_events_organizer_id", "organizer_id", "created_at"),
        Index("ix_world_events_status_start", "status", "starts_at", "ends_at"),
        Index("ix_world_events_location", "latitude", "longitude", "ends_at"),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    organizer_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), nullable=False)
    title: Mapped[str] = mapped_column(Text, nullable=False)
    description: Mapped[str] = mapped_column(Text, nullable=False, default="", server_default="")
    category: Mapped[str] = mapped_column(Text, nullable=False)
    location_name: Mapped[str] = mapped_column(Text, nullable=False)
    latitude: Mapped[float] = mapped_column(Float, nullable=False)
    longitude: Mapped[float] = mapped_column(Float, nullable=False)
    starts_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    ends_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    capacity: Mapped[int | None] = mapped_column(Integer, nullable=True)
    status: Mapped[str] = mapped_column(Text, nullable=False, default="pending", server_default="pending")
    moderation_note: Mapped[str] = mapped_column(Text, nullable=False, default="", server_default="")
    reviewed_by: Mapped[int | None] = mapped_column(ForeignKey("users.id", ondelete="SET NULL"), nullable=True)
    reviewed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())

    venue = synonym("location_name")
    lat = synonym("latitude")
    lng = synonym("longitude")


class WorldEventAttendee(Base):
    __tablename__ = "world_event_attendees"
    __table_args__ = (
        CheckConstraint("status IN ('going','interested')", name="ck_world_event_attendees_status"),
        Index("ix_world_event_attendees_user_status", "user_id", "status"),
    )

    event_id: Mapped[int] = mapped_column(ForeignKey("world_events.id", ondelete="CASCADE"), primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    status: Mapped[str] = mapped_column(Text, nullable=False, default="interested", server_default="interested")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())


class WorldEventChatMessage(Base):
    __tablename__ = "world_event_chat_messages"
    __table_args__ = (
        Index("ix_world_event_chat_messages_event_id", "event_id", "id"),
        Index("ix_world_event_chat_messages_user_id", "user_id"),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    event_id: Mapped[int] = mapped_column(ForeignKey("world_events.id", ondelete="CASCADE"), nullable=False)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), nullable=False)
    body: Mapped[str] = mapped_column(Text, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())


class WorldEventReminder(Base):
    __tablename__ = "world_event_reminders"
    __table_args__ = (
        UniqueConstraint("event_id", "user_id", "reminder_type", name="uq_world_event_reminder"),
        CheckConstraint("reminder_type IN ('24h','1h')", name="ck_world_event_reminder_type"),
        Index("ix_world_event_reminders_due", "delivered_at", "due_at", "id"),
        Index("ix_world_event_reminders_user", "user_id", "event_id"),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    event_id: Mapped[int] = mapped_column(ForeignKey("world_events.id", ondelete="CASCADE"), nullable=False)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), nullable=False)
    reminder_type: Mapped[str] = mapped_column(Text, nullable=False)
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
        CheckConstraint("latitude BETWEEN -90 AND 90", name="ck_world_featured_places_latitude"),
        CheckConstraint("longitude BETWEEN -180 AND 180", name="ck_world_featured_places_longitude"),
        CheckConstraint("ends_at > starts_at", name="ck_world_featured_places_dates"),
        Index("ix_world_featured_places_status_dates", "status", "starts_at", "ends_at"),
        Index("ix_world_featured_places_location", "latitude", "longitude"),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    title: Mapped[str] = mapped_column(Text, nullable=False)
    kind: Mapped[str] = mapped_column(Text, nullable=False)
    category: Mapped[str] = mapped_column(Text, nullable=False)
    address: Mapped[str] = mapped_column(Text, nullable=False)
    description: Mapped[str] = mapped_column(Text, nullable=False, default="", server_default="")
    latitude: Mapped[float] = mapped_column(Float, nullable=False)
    longitude: Mapped[float] = mapped_column(Float, nullable=False)
    image_url: Mapped[str] = mapped_column(Text, nullable=False, default="", server_default="")
    action_label: Mapped[str] = mapped_column(Text, nullable=False, default="", server_default="")
    action_url: Mapped[str] = mapped_column(Text, nullable=False, default="", server_default="")
    starts_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    ends_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    status: Mapped[str] = mapped_column(Text, nullable=False, default="draft", server_default="draft")
    created_by: Mapped[int] = mapped_column(Integer, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())

    lat = synonym("latitude")
    lng = synonym("longitude")
    target_url = synonym("action_url")


class MapAdCampaign(Base):
    __tablename__ = "map_ad_campaigns"
    __table_args__ = (
        CheckConstraint("status IN ('draft','active','paused','ended')", name="ck_map_ad_campaigns_status"),
        CheckConstraint("latitude BETWEEN -90 AND 90", name="ck_map_ad_campaigns_latitude"),
        CheckConstraint("longitude BETWEEN -180 AND 180", name="ck_map_ad_campaigns_longitude"),
        CheckConstraint("ends_at > starts_at", name="ck_map_ad_campaigns_dates"),
        Index("ix_map_ad_campaigns_status_dates", "status", "starts_at", "ends_at"),
        Index("ix_map_ad_campaigns_location", "latitude", "longitude"),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    business_name: Mapped[str] = mapped_column(Text, nullable=False)
    category: Mapped[str] = mapped_column(Text, nullable=False)
    address: Mapped[str] = mapped_column(Text, nullable=False)
    description: Mapped[str] = mapped_column(Text, nullable=False)
    latitude: Mapped[float] = mapped_column(Float, nullable=False)
    longitude: Mapped[float] = mapped_column(Float, nullable=False)
    image_url: Mapped[str] = mapped_column(Text, nullable=False, default="", server_default="")
    website_url: Mapped[str] = mapped_column(Text, nullable=False, default="", server_default="")
    starts_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    ends_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    status: Mapped[str] = mapped_column(Text, nullable=False, default="draft", server_default="draft")
    created_by: Mapped[int] = mapped_column(Integer, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())

    lat = synonym("latitude")
    lng = synonym("longitude")
    title = synonym("business_name")
    target_url = synonym("website_url")
