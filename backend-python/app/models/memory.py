from datetime import datetime

from sqlalchemy import DateTime, ForeignKey, Index, Integer, String, Text, UniqueConstraint, func, text
from sqlalchemy.orm import Mapped, mapped_column

from app.models.base import Base


class Memory(Base):
    __tablename__ = "memories"
    __table_args__ = (
        UniqueConstraint("user_id", "client_id", name="uq_memories_user_client_id"),
        Index("ix_memories_created_id", "created_at", "id"),
        Index("ix_memories_user_created", "user_id", "created_at", "id"),
        Index("ix_memories_location", "lat", "lng"),
        Index(
            "ix_memories_map_posts_location",
            "lat",
            "lng",
            "id",
            postgresql_where=text("entry_format = 'post' AND lat IS NOT NULL AND lng IS NOT NULL"),
        ),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    user_id: Mapped[int] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    client_id: Mapped[str | None] = mapped_column(String(160), nullable=True)
    title: Mapped[str] = mapped_column(String(160), nullable=False)
    body: Mapped[str] = mapped_column(Text, nullable=False, default="", server_default="")
    lat: Mapped[float | None] = mapped_column(nullable=True)
    lng: Mapped[float | None] = mapped_column(nullable=True)
    location_accuracy: Mapped[float | None] = mapped_column(nullable=True)
    location_captured_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    media_type: Mapped[str] = mapped_column(String(16), nullable=False, default="text", server_default="text")
    privacy: Mapped[str] = mapped_column(String(16), nullable=False, default="public", server_default="public")
    post_type: Mapped[str] = mapped_column(String(16), nullable=False, default="memory", server_default="memory")
    expires_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    media_url: Mapped[str] = mapped_column(Text, nullable=False, default="", server_default="")
    tags: Mapped[str] = mapped_column(Text, nullable=False, default="[]", server_default="[]")
    text_card_style: Mapped[str] = mapped_column(String(16), nullable=False, default="paper", server_default="paper")
    entry_format: Mapped[str] = mapped_column(String(16), nullable=False, default="post", server_default="post")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, server_default=func.now())


class MemoryLike(Base):
    __tablename__ = "memory_likes"

    memory_id: Mapped[int] = mapped_column(
        ForeignKey("memories.id", ondelete="CASCADE"), primary_key=True
    )
    user_id: Mapped[int] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"), primary_key=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )


class MemorySave(Base):
    __tablename__ = "memory_saves"

    memory_id: Mapped[int] = mapped_column(
        ForeignKey("memories.id", ondelete="CASCADE"), primary_key=True
    )
    user_id: Mapped[int] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"), primary_key=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )
