from datetime import UTC, datetime
import hashlib
import re
from typing import Any

from fastapi import APIRouter, Depends, Header, HTTPException, Request, status
from pydantic import BaseModel, Field
from sqlalchemy import delete, or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models.identity import Session, User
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


def _user_json(user: User) -> dict[str, Any]:
    return {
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
    return {"ok": True, "user": _user_json(user)}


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
