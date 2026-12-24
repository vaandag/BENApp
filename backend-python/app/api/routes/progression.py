from typing import Any

from fastapi import APIRouter, Depends, Header
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.routes.memories import _require_user
from app.database import get_db
from app.models.connect import LiveChatMessage, LiveRoom
from app.models.memory import Memory, MemoryLike
from app.models.social import Comment, Follow
from app.models.regions import RegionalMessage

router = APIRouter()

_BADGES = [
    ("first_memory", "İlk Anı", "İlk kalıcı anını paylaş.", "memories", 1),
    ("memory_10", "Anı Avcısı", "10 anı oluştur.", "memories", 10),
    ("memory_50", "Anı Mimarı", "50 anı oluştur.", "memories", 50),
    ("time_keeper", "Zaman Yolcusu", "3 farklı yılda kalıcı anı biriktir.", "memory_years", 3),
    ("world_mapper", "Dünya Kaşifi", "5 farklı konumda kalıcı anı bırak.", "memory_places", 5),
    ("first_story", "İlk Story", "İlk Story paylaşımını yap.", "stories", 1),
    ("first_comment", "Sohbete Katıl", "İlk yorumunu yaz.", "comments", 1),
    ("comment_25", "Topluluk Sesi", "25 yorum yaz.", "comments", 25),
    ("local_voice", "Bölge Sesi", "10 bölgesel mesaj paylaş.", "regional_messages", 10),
    ("first_live", "Canlı Başlangıç", "İlk canlı yayınını başlat.", "lives", 1),
    ("live_5", "Yayıncı", "5 canlı yayın başlat.", "lives", 5),
    ("explorer_10", "Kaşif", "10 kullanıcıyı takip et.", "following", 10),
]


@router.get("/rank", tags=["progression"])
async def progression_rank(
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)

    async def count(model, *conditions) -> int:
        return int(await db.scalar(
            select(func.count()).select_from(model).where(*conditions)
        ) or 0)

    memory_count = await count(Memory, Memory.user_id == user.id, Memory.post_type != "story")
    story_count = await count(Memory, Memory.user_id == user.id, Memory.post_type == "story")
    comment_count = await count(Comment, Comment.user_id == user.id)
    like_count = await count(MemoryLike, MemoryLike.user_id == user.id)
    following_count = await count(Follow, Follow.follower_id == user.id)
    live_count = await count(LiveRoom, LiveRoom.user_id == user.id)
    live_chat_count = await count(LiveChatMessage, LiveChatMessage.user_id == user.id)
    regional_message_count = await count(RegionalMessage, RegionalMessage.user_id == user.id)

    # Keep the legacy SQLite progression definition: year buckets use stored
    # creation timestamps, and place buckets round latitude/longitude to 2 dp.
    memory_rows = (await db.execute(
        select(Memory.created_at, Memory.lat, Memory.lng).where(
            Memory.user_id == user.id,
            Memory.post_type != "story",
        )
    )).all()
    years = {
        row.created_at.year
        for row in memory_rows
        if row.created_at is not None
    }
    places = {
        (round(float(row.lat), 2), round(float(row.lng), 2))
        for row in memory_rows
        if row.lat is not None and row.lng is not None
        and -90 <= float(row.lat) <= 90 and -180 <= float(row.lng) <= 180
    }

    counts = {
        "memories": memory_count,
        "stories": story_count,
        "memory_years": len(years),
        "memory_places": len(places),
        "comments": comment_count,
        "likes": like_count,
        "following": following_count,
        "regional_messages": regional_message_count,
        "lives": live_count,
        "live_chat_messages": live_chat_count,
    }
    xp_breakdown = {
        "memories": memory_count * 100,
        "stories": story_count * 40,
        "comments": comment_count * 15,
        "likes": like_count * 5,
        "following": following_count * 10,
        "regional_messages": regional_message_count * 8,
        "lives": live_count * 50,
        "live_chat_messages": live_chat_count * 3,
    }
    xp = sum(xp_breakdown.values())
    level = max(1, xp // 500 + 1)
    base_xp = (level - 1) * 500
    next_xp = level * 500

    badges = []
    for badge_id, name, description, count_key, target in _BADGES:
        current = counts[count_key]
        badges.append({
            "id": badge_id,
            "name": name,
            "description": description,
            "count": count_key,
            "target": target,
            "current": current,
            "earned": current >= target,
            "progress": min(1.0, max(0.0, current / target)),
        })
    earned = sum(1 for badge in badges if badge["earned"])
    return {
        "ok": True,
        "xp": xp,
        "level": level,
        "base_xp": base_xp,
        "next_xp": next_xp,
        "progress": min(1.0, max(0.0, (xp - base_xp) / 500)),
        "counts": counts,
        "badges": badges,
        "earned_badges": earned,
        "total_badges": len(badges),
        "xp_breakdown": xp_breakdown,
    }
