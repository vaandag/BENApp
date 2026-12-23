from collections.abc import Iterator
from datetime import UTC, datetime
import hashlib
import os
from pathlib import Path
import re
import uuid

from fastapi import APIRouter, Depends, File, Header, HTTPException, Request, UploadFile
from fastapi.responses import JSONResponse, StreamingResponse
from sqlalchemy import and_, exists, func, not_, or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.database import get_db
from app.models.connect import MediaAsset
from app.models.identity import User
from app.models.social import UserBlock
from app.models.memory import Memory
from app.services.rate_limits import enforce_rate_limit
from app.services.media_moderation import prescreen_media
from app.api.routes.memories import _require_user, _visible_clause

router = APIRouter()

_ALLOWED_SIGNATURES = {
    "image/jpeg": (b"\xff\xd8\xff", ".jpg"),
    "image/png": (b"\x89PNG\r\n\x1a\n", ".png"),
    "image/webp": (b"RIFF", ".webp"),
    "video/mp4": (b"", ".mp4"),
    "video/quicktime": (b"", ".mov"),
    "video/webm": (b"\x1a\x45\xdf\xa3", ".webm"),
    "audio/mpeg": (b"", ".mp3"),
    "audio/mp4": (b"", ".m4a"),
    "audio/aac": (b"", ".aac"),
    "audio/wav": (b"RIFF", ".wav"),
    "audio/ogg": (b"OggS", ".ogg"),
    "audio/flac": (b"fLaC", ".flac"),
}
_FILENAME_RE = re.compile(r"^[a-f0-9]{32}\.(jpg|png|webp|mp4|mov|webm|mp3|m4a|aac|wav|ogg|flac)$")
_CHUNK_SIZE = 64 * 1024


def _error(status_code: int, message: str, code: str) -> HTTPException:
    return HTTPException(status_code=status_code, detail={"message": message, "code": code})


def _detect_mime(header: bytes) -> tuple[str, str] | None:
    if header.startswith(b"\xff\xd8\xff"):
        return ("image/jpeg", ".jpg")
    if header.startswith(b"\x89PNG\r\n\x1a\n"):
        return ("image/png", ".png")
    if header.startswith(b"RIFF") and header[8:12] == b"WEBP":
        return ("image/webp", ".webp")
    if header.startswith(b"RIFF") and header[8:12] == b"WAVE":
        return ("audio/wav", ".wav")
    if header.startswith(b"OggS"):
        return ("audio/ogg", ".ogg")
    if header.startswith(b"fLaC"):
        return ("audio/flac", ".flac")
    if header.startswith(b"\x1a\x45\xdf\xa3"):
        return ("video/webm", ".webm")
    if header.startswith(b"ID3") or (
        len(header) >= 2
        and header[0] == 0xFF
        and (header[1] & 0xE0) == 0xE0
        and (header[1] & 0x06) != 0
    ):
        return ("audio/mpeg", ".mp3")
    if len(header) >= 12 and header[4:8] == b"ftyp":
        brand = header[8:12]
        if brand in {b"M4A ", b"M4B ", b"mp4a"}:
            return ("audio/mp4", ".m4a")
        if brand == b"qt  ":
            return ("video/quicktime", ".mov")
        return ("video/mp4", ".mp4")
    if len(header) >= 2 and header[0] == 0xFF and (header[1] & 0xF6) == 0xF0:
        return ("audio/aac", ".aac")
    return None


def _storage_root() -> Path:
    root = Path(get_settings().media_storage_root).expanduser().resolve()
    root.mkdir(parents=True, exist_ok=True)
    return root


def _quarantine_root() -> Path:
    root = _storage_root() / ".quarantine"
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    if root.is_symlink() or root.resolve().parent != _storage_root():
        raise _error(503, "Medya karantina alanı güvenli değil.", "MEDIA_STORAGE_UNAVAILABLE")
    try:
        root.chmod(0o700)
    except OSError:
        pass
    return root


def _admin_ids() -> set[int]:
    raw = get_settings().admin_user_ids
    result: set[int] = set()
    for item in raw.split(","):
        item = item.strip()
        if item.isdigit() and int(item) > 0:
            result.add(int(item))
    return result


async def _require_admin(authorization: str | None, db: AsyncSession) -> User:
    user = await _require_user(db, authorization)
    if user.id not in _admin_ids():
        raise _error(403, "Yönetici yetkisi gerekli.", "ADMIN_FORBIDDEN")
    return user


def _parse_range(range_header: str | None, size: int) -> tuple[int, int] | None:
    if not range_header:
        return None
    if not range_header.startswith("bytes=") or "," in range_header:
        raise _error(416, "Dosya aralığı geçersiz.", "INVALID_BYTE_RANGE")
    raw = range_header[6:].strip()
    if "-" not in raw:
        raise _error(416, "Dosya aralığı geçersiz.", "INVALID_BYTE_RANGE")
    start_raw, end_raw = raw.split("-", 1)
    try:
        if start_raw == "":
            suffix = int(end_raw)
            if suffix <= 0:
                raise ValueError
            start = max(0, size - suffix)
            end = size - 1
        else:
            start = int(start_raw)
            end = int(end_raw) if end_raw else size - 1
    except ValueError:
        raise _error(416, "Dosya aralığı geçersiz.", "INVALID_BYTE_RANGE") from None
    if start < 0 or start >= size or end < start:
        raise _error(416, "Dosya aralığı geçersiz.", "INVALID_BYTE_RANGE")
    return start, min(end, size - 1)


def _file_iterator(path: Path, start: int, length: int) -> Iterator[bytes]:
    remaining = length
    with path.open("rb") as file:
        file.seek(start)
        while remaining > 0:
            chunk = file.read(min(_CHUNK_SIZE, remaining))
            if not chunk:
                break
            remaining -= len(chunk)
            yield chunk


@router.post("/uploads/media", tags=["media"])
async def upload_media(
    request: Request,
    file: UploadFile = File(..., alias="media"),
    authorization: str | None = Header(default=None),
    upload_id: str | None = Header(default=None, alias="X-Upload-Id"),
    db: AsyncSession = Depends(get_db),
    image_only: bool = False,
):
    user = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"media-upload-user:{user.id}", limit=20, window_seconds=3600)

    client_id = (upload_id or "").strip()
    if client_id and (
        len(client_id) > 128
        or not re.fullmatch(r"[A-Za-z0-9._:-]+", client_id)
    ):
        raise _error(422, "Medya yükleme anahtarı geçersiz.", "INVALID_UPLOAD_ID")
    if not client_id:
        client_id = f"generated-{uuid.uuid4().hex}"

    settings = get_settings()
    quarantine = _quarantine_root()
    temp_path = quarantine / f".upload-{uuid.uuid4().hex}.tmp"
    digest = hashlib.sha256()
    byte_size = 0
    header = b""
    quarantine_path: Path | None = None
    stored_path: Path | None = None
    committed = False
    try:
        with temp_path.open("xb") as target:
            while True:
                chunk = await file.read(_CHUNK_SIZE)
                if not chunk:
                    break
                byte_size += len(chunk)
                if byte_size > settings.max_upload_bytes:
                    raise _error(413, "Medya dosyası en fazla 100 MB olabilir.", "UPLOAD_TOO_LARGE")
                if len(header) < 64:
                    header += chunk[: 64 - len(header)]
                digest.update(chunk)
                target.write(chunk)

        detected = _detect_mime(header)
        if detected is None:
            raise _error(415, "Desteklenmeyen veya imzası doğrulanamayan dosya türü.", "UNSUPPORTED_MEDIA_TYPE")
        mime_type, extension = detected
        if image_only:
            if mime_type not in {"image/jpeg", "image/png", "image/webp"}:
                raise _error(415, "Profil fotoğrafı yalnızca JPEG, PNG veya WebP olabilir.", "AVATAR_IMAGE_REQUIRED")
            if byte_size > 8 * 1024 * 1024:
                raise _error(413, "Profil fotoğrafı en fazla 8 MB olabilir.", "AVATAR_TOO_LARGE")
        else:
            if mime_type.startswith("image/") and byte_size > 15 * 1024 * 1024:
                raise _error(413, "Fotoğraf dosyası en fazla 15 MB olabilir.", "IMAGE_TOO_LARGE")
            if mime_type.startswith("audio/") and byte_size > 25 * 1024 * 1024:
                raise _error(413, "Ses dosyası en fazla 25 MB olabilir.", "AUDIO_TOO_LARGE")

        existing = await db.scalar(
            select(MediaAsset)
            .where(MediaAsset.owner_id == user.id, MediaAsset.upload_id == client_id)
            .limit(1)
        )
        file_hash = digest.hexdigest()
        if existing is not None:
            if existing.sha256 != file_hash or existing.mime_type != mime_type:
                raise _error(409, "Bu yükleme anahtarı farklı bir dosya için kullanılmış.", "UPLOAD_ID_CONFLICT")
            if existing.status == "approved":
                temp_path.unlink(missing_ok=True)
                return {
                    "ok": True,
                    "filename": existing.stored_name,
                    "url": f"/api/media/{existing.stored_name}",
                    "media_url": f"/api/media/{existing.stored_name}",
                    "mime_type": existing.mime_type,
                    "byte_size": existing.byte_size,
                    "status": "approved",
                    "deduplicated": True,
                }
            if existing.status == "pending":
                temp_path.unlink(missing_ok=True)
                return JSONResponse(
                    status_code=422,
                    content={
                        "ok": False,
                        "message": "Medya yönetici incelemesinde bekliyor.",
                        "code": "MEDIA_REVIEW_REQUIRED",
                    },
                )
            temp_path.unlink(missing_ok=True)
            return JSONResponse(
                status_code=422,
                content={
                    "ok": False,
                    "message": "Bu medya BEN topluluk kurallarına uygun bulunmadı.",
                    "code": "MEDIA_CONTENT_REJECTED",
                },
            )

        stored_name = uuid.uuid4().hex + extension
        quarantine_path = quarantine / stored_name
        os.replace(temp_path, quarantine_path)
        original_name = Path(file.filename or "upload").name[:255]

        if mime_type.startswith("audio/"):
            # The legacy PHP service does not run image/video moderation on audio.
            prescreen = None
            final_status = "approved"
        else:
            prescreen = await prescreen_media(quarantine_path, mime_type)
            categories = prescreen.categories
            if (
                categories.get("sexual", False)
                or categories.get("violence/graphic", False)
                or categories.get("visual_policy", False)
            ):
                final_status = "rejected"
            elif (
                prescreen.error_code
                or prescreen.flagged is None
                or prescreen.categories.get("violence", False)
                or prescreen.flagged
            ):
                final_status = "pending"
            else:
                final_status = "approved"

        if final_status == "approved":
            stored_path = _storage_root() / stored_name
            if stored_path.exists():
                raise _error(409, "Aynı medya adı depoda zaten bulunuyor.", "MEDIA_DESTINATION_CONFLICT")
            os.replace(quarantine_path, stored_path)
            quarantine_path = None
        elif final_status == "rejected":
            quarantine_path.unlink(missing_ok=True)
            quarantine_path = None

        now = datetime.now(UTC)
        asset = MediaAsset(
            owner_id=user.id,
            upload_id=client_id,
            stored_name=stored_name,
            original_name=original_name,
            mime_type=mime_type,
            byte_size=byte_size,
            sha256=file_hash,
            status=final_status,
            approved_at=now if final_status == "approved" else None,
            moderation_provider=prescreen.provider if prescreen else "not-required",
            moderation_flagged=prescreen.flagged if prescreen else None,
            moderation_categories=prescreen.categories if prescreen else {},
            moderation_checked_at=prescreen.checked_at if prescreen else now,
            moderation_error=prescreen.error_code if prescreen else "",
        )
        db.add(asset)
        try:
            await db.commit()
            await db.refresh(asset)
            committed = True
        except IntegrityError:
            await db.rollback()
            if stored_path is not None and stored_path.is_file():
                stored_path.unlink(missing_ok=True)
            if quarantine_path is not None:
                quarantine_path.unlink(missing_ok=True)
            raise _error(409, "Yükleme çakışması oluştu. Tekrar dene.", "UPLOAD_CONFLICT") from None

        if final_status == "pending":
            return JSONResponse(
                status_code=422,
                content={
                    "ok": False,
                    "message": "Medya otomatik olarak net doğrulanamadı. Yayınlanmadan yönetici incelemesine alındı.",
                    "code": "MEDIA_REVIEW_REQUIRED",
                },
            )
        if final_status == "rejected":
            return JSONResponse(
                status_code=422,
                content={
                    "ok": False,
                    "message": "Bu fotoğraf veya video BEN topluluk kurallarına uygun görünmüyor.",
                    "code": "MEDIA_CONTENT_REJECTED",
                },
            )

        return {
            "ok": True,
            "filename": stored_name,
            "url": f"/api/media/{stored_name}",
            "media_url": f"/api/media/{stored_name}",
            "mime_type": mime_type,
            "byte_size": byte_size,
            "status": "approved",
            "moderation_required": mime_type.startswith(("image/", "video/")),
            "deduplicated": False,
        }
    except Exception:
        if not committed:
            if temp_path.exists():
                temp_path.unlink(missing_ok=True)
            if quarantine_path is not None and quarantine_path.exists():
                quarantine_path.unlink(missing_ok=True)
            if stored_path is not None and stored_path.exists():
                stored_path.unlink(missing_ok=True)
        raise
    finally:
        await file.close()


@router.post("/uploads/avatar", tags=["media"])
async def upload_avatar(
    request: Request,
    file: UploadFile = File(..., alias="avatar"),
    authorization: str | None = Header(default=None),
    upload_id: str | None = Header(default=None, alias="X-Upload-Id"),
    db: AsyncSession = Depends(get_db),
):
    result = await upload_media(
        request=request,
        file=file,
        authorization=authorization,
        upload_id=upload_id,
        db=db,
        image_only=True,
    )
    return result


@router.get("/media/{filename}", tags=["media"])
async def serve_media(
    filename: str,
    range_header: str | None = Header(default=None, alias="Range"),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
):
    if not _FILENAME_RE.fullmatch(filename):
        raise _error(404, "Medya bulunamadı.", "MEDIA_NOT_FOUND")
    asset = await db.scalar(select(MediaAsset).where(MediaAsset.stored_name == filename).limit(1))
    if asset is None:
        raise _error(404, "Medya bulunamadı.", "MEDIA_NOT_FOUND")
    viewer = await _require_user(db, authorization)
    # Match PHP ben_media_is_visible(): a media object is readable only while
    # at least one linked memory is visible to this viewer and not blocked.
    # Pending files are served exclusively through the admin-only quarantine
    # preview route, never through the ordinary media URL.
    if asset.status != "approved":
        raise _error(404, "Medya bulunamadı.", "MEDIA_NOT_FOUND")

    media_path = f"/api/media/{filename}"
    visible_memory = await db.scalar(
        select(Memory.id)
        .where(
            or_(
                Memory.media_url == media_path,
                func.substr(Memory.media_url, -len(media_path)) == media_path,
            ),
            _visible_clause(viewer.id),
        )
        .limit(1)
    )
    visible_avatar = await db.scalar(
        select(User.id)
        .where(
            or_(
                User.avatar_url == media_path,
                func.substr(User.avatar_url, -len(media_path)) == media_path,
            ),
            not_(
                exists().where(
                    or_(
                        and_(UserBlock.blocker_id == viewer.id, UserBlock.blocked_id == User.id),
                        and_(UserBlock.blocker_id == User.id, UserBlock.blocked_id == viewer.id),
                    )
                )
            ),
        )
        .limit(1)
    )
    # The owner may preview their own approved upload before linking it to a
    # memory or profile. Other viewers must have a visible memory/profile ref.
    if viewer.id != asset.owner_id and visible_memory is None and visible_avatar is None:
        raise _error(404, "Medya bulunamadı.", "MEDIA_NOT_FOUND")

    path = _storage_root() / asset.stored_name
    if not path.is_file() or path.is_symlink():
        raise _error(404, "Medya dosyası bulunamadı.", "MEDIA_NOT_FOUND")
    selected = _parse_range(range_header, asset.byte_size)
    if selected is None:
        start, end, status_code = 0, asset.byte_size - 1, 200
    else:
        start, end = selected
        status_code = 206
    length = max(0, end - start + 1)
    headers = {
        "Accept-Ranges": "bytes",
        "Content-Length": str(length),
        "Cache-Control": "private, no-store",
        "X-Content-Type-Options": "nosniff",
    }
    if status_code == 206:
        headers["Content-Range"] = f"bytes {start}-{end}/{asset.byte_size}"
    return StreamingResponse(
        _file_iterator(path, start, length),
        status_code=status_code,
        media_type=asset.mime_type,
        headers=headers,
    )


@router.get("/admin/media-moderation", tags=["media"])
async def list_media_moderation(
    status: str = "review",
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict]:
    await _require_admin(authorization, db)
    if status not in {"review", "approved", "rejected"}:
        raise _error(
            422,
            "Medya inceleme durumu geçersiz.",
            "INVALID_MEDIA_REVIEW_STATUS",
        )

    # The legacy moderation queue uses "review"; the Python asset lifecycle
    # stores that state as "pending". Keep the external contract unchanged.
    database_status = "pending" if status == "review" else status
    rows = (
        await db.execute(
            select(MediaAsset, User.username)
            .outerjoin(User, User.id == MediaAsset.owner_id)
            .where(MediaAsset.status == database_status)
            .order_by(MediaAsset.created_at.asc(), MediaAsset.stored_name.asc())
            .limit(100)
        )
    ).all()
    result: list[dict] = []
    for asset, username in rows:
        categories = asset.moderation_categories or {}
        if isinstance(categories, dict):
            category_names = sorted(
                str(name) for name, flagged in categories.items() if bool(flagged)
            )
        elif isinstance(categories, list):
            category_names = [str(name) for name in categories]
        else:
            category_names = []
        result.append(
            {
                "id": asset.id,
                "filename": asset.stored_name,
                "user_id": asset.owner_id,
                "username": username,
                "mime": asset.mime_type,
                "status": "review" if asset.status == "pending" else asset.status,
                "provider": asset.moderation_provider,
                "categories": category_names,
                "moderated_at": (
                    asset.moderation_checked_at or asset.created_at
                ).isoformat()
                if asset.moderation_checked_at or asset.created_at
                else None,
                "reviewed_by": asset.reviewed_by,
                "reviewed_at": (
                    asset.reviewed_at.isoformat() if asset.reviewed_at else None
                ),
                # Additional integrity metadata is safe for the authenticated
                # admin UI and is ignored by the legacy Flutter contract.
                "byte_size": asset.byte_size,
                "sha256": asset.sha256,
                "moderation_flagged": asset.moderation_flagged,
                "moderation_error": asset.moderation_error,
            }
        )
    return result


@router.get(
    "/admin/media-moderation/{filename}/preview",
    tags=["media"],
)
async def preview_media_moderation(
    filename: str,
    range_header: str | None = Header(default=None, alias="Range"),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
):
    await _require_admin(authorization, db)
    if not _FILENAME_RE.fullmatch(filename):
        raise _error(404, "İncelenecek medya bulunamadı.", "MEDIA_REVIEW_NOT_FOUND")
    asset = await db.scalar(
        select(MediaAsset)
        .where(MediaAsset.stored_name == filename, MediaAsset.status == "pending")
        .limit(1)
    )
    allowed_preview_mimes = {
        "image/jpeg",
        "image/png",
        "image/webp",
        "video/mp4",
        "video/quicktime",
        "video/webm",
    }
    if asset is None or asset.mime_type not in allowed_preview_mimes:
        raise _error(404, "İncelenecek medya bulunamadı.", "MEDIA_REVIEW_NOT_FOUND")

    quarantine_root = _quarantine_root()
    preview_path = quarantine_root / asset.stored_name
    if (
        preview_path.is_symlink()
        or not preview_path.is_file()
        or preview_path.resolve().parent != quarantine_root.resolve()
    ):
        raise _error(404, "İncelenecek medya dosyası bulunamadı.", "MEDIA_REVIEW_NOT_FOUND")

    selected = _parse_range(range_header, asset.byte_size)
    if selected is None:
        start, end, status_code = 0, asset.byte_size - 1, 200
    else:
        start, end = selected
        status_code = 206
    length = max(0, end - start + 1)
    headers = {
        "Accept-Ranges": "bytes",
        "Content-Length": str(length),
        "Cache-Control": "private, no-store",
        "Content-Disposition": f'inline; filename="{filename}"',
        "X-Content-Type-Options": "nosniff",
    }
    if status_code == 206:
        headers["Content-Range"] = f"bytes {start}-{end}/{asset.byte_size}"
    return StreamingResponse(
        _file_iterator(preview_path, start, length),
        status_code=status_code,
        media_type=asset.mime_type,
        headers=headers,
    )


@router.post(
    "/admin/media-moderation/{filename}/resolve",
    tags=["media"],
)
async def resolve_media_moderation_by_filename(
    filename: str,
    payload: dict,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
):
    await _require_admin(authorization, db)
    if not _FILENAME_RE.fullmatch(filename):
        raise _error(404, "Medya incelemesi bulunamadı.", "MEDIA_REVIEW_NOT_FOUND")
    asset = await db.scalar(
        select(MediaAsset).where(MediaAsset.stored_name == filename).limit(1)
    )
    if asset is None:
        raise _error(404, "Medya incelemesi bulunamadı.", "MEDIA_REVIEW_NOT_FOUND")
    result = await update_media_moderation(
        media_id=asset.id,
        payload=payload,
        authorization=authorization,
        db=db,
    )
    return {"ok": True, "filename": filename, "status": result["status"]}


@router.post("/admin/media-moderation/{media_id:int}/status", tags=["media"])
async def update_media_moderation(
    media_id: int,
    payload: dict,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
):
    admin = await _require_admin(authorization, db)
    status_value = str(payload.get("status", "")).strip()
    if status_value not in {"approved", "rejected"}:
        raise _error(422, "Moderasyon durumu onay veya ret olmalı.", "INVALID_MODERATION_STATUS")
    asset = await db.get(MediaAsset, media_id)
    if asset is None:
        raise _error(404, "Medya bulunamadı.", "MEDIA_NOT_FOUND")
    if asset.status != "pending":
        raise _error(409, "Yalnızca bekleyen medya değerlendirilebilir.", "MEDIA_ALREADY_REVIEWED")

    quarantine_path = _quarantine_root() / asset.stored_name
    public_path = _storage_root() / asset.stored_name
    if not quarantine_path.is_file() or quarantine_path.is_symlink():
        raise _error(409, "Karantinadaki medya dosyası bulunamadı.", "MEDIA_QUARANTINE_FILE_MISSING")

    if status_value == "approved":
        digest = hashlib.sha256()
        byte_size = 0
        with quarantine_path.open("rb") as source:
            while True:
                chunk = source.read(_CHUNK_SIZE)
                if not chunk:
                    break
                digest.update(chunk)
                byte_size += len(chunk)
        if byte_size != asset.byte_size or digest.hexdigest() != asset.sha256:
            raise _error(409, "Medya dosyası doğrulaması başarısız.", "MEDIA_INTEGRITY_MISMATCH")
        with quarantine_path.open("rb") as source:
            detected = _detect_mime(source.read(64))
        if detected is None or detected[0] != asset.mime_type:
            raise _error(409, "Medya dosyasının türü yükleme kaydıyla eşleşmiyor.", "MEDIA_TYPE_MISMATCH")
        if public_path.exists():
            raise _error(409, "Aynı medya adı yayın klasöründe zaten mevcut.", "MEDIA_DESTINATION_CONFLICT")
        try:
            os.replace(quarantine_path, public_path)
        except OSError:
            raise _error(503, "Medya yayın klasörüne taşınamadı.", "MEDIA_PROMOTION_FAILED") from None
        reviewed_at = datetime.now(UTC)
        asset.status = "approved"
        asset.reviewed_by = admin.id
        asset.approved_at = reviewed_at
        asset.reviewed_at = reviewed_at
        try:
            await db.commit()
        except Exception:
            await db.rollback()
            try:
                os.replace(public_path, quarantine_path)
            except OSError:
                pass
            raise
    else:
        asset.status = "rejected"
        asset.reviewed_by = admin.id
        asset.approved_at = None
        asset.reviewed_at = datetime.now(UTC)
        await db.commit()
        try:
            quarantine_path.unlink(missing_ok=True)
        except OSError:
            # The rejected asset remains hidden even if a temporary disk error
            # prevents physical cleanup; an operator can reconcile the orphan.
            pass
    return {"ok": True, "id": asset.id, "status": asset.status}
