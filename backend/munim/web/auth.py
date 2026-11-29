"""API keys. A route with no configured key is closed, never open."""
import hashlib
import hmac

from fastapi import Header, HTTPException, Query, Request

from ..config import settings


def _matches(given: str | None, *expected: str) -> bool:
    return any(key and given and hmac.compare_digest(given.encode(), key.encode()) for key in expected)


def require_admin(x_api_key: str | None = Header(None)) -> None:
    if not settings.admin_api_key:
        raise HTTPException(503, "ADMIN_API_KEY is not set on the server")
    if not _matches(x_api_key, settings.admin_api_key):
        raise HTTPException(401, "Missing or wrong X-API-Key")


def require_box(x_api_key: str | None = Header(None)) -> None:
    if not settings.box_api_key:
        raise HTTPException(503, "BOX_API_KEY is not set on the server")
    if not _matches(x_api_key, settings.box_api_key, settings.admin_api_key):
        raise HTTPException(401, "Missing or wrong X-API-Key")


def require_webhook(request: Request, x_webhook_secret: str | None = Header(None),
                    authorization: str | None = Header(None), key: str | None = Query(None)) -> None:
    if not settings.webhook_secret:
        raise HTTPException(503, "WEBHOOK_SECRET is not set on the server")
    bearer = authorization.removeprefix("Bearer ").strip() if authorization else None
    if not any(_matches(value, settings.webhook_secret) for value in (x_webhook_secret, bearer, key)):
        raise HTTPException(401, "Wrong webhook secret")


def valid_hmac(body: bytes, signature: str | None) -> bool:
    if not settings.webhook_secret or not signature:
        return False
    expected = hmac.new(settings.webhook_secret.encode(), body, hashlib.sha512).hexdigest()
    return hmac.compare_digest(expected, signature.strip().lower())
