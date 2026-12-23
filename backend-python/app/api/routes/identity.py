from datetime import UTC, datetime, timedelta
import hashlib
import html
import secrets
import re
from typing import Any

from fastapi import APIRouter, Depends, Header, HTTPException, Request, status
import httpx
from pydantic import BaseModel, Field
from sqlalchemy import delete, or_, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.database import get_db
from app.models.identity import Session, User
from app.models.recovery import PasswordRecoveryCode
from app.services.passwords import (
    hash_password,
    needs_password_rehash,
    password_meets_policy,
    verify_password,
)
from app.services.rate_limits import enforce_rate_limit
from app.services.sessions import create_session, token_digest, valid_bearer_token

router = APIRouter()
_EMAIL_RE = re.compile(r"^[^\s@]+@[^\s@]+\.[^\s@]+$")


class RegisterBody(BaseModel):
    username: str = Field(min_length=3, max_length=64)
    email: str = Field(min_length=5, max_length=320)
    password: str = Field(min_length=8)


class LoginBody(BaseModel):
    email: str = Field(min_length=1, max_length=320)
    password: str = Field(min_length=1, max_length=72)


class ChangePasswordBody(BaseModel):
    current_password: str = Field(min_length=1, max_length=72)
    new_password: str = Field(min_length=8, max_length=72)


class PasswordRecoveryRequestBody(BaseModel):
    email: str = Field(min_length=5, max_length=320)


class PasswordRecoveryCompleteBody(BaseModel):
    email: str = Field(min_length=5, max_length=320)
    code: str = Field(min_length=8, max_length=8)
    new_password: str = Field(min_length=8, max_length=72)


def _user_json(user: User, *, include_created_at: bool = False) -> dict[str, Any]:
    payload = {
        "id": user.id,
        "username": user.username,
        "email": user.email,
        "xp": user.xp,
        "coins": user.coins,
        "bio": user.bio,
        "avatar_url": user.avatar_url,
        "bio_font": user.bio_font,
        "bio_color": user.bio_color,
    }
    if include_created_at:
        payload["created_at"] = user.created_at.isoformat() if user.created_at else None
    return payload


def _ip_hash(request: Request) -> str:
    address = request.client.host if request.client else "unknown"
    return hashlib.sha256(address.encode("utf-8")).hexdigest()


async def _resolve_user(
    db: AsyncSession,
    authorization: str | None,
) -> tuple[User, str]:
    if not authorization:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail={"message": "Oturum gerekli.", "code": "AUTH_REQUIRED"},
        )
    scheme, _, token = authorization.partition(" ")
    token = token.strip()
    if scheme.lower() != "bearer" or not valid_bearer_token(token):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail={"message": "Oturum gerekli.", "code": "AUTH_REQUIRED"},
        )

    session_row = (
        await db.execute(
            select(Session).where(
                Session.token == token_digest(token),
                Session.expires_at > datetime.now(UTC),
            )
        )
    ).scalar_one_or_none()
    if session_row is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail={"message": "Oturum süresi dolmuş.", "code": "SESSION_EXPIRED"},
        )

    user = await db.get(User, session_row.user_id)
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail={"message": "Oturum süresi dolmuş.", "code": "SESSION_EXPIRED"},
        )
    return user, token


@router.post("/auth/register", tags=["identity"])
async def register(
    body: RegisterBody,
    request: Request,
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    username = body.username.strip()
    email = body.email.strip().lower()
    password = body.password

    if len(username) < 3:
        raise HTTPException(422, detail={"message": "Kullanıcı adı en az 3 karakter olmalı.", "code": "INVALID_USERNAME"})
    if not _EMAIL_RE.fullmatch(email):
        raise HTTPException(422, detail={"message": "Geçerli bir e-posta gir.", "code": "INVALID_EMAIL"})
    if not password_meets_policy(password):
        raise HTTPException(422, detail={"message": "Şifre en az 8 karakter olmalı ve 72 baytı geçmemeli.", "code": "INVALID_PASSWORD"})

    await enforce_rate_limit(
        db,
        f"register-ip:{_ip_hash(request)}",
        limit=10,
        window_seconds=3600,
    )
    await enforce_rate_limit(
        db,
        f"register-email:{hashlib.sha256(email.encode()).hexdigest()}",
        limit=3,
        window_seconds=86400,
    )

    exists = (
        await db.execute(
            select(User.id).where(or_(User.email == email, User.username == username)).limit(1)
        )
    ).scalar_one_or_none()
    if exists is not None:
        raise HTTPException(409, detail={"message": "E-posta veya kullanıcı adı zaten kayıtlı.", "code": "ACCOUNT_EXISTS"})

    user = User(username=username, email=email, password_hash=hash_password(password))
    db.add(user)
    try:
        await db.flush()
        token = await create_session(db, user.id)
        await db.commit()
    except IntegrityError:
        await db.rollback()
        raise HTTPException(409, detail={"message": "E-posta veya kullanıcı adı zaten kayıtlı.", "code": "ACCOUNT_EXISTS"}) from None

    return {"ok": True, "token": token, "user": _user_json(user)}


@router.post("/auth/login", tags=["identity"])
async def login(
    body: LoginBody,
    request: Request,
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    email = body.email.strip().lower()
    await enforce_rate_limit(
        db,
        f"login-ip:{_ip_hash(request)}",
        limit=80,
        window_seconds=3600,
    )
    await enforce_rate_limit(
        db,
        f"login-email:{hashlib.sha256(email.encode()).hexdigest()}",
        limit=10,
        window_seconds=900,
    )

    user = (
        await db.execute(select(User).where(User.email == email).limit(1))
    ).scalar_one_or_none()
    if user is None or not verify_password(body.password, user.password_hash):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail={"message": "E-posta veya şifre hatalı.", "code": "INVALID_CREDENTIALS"},
        )

    if needs_password_rehash(user.password_hash):
        user.password_hash = hash_password(body.password)

    token = await create_session(db, user.id)
    await db.commit()
    return {"ok": True, "token": token, "user": _user_json(user)}


@router.get("/auth/me", tags=["identity"])
async def me(
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user, _ = await _resolve_user(db, authorization)
    # The legacy PHP auth/me response included created_at; registration and
    # login intentionally retain their older, smaller user payload.
    return {"ok": True, "user": _user_json(user, include_created_at=True)}


@router.post("/auth/logout", tags=["identity"])
async def logout(
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    if authorization:
        scheme, _, token = authorization.partition(" ")
        token = token.strip()
        if scheme.lower() == "bearer" and valid_bearer_token(token):
            await db.execute(delete(Session).where(Session.token == token_digest(token)))
            await db.commit()
    return {"ok": True}


@router.post("/account/password", tags=["identity"])
async def change_password(
    body: ChangePasswordBody,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user, current_token = await _resolve_user(db, authorization)
    if not password_meets_policy(body.new_password):
        raise HTTPException(422, detail={"message": "Yeni şifre en az 8 karakter olmalı ve 72 baytı geçmemeli.", "code": "INVALID_PASSWORD"})
    if not verify_password(body.current_password, user.password_hash):
        raise HTTPException(403, detail={"message": "Mevcut şifren doğru değil.", "code": "PASSWORD_CONFIRMATION_FAILED"})
    if verify_password(body.new_password, user.password_hash):
        raise HTTPException(422, detail={"message": "Yeni şifren mevcut şifrenle aynı olamaz.", "code": "PASSWORD_UNCHANGED"})

    user.password_hash = hash_password(body.new_password)
    await db.flush()
    result = await db.execute(
        delete(Session).where(
            Session.user_id == user.id,
            Session.token != token_digest(current_token),
        )
    )
    revoked = result.rowcount or 0
    await db.commit()
    return {"ok": True, "password_changed": True, "other_sessions_revoked": revoked}



async def _send_password_recovery_email(email: str, code: str, username: str) -> None:
    settings = get_settings()
    api_key = (settings.resend_api_key or "").strip()
    sender = (settings.mail_from or "").strip()
    if not api_key or not sender:
        raise HTTPException(
            503,
            detail={"message": "BEN e-posta gönderim hizmeti sunucuda henüz yapılandırılmadı.", "code": "PASSWORD_RECOVERY_UNAVAILABLE"},
        )

    safe_name = html.escape(username, quote=True)
    safe_code = html.escape(code, quote=True)
    payload = {
        "from": sender,
        "to": [email],
        "subject": "BEN hesabın için şifre yenileme kodu",
        "text": (
            f"Merhaba {username},\n\nBEN hesabının şifresini yenilemek için bu kodu kullan: {code}"
            "\n\nKod 15 dakika geçerlidir. Bu isteği sen yapmadıysan e-postayı yok sayabilirsin."
        ),
        "html": (
            '<div style="font-family:Arial,sans-serif;color:#111827;line-height:1.6">'
            "<h2>BEN hesabı şifre yenileme</h2>"
            f"<p>Merhaba {safe_name},</p>"
            "<p>Şifreni yenilemek için aşağıdaki tek kullanımlık kodu BEN uygulamasına gir:</p>"
            f'<p style="font-size:30px;font-weight:700;letter-spacing:8px">{safe_code}</p>'
            "<p>Bu kod 15 dakika geçerlidir. Bu isteği sen yapmadıysan e-postayı yok sayabilirsin.</p>"
            "</div>"
        ),
    }
    try:
        async with httpx.AsyncClient(timeout=12.0) as client:
            response = await client.post(
                "https://api.resend.com/emails",
                headers={
                    "Authorization": f"Bearer {api_key}",
                    "User-Agent": "BENApp-API/1.0",
                },
                json=payload,
            )
            response.raise_for_status()
    except httpx.HTTPError:
        raise HTTPException(
            503,
            detail={"message": "Şu anda doğrulama e-postası gönderilemedi. Daha sonra tekrar dene.", "code": "PASSWORD_RECOVERY_UNAVAILABLE"},
        ) from None


@router.post("/auth/password/recovery/request", tags=["identity"])
async def request_password_recovery(
    body: PasswordRecoveryRequestBody,
    request: Request,
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    email = body.email.strip().lower()
    if not _EMAIL_RE.fullmatch(email):
        raise HTTPException(422, detail={"message": "Geçerli bir e-posta adresi gir.", "code": "INVALID_EMAIL"})

    settings = get_settings()
    # Check configuration before account lookup so this endpoint never reveals
    # registered addresses while the outbound mail provider is unavailable.
    if not (settings.resend_api_key or "").strip() or not (settings.mail_from or "").strip():
        raise HTTPException(
            503,
            detail={"message": "BEN e-posta gönderim hizmeti sunucuda henüz yapılandırılmadı.", "code": "PASSWORD_RECOVERY_UNAVAILABLE"},
        )

    await enforce_rate_limit(db, f"password-recovery-ip:{_ip_hash(request)}", limit=10, window_seconds=3600)
    await enforce_rate_limit(
        db,
        f"password-recovery-email:{hashlib.sha256(email.encode()).hexdigest()}",
        limit=3,
        window_seconds=900,
    )

    user = await db.scalar(select(User).where(User.email == email).limit(1))
    if user is None:
        return {"accepted": True}

    code = f"{secrets.randbelow(100_000_000):08d}"
    code_hash = hash_password(code)
    recovery = await db.get(PasswordRecoveryCode, user.id)
    now = datetime.now(UTC)
    if recovery is None:
        recovery = PasswordRecoveryCode(
            user_id=user.id,
            code_hash=code_hash,
            attempts=0,
            expires_at=now.replace(microsecond=0) + timedelta(minutes=15),
        )
        db.add(recovery)
    else:
        recovery.code_hash = code_hash
        recovery.attempts = 0
        recovery.expires_at = now + timedelta(minutes=15)
        recovery.created_at = now
    await db.commit()

    try:
        await _send_password_recovery_email(email, code, user.username)
    except HTTPException:
        await db.execute(
            delete(PasswordRecoveryCode).where(
                PasswordRecoveryCode.user_id == user.id,
                PasswordRecoveryCode.code_hash == code_hash,
            )
        )
        await db.commit()
        raise
    return {"accepted": True}


@router.post("/auth/password/recovery/complete", tags=["identity"])
async def complete_password_recovery(
    body: PasswordRecoveryCompleteBody,
    request: Request,
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    email = body.email.strip().lower()
    code = body.code.strip()
    if not _EMAIL_RE.fullmatch(email) or not re.fullmatch(r"\d{8}", code):
        raise HTTPException(422, detail={"message": "Kod hatalı veya süresi dolmuş.", "code": "INVALID_PASSWORD_RECOVERY"})
    if not password_meets_policy(body.new_password):
        raise HTTPException(422, detail={"message": "Yeni şifre en az 8 karakter olmalı ve 72 baytı geçmemeli.", "code": "INVALID_PASSWORD"})

    await enforce_rate_limit(db, f"password-recovery-complete-ip:{_ip_hash(request)}", limit=12, window_seconds=900)
    await enforce_rate_limit(
        db,
        f"password-recovery-complete-email:{hashlib.sha256(email.encode()).hexdigest()}",
        limit=8,
        window_seconds=900,
    )
    user = await db.scalar(select(User).where(User.email == email).limit(1))
    if user is None:
        raise HTTPException(422, detail={"message": "Kod hatalı veya süresi dolmuş.", "code": "INVALID_PASSWORD_RECOVERY"})

    recovery = await db.scalar(
        select(PasswordRecoveryCode)
        .where(PasswordRecoveryCode.user_id == user.id)
        .with_for_update()
        .limit(1)
    )
    expiry = recovery.expires_at if recovery is not None else None
    if expiry is not None and expiry.tzinfo is None:
        expiry = expiry.replace(tzinfo=UTC)
    if recovery is None or recovery.attempts >= 5 or expiry is None or expiry <= datetime.now(UTC):
        raise HTTPException(422, detail={"message": "Kod hatalı veya süresi dolmuş.", "code": "INVALID_PASSWORD_RECOVERY"})

    if not verify_password(code, recovery.code_hash):
        recovery.attempts += 1
        await db.commit()
        raise HTTPException(422, detail={"message": "Kod hatalı veya süresi dolmuş.", "code": "INVALID_PASSWORD_RECOVERY"})

    if verify_password(body.new_password, user.password_hash):
        raise HTTPException(422, detail={"message": "Yeni şifren mevcut şifrenle aynı olamaz.", "code": "PASSWORD_UNCHANGED"})

    current_hash = user.password_hash
    result = await db.execute(
        update(User)
        .where(User.id == user.id, User.password_hash == current_hash)
        .values(password_hash=hash_password(body.new_password))
    )
    if result.rowcount != 1:
        await db.rollback()
        raise HTTPException(409, detail={"message": "Şifre aynı anda başka bir işlemde değiştirilmiş.", "code": "PASSWORD_CHANGED_CONCURRENTLY"})

    await db.execute(delete(Session).where(Session.user_id == user.id))
    await db.delete(recovery)
    await db.commit()
    return {"password_reset": True}
