from __future__ import annotations

import base64
import hashlib
import json
import time
from typing import Any

import httpx
from cryptography.fernet import Fernet, InvalidToken
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, padding
from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature

from app.config import get_settings
from app.models.connect import Notification


class PushConfigurationError(RuntimeError):
    """Raised when a push provider is not configured or its credentials are invalid."""


class PushDeliveryError(RuntimeError):
    def __init__(
        self,
        message: str,
        *,
        invalid_token: bool = False,
        retryable: bool = True,
    ) -> None:
        super().__init__(message)
        self.invalid_token = invalid_token
        self.retryable = retryable


def _fernet() -> Fernet:
    key = (get_settings().push_token_encryption_key or "").strip()
    if not key:
        raise PushConfigurationError("push_token_encryption_not_configured")
    try:
        return Fernet(key.encode("ascii"))
    except (UnicodeEncodeError, ValueError):
        raise PushConfigurationError("push_token_encryption_key_invalid") from None


def encrypt_push_token(token: str) -> str:
    normalized = token.strip()
    if not normalized or len(normalized) > 4096 or any(ord(ch) < 33 or ord(ch) > 126 for ch in normalized):
        raise ValueError("invalid_push_token")
    return _fernet().encrypt(normalized.encode("utf-8")).decode("ascii")


def decrypt_push_token(ciphertext: str) -> str:
    try:
        token = _fernet().decrypt(ciphertext.encode("ascii")).decode("utf-8")
    except (InvalidToken, UnicodeEncodeError, UnicodeDecodeError, ValueError):
        raise PushConfigurationError("push_token_decryption_failed") from None
    if not token or len(token) > 4096:
        raise PushConfigurationError("push_token_decryption_failed")
    return token


def push_token_digest(token: str) -> str:
    return hashlib.sha256(token.strip().encode("utf-8")).hexdigest()


def _b64url(value: bytes) -> str:
    return base64.urlsafe_b64encode(value).rstrip(b"=").decode("ascii")


def _pem_bytes(value: str) -> bytes:
    return value.replace("\\n", "\n").encode("utf-8")


def _rs256_jwt(private_key_pem: str, claims: dict[str, Any]) -> str:
    header = {"alg": "RS256", "typ": "JWT"}
    encoded_header = _b64url(json.dumps(header, separators=(",", ":"), sort_keys=True).encode())
    encoded_claims = _b64url(json.dumps(claims, separators=(",", ":"), sort_keys=True).encode())
    signing_input = f"{encoded_header}.{encoded_claims}".encode("ascii")
    try:
        private_key = serialization.load_pem_private_key(_pem_bytes(private_key_pem), password=None)
        signature = private_key.sign(signing_input, padding.PKCS1v15(), hashes.SHA256())
    except (TypeError, ValueError):
        raise PushConfigurationError("push_private_key_invalid") from None
    return f"{encoded_header}.{encoded_claims}.{_b64url(signature)}"


def _es256_jwt(private_key_pem: str, key_id: str, team_id: str) -> str:
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    claims = {"iss": team_id, "iat": int(time.time())}
    encoded_header = _b64url(json.dumps(header, separators=(",", ":"), sort_keys=True).encode())
    encoded_claims = _b64url(json.dumps(claims, separators=(",", ":"), sort_keys=True).encode())
    signing_input = f"{encoded_header}.{encoded_claims}".encode("ascii")
    try:
        private_key = serialization.load_pem_private_key(_pem_bytes(private_key_pem), password=None)
        if not isinstance(private_key, ec.EllipticCurvePrivateKey):
            raise TypeError("expected an EC private key")
        der_signature = private_key.sign(signing_input, ec.ECDSA(hashes.SHA256()))
        r_value, s_value = decode_dss_signature(der_signature)
        signature = r_value.to_bytes(32, "big") + s_value.to_bytes(32, "big")
    except (TypeError, ValueError):
        raise PushConfigurationError("apns_private_key_invalid") from None
    return f"{encoded_header}.{encoded_claims}.{_b64url(signature)}"


_fcm_cache: tuple[str, str, float] | None = None


async def _fcm_access_token() -> tuple[str, str]:
    global _fcm_cache
    now = time.time()
    if _fcm_cache is not None:
        token, project_id, expires_at = _fcm_cache
        if expires_at > now + 60:
            return token, project_id

    raw = (get_settings().fcm_service_account_json or "").strip()
    if not raw:
        raise PushConfigurationError("fcm_service_account_not_configured")
    try:
        account = json.loads(raw)
        client_email = str(account["client_email"])
        project_id = str(account["project_id"])
        private_key = str(account["private_key"])
    except (KeyError, TypeError, ValueError):
        raise PushConfigurationError("fcm_service_account_invalid") from None

    issued_at = int(now)
    assertion = _rs256_jwt(
        private_key,
        {
            "iss": client_email,
            "scope": "https://www.googleapis.com/auth/firebase.messaging",
            "aud": "https://oauth2.googleapis.com/token",
            "iat": issued_at,
            "exp": issued_at + 3600,
        },
    )
    try:
        async with httpx.AsyncClient(timeout=12.0) as client:
            response = await client.post(
                "https://oauth2.googleapis.com/token",
                data={
                    "grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer",
                    "assertion": assertion,
                },
            )
            response.raise_for_status()
            result = response.json()
        access_token = str(result["access_token"])
        expires_in = int(result.get("expires_in", 3600))
    except httpx.HTTPStatusError as exc:
        if exc.response.status_code in {400, 401, 403}:
            raise PushConfigurationError("fcm_oauth_credentials_rejected") from None
        raise PushDeliveryError(
            "fcm_oauth_exchange_failed",
            retryable=exc.response.status_code >= 500 or exc.response.status_code == 429,
        ) from None
    except (httpx.HTTPError, KeyError, TypeError, ValueError):
        raise PushDeliveryError("fcm_oauth_exchange_failed") from None

    if not access_token or expires_in <= 0:
        raise PushDeliveryError("fcm_oauth_response_invalid")
    _fcm_cache = (access_token, project_id, now + expires_in)
    return access_token, project_id


def _fcm_error_has_unregistered_token(payload: Any) -> bool:
    if not isinstance(payload, dict):
        return False
    error = payload.get("error")
    if not isinstance(error, dict):
        return False
    if str(error.get("status", "")).upper() == "UNREGISTERED":
        return True
    details = error.get("details")
    if not isinstance(details, list):
        return False
    return any(
        isinstance(detail, dict)
        and str(detail.get("errorCode", "")).upper() == "UNREGISTERED"
        for detail in details
    )


async def _send_fcm(
    target: str,
    notification: Notification,
    data: dict[str, str],
    *,
    target_type: str,
) -> str:
    access_token, project_id = await _fcm_access_token()
    body = (notification.text or "").strip()[:3500] or "Yeni bir bildirimin var."
    payload = {
        "message": {
            target_type: target,
            "notification": {"title": "BEN", "body": body},
            "data": data,
            "android": {"priority": "HIGH"},
            "apns": {
                "headers": {"apns-priority": "10"},
                "payload": {"aps": {"sound": "default"}},
            },
        }
    }
    try:
        async with httpx.AsyncClient(timeout=12.0) as client:
            response = await client.post(
                f"https://fcm.googleapis.com/v1/projects/{project_id}/messages:send",
                headers={
                    "Authorization": f"Bearer {access_token}",
                    "Content-Type": "application/json",
                    "User-Agent": "BENApp-API/1.0",
                },
                json=payload,
            )
        if response.status_code >= 400:
            if response.status_code in {401, 403}:
                raise PushConfigurationError("fcm_provider_credentials_rejected")
            try:
                error_payload = response.json()
            except ValueError:
                error_payload = {}
            invalid = _fcm_error_has_unregistered_token(error_payload)
            raise PushDeliveryError(
                f"fcm_http_{response.status_code}",
                invalid_token=invalid,
                retryable=response.status_code >= 500 or response.status_code == 429,
            )
        try:
            result = response.json()
        except ValueError:
            raise PushDeliveryError("fcm_response_invalid") from None
    except httpx.HTTPError:
        raise PushDeliveryError("fcm_transport_error") from None
    name = result.get("name") if isinstance(result, dict) else None
    if not isinstance(name, str) or not name.strip():
        raise PushDeliveryError("fcm_message_id_missing")
    return name.strip()


async def _send_apns(token: str, notification: Notification, data: dict[str, str]) -> str:
    settings = get_settings()
    key_id = (settings.apns_key_id or "").strip()
    team_id = (settings.apns_team_id or "").strip()
    bundle_id = (settings.apns_bundle_id or "").strip()
    private_key = (settings.apns_private_key or "").strip()
    if not all((key_id, team_id, bundle_id, private_key)):
        raise PushConfigurationError("apns_credentials_not_configured")

    bearer = _es256_jwt(private_key, key_id, team_id)
    host = "https://api.sandbox.push.apple.com" if settings.apns_use_sandbox else "https://api.push.apple.com"
    payload = {
        "aps": {
            "alert": {
                "title": "BEN",
                "body": (notification.text or "").strip()[:3500] or "Yeni bir bildirimin var.",
            },
            "sound": "default",
        },
        **data,
    }
    try:
        async with httpx.AsyncClient(http2=True, timeout=12.0) as client:
            response = await client.post(
                f"{host}/3/device/{token}",
                headers={
                    "Authorization": f"bearer {bearer}",
                    "apns-topic": bundle_id,
                    "apns-push-type": "alert",
                    "apns-priority": "10",
                    "User-Agent": "BENApp-API/1.0",
                },
                json=payload,
            )
        if response.status_code >= 400:
            reason = ""
            try:
                reason = str(response.json().get("reason", ""))
            except (ValueError, AttributeError):
                pass
            if response.status_code == 403:
                raise PushConfigurationError("apns_provider_credentials_rejected")
            invalid = response.status_code == 410 or reason == "Unregistered"
            raise PushDeliveryError(
                f"apns_http_{response.status_code}:{reason[:80]}",
                invalid_token=invalid,
                retryable=response.status_code >= 500 or response.status_code == 429,
            )
        return str(response.headers.get("apns-id", ""))
    except httpx.HTTPError:
        raise PushDeliveryError("apns_transport_error") from None


async def send_push_notification(
    provider: str,
    token: str,
    notification: Notification,
    *,
    token_type: str = "fcm_token",
) -> str:
    data = {
        "notification_id": str(notification.id),
        "target_type": str(notification.target_type or ""),
        "target_id": str(notification.target_id or ""),
        "target_comment_id": str(notification.target_comment_id or ""),
    }
    if provider == "fcm":
        if token_type == "fcm_fid":
            target_type = "fid"
        elif token_type == "fcm_token":
            target_type = "token"
        else:
            raise PushConfigurationError("fcm_target_type_not_supported")
        return await _send_fcm(
            token,
            notification,
            data,
            target_type=target_type,
        )
    if provider == "apns":
        if token_type not in {"", "apns_token"}:
            raise PushConfigurationError("apns_target_type_not_supported")
        return await _send_apns(token, notification, data)
    raise PushConfigurationError("push_provider_not_supported")
