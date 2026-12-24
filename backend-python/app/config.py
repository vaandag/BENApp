from functools import lru_cache

from fastapi import HTTPException
from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_prefix="BEN_",
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    service_name: str = "BEN API"
    environment: str = "development"
    version: str = "0.2.0"
    api_prefix: str = "/api"
    database_url: str | None = None
    redis_url: str | None = None
    cors_origins: list[str] = Field(default_factory=list)
    session_lifetime_days: int = Field(default=30, ge=1, le=365)
    resend_api_key: str | None = None
    mail_from: str | None = None
    moderation_required: bool = False
    moderation_blocked_terms_json: str | None = None
    turn_urls: str | None = None
    turn_shared_secret: str | None = None
    live_broadcasting_enabled: bool = False
    media_storage_root: str = "./var/media"
    max_upload_bytes: int = Field(default=104857600, ge=1024, le=104857600)
    media_moderation_api_key: str | None = None
    media_moderation_model: str = "omni-moderation-latest"
    media_vision_model: str = "gpt-5.4-mini"
    media_moderation_timeout_seconds: int = Field(default=20, ge=5, le=60)
    admin_user_ids: str = ""
    push_token_encryption_key: str | None = None
    fcm_service_account_json: str | None = None
    apns_key_id: str | None = None
    apns_team_id: str | None = None
    apns_bundle_id: str | None = None
    apns_private_key: str | None = None
    apns_use_sandbox: bool = False
    coin_creator_share_basis_points: int | None = None
    coin_products_json: str | None = None


@lru_cache
def get_settings() -> Settings:
    return Settings()


def require_live_broadcasting_enabled() -> None:
    """Keep live broadcasting out of V1 unless an operator explicitly enables it."""
    if not get_settings().live_broadcasting_enabled:
        raise HTTPException(
            status_code=410,
            detail={
                "message": "Canlı yayın özelliği bu sürümde kullanıma kapalıdır.",
                "code": "LIVE_FEATURE_DISABLED",
            },
        )
