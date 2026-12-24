from datetime import UTC, datetime, timedelta
import hashlib
import re
import secrets

from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.models.identity import Session

_TOKEN_RE = re.compile(r"^[A-Za-z0-9._~-]{20,512}$")


def token_digest(token: str) -> str:
    return "sha256:" + hashlib.sha256(token.encode("ascii")).hexdigest()


def valid_bearer_token(token: str) -> bool:
    return bool(_TOKEN_RE.fullmatch(token))


async def create_session(db: AsyncSession, user_id: int) -> str:
    token = secrets.token_hex(32)
    expires_at = datetime.now(UTC) + timedelta(days=get_settings().session_lifetime_days)
    db.add(Session(token=token_digest(token), user_id=user_id, expires_at=expires_at))
    await db.flush()
    return token
