import json
import re
import unicodedata

from fastapi import HTTPException

from app.config import get_settings


def enforce_text_moderation(value: str, content_type: str) -> None:
    settings = get_settings()
    if not settings.moderation_required:
        return

    raw_terms = settings.moderation_blocked_terms_json
    if not raw_terms:
        raise HTTPException(
            status_code=503,
            detail={
                "message": "İçerik moderasyonu yapılandırılmamış.",
                "code": "MODERATION_NOT_CONFIGURED",
            },
        )

    try:
        decoded = json.loads(raw_terms)
    except (TypeError, ValueError):
        decoded = None

    if not isinstance(decoded, list) or not decoded or any(
        not isinstance(term, str) or not term.strip() for term in decoded
    ):
        raise HTTPException(
            status_code=503,
            detail={
                "message": "İçerik moderasyonu yapılandırılmamış.",
                "code": "MODERATION_NOT_CONFIGURED",
            },
        )

    candidate = unicodedata.normalize("NFKC", value).casefold()
    for raw_term in decoded:
        term = unicodedata.normalize("NFKC", raw_term.strip()).casefold()
        pattern = r"(?<!\w)" + re.escape(term) + r"(?!\w)"
        if re.search(pattern, candidate, flags=re.UNICODE):
            raise HTTPException(
                status_code=422,
                detail={
                    "message": "Bu içerik topluluk kurallarına uygun değil.",
                    "code": "CONTENT_NOT_ALLOWED",
                },
            )
