"""WAHA (WhatsApp HTTP API)."""
import base64
from urllib.parse import quote, urlsplit

from ..config import settings
from . import ProviderError, request


def configured() -> bool:
    return bool(settings.waha_url)


def _call(method: str, path: str, **kwargs):
    if not configured():
        raise ProviderError("WAHA is not configured")
    headers = {"X-Api-Key": settings.waha_api_key} if settings.waha_api_key else {}
    return request("WAHA", method, settings.waha_url + path, headers=headers, **kwargs)


def send_text(chat_id: str, text: str) -> None:
    _call("POST", "/api/sendText", json={"session": settings.waha_session, "chatId": chat_id, "text": text})


def send_image(chat_id: str, png: bytes, caption: str) -> None:
    _call("POST", "/api/sendImage", json={
        "session": settings.waha_session,
        "chatId": chat_id,
        "file": {"mimetype": "image/png", "filename": "qr.png", "data": base64.b64encode(png).decode()},
        "caption": caption,
    })


def phone_for_lid(lid: str) -> str | None:
    """WhatsApp may hide the number behind an @lid id; ask WAHA for the real one."""
    data = _call("GET", f"/api/{settings.waha_session}/lids/{quote(lid, safe='')}").json()
    return data.get("pn")


def download_media(url: str) -> bytes:
    # Keep only the path, so the API key is never sent to any host except ours.
    parts = urlsplit(url)
    path = parts.path + (f"?{parts.query}" if parts.query else "")
    return _call("GET", path).content


def session_info() -> dict:
    return _call("GET", f"/api/sessions/{settings.waha_session}").json()


def set_webhook(url: str, secret: str) -> dict:
    """Replaces the session's webhooks while keeping the rest of its config."""
    config = session_info().get("config") or {}
    config["webhooks"] = [{"url": url, "events": ["message"], "hmac": {"key": secret}}]
    body = {"name": settings.waha_session, "config": config}
    return _call("PUT", f"/api/sessions/{settings.waha_session}", json=body).json()
