from datetime import UTC, datetime

from fastapi import APIRouter, Depends, Header, HTTPException
from sqlalchemy import and_, case, func, literal, select, update
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import aliased

from app.config import get_settings
from app.database import get_db
from app.models.connect import LiveRoom
from app.models.identity import User
from app.models.memory import Memory
from app.models.social import Comment, ContentReport
from app.models.world import WorldEvent, WorldEventChatMessage
from app.api.routes.memories import _require_user
from app.services.rate_limits import enforce_rate_limit

router = APIRouter()


def _error(status_code: int, message: str, code: str) -> HTTPException:
    return HTTPException(
        status_code=status_code,
        detail={"message": message, "code": code},
    )


def _admin_ids() -> set[int]:
    return {
        int(value.strip())
        for value in get_settings().admin_user_ids.split(",")
        if value.strip().isdigit() and int(value.strip()) > 0
    }


async def _require_admin(
    authorization: str | None,
    db: AsyncSession,
) -> User:
    user = await _require_user(db, authorization)
    if user.id not in _admin_ids():
        raise _error(403, "Yönetici yetkisi gerekli.", "ADMIN_REQUIRED")
    return user


@router.get("/admin/status", tags=["trust-admin"])
async def admin_status(
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    return {"is_admin": user.id in _admin_ids()}


@router.get("/admin/reports", tags=["trust-admin"])
async def list_admin_reports(
    status: str = "open",
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict]:
    admin = await _require_admin(authorization, db)
    await enforce_rate_limit(
        db,
        f"admin-reports:{admin.id}",
        limit=120,
        window_seconds=3600,
    )
    if status not in {"open", "resolved", "rejected"}:
        status = "open"

    reporter = aliased(User, name="reporter")
    target_user = aliased(User, name="target_user")
    target_memory = aliased(Memory, name="target_memory")
    memory_owner = aliased(User, name="memory_owner")
    target_comment = aliased(Comment, name="target_comment")
    comment_owner = aliased(User, name="comment_owner")
    target_live = aliased(LiveRoom, name="target_live")
    live_owner = aliased(User, name="live_owner")
    target_event = aliased(WorldEvent, name="target_world_event")
    event_owner = aliased(User, name="world_event_owner")
    target_event_message = aliased(WorldEventChatMessage, name="target_world_message")
    event_message_author = aliased(User, name="world_message_author")
    message_event = aliased(WorldEvent, name="world_message_event")

    user_preview = case(
        (target_user.id.is_(None), literal("Kullanıcı bulunamadı")),
        else_=literal("@") + target_user.username,
    )
    memory_preview = func.coalesce(
        func.nullif(target_memory.title, ""),
        func.nullif(target_memory.body, ""),
        literal("Anı bulunamadı"),
    )
    comment_preview = func.coalesce(
        func.nullif(target_comment.body, ""),
        literal("Yorum bulunamadı"),
    )
    live_preview = func.coalesce(
        func.nullif(target_live.title, ""),
        literal("Canlı yayın bulunamadı"),
    )
    event_preview = (
        literal("Etkinlik: ")
        + func.coalesce(
            func.nullif(target_event.title, ""),
            literal("Etkinlik bulunamadı"),
        )
        + case(
            (target_event.location_name.is_(None), literal("")),
            else_=literal(" · ") + target_event.location_name,
        )
    )
    event_message_preview = func.coalesce(
        func.nullif(target_event_message.body, ""),
        literal("Etkinlik mesajı bulunamadı"),
    )
    target_preview = func.substr(
        case(
            (ContentReport.target_type == "user", user_preview),
            (ContentReport.target_type == "memory", memory_preview),
            (ContentReport.target_type == "comment", comment_preview),
            (ContentReport.target_type == "live", live_preview),
            (ContentReport.target_type == "world_event", event_preview),
            (
                ContentReport.target_type == "world_event_chat_message",
                event_message_preview,
            ),
            else_=literal("İçerik bulunamadı"),
        ),
        1,
        500,
    )
    target_author_username = case(
        (ContentReport.target_type == "user", target_user.username),
        (ContentReport.target_type == "memory", memory_owner.username),
        (ContentReport.target_type == "comment", comment_owner.username),
        (ContentReport.target_type == "live", live_owner.username),
        (ContentReport.target_type == "world_event", event_owner.username),
        (
            ContentReport.target_type == "world_event_chat_message",
            event_message_author.username,
        ),
        else_=None,
    )
    target_event_title = case(
        (
            ContentReport.target_type == "world_event_chat_message",
            message_event.title,
        ),
        else_=None,
    )

    rows = (
        await db.execute(
            select(
                ContentReport,
                reporter.username.label("reporter_username"),
                target_preview.label("target_preview"),
                target_author_username.label("target_author_username"),
                target_event_title.label("target_event_title"),
            )
            .select_from(ContentReport)
            .outerjoin(reporter, reporter.id == ContentReport.reporter_id)
            .outerjoin(
                target_user,
                and_(
                    ContentReport.target_type == "user",
                    target_user.id == ContentReport.target_id,
                ),
            )
            .outerjoin(
                target_memory,
                and_(
                    ContentReport.target_type == "memory",
                    target_memory.id == ContentReport.target_id,
                ),
            )
            .outerjoin(memory_owner, memory_owner.id == target_memory.user_id)
            .outerjoin(
                target_comment,
                and_(
                    ContentReport.target_type == "comment",
                    target_comment.id == ContentReport.target_id,
                ),
            )
            .outerjoin(comment_owner, comment_owner.id == target_comment.user_id)
            .outerjoin(
                target_live,
                and_(
                    ContentReport.target_type == "live",
                    target_live.id == ContentReport.target_id,
                ),
            )
            .outerjoin(live_owner, live_owner.id == target_live.user_id)
            .outerjoin(
                target_event,
                and_(
                    ContentReport.target_type == "world_event",
                    target_event.id == ContentReport.target_id,
                ),
            )
            .outerjoin(event_owner, event_owner.id == target_event.organizer_id)
            .outerjoin(
                target_event_message,
                and_(
                    ContentReport.target_type == "world_event_chat_message",
                    target_event_message.id == ContentReport.target_id,
                ),
            )
            .outerjoin(
                event_message_author,
                event_message_author.id == target_event_message.user_id,
            )
            .outerjoin(
                message_event,
                message_event.id == target_event_message.event_id,
            )
            .where(ContentReport.status == status)
            .order_by(ContentReport.created_at.asc(), ContentReport.id.asc())
            .limit(200)
        )
    ).all()

    result: list[dict] = []
    for row in rows:
        report: ContentReport = row[0]
        result.append(
            {
                "id": report.id,
                "reporter_id": report.reporter_id,
                "target_type": report.target_type,
                "target_id": report.target_id,
                "reason": report.reason,
                "details": report.details,
                "status": report.status,
                "reviewed_by": report.reviewed_by,
                "reviewed_at": report.reviewed_at.isoformat() if report.reviewed_at else None,
                "created_at": report.created_at.isoformat() if report.created_at else None,
                "reporter_username": row.reporter_username,
                "target_preview": row.target_preview,
                "target_author_username": row.target_author_username,
                "target_event_title": row.target_event_title,
            }
        )
    return result


@router.post("/admin/reports/{report_id:int}/resolve", tags=["trust-admin"])
async def resolve_admin_report(
    report_id: int,
    payload: dict,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    admin = await _require_admin(authorization, db)
    await enforce_rate_limit(
        db,
        f"admin-report-resolution:{admin.id}",
        limit=60,
        window_seconds=3600,
    )
    status = str(payload.get("status", "resolved")).strip()
    if status not in {"resolved", "rejected"}:
        raise _error(422, "Geçersiz moderasyon durumu.", "INVALID_REPORT_STATUS")

    result = await db.execute(
        update(ContentReport)
        .where(ContentReport.id == report_id, ContentReport.status == "open")
        .values(
            status=status,
            reviewed_by=admin.id,
            reviewed_at=datetime.now(UTC),
        )
    )
    if not result.rowcount:
        await db.rollback()
        raise _error(404, "Açık şikâyet bulunamadı.", "REPORT_NOT_FOUND")
    await db.commit()
    return {"ok": True}
