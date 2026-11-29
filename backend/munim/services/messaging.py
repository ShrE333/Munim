"""Outgoing WhatsApp messages: allow list, translation, logging."""
import logging

from .. import db
from ..config import settings
from ..providers import ProviderError, sarvam, waha
from ..util import is_allowed, normalize_phone, now_ms

log = logging.getLogger("munim.messaging")


def translate(text: str, language: str) -> str:
    if language.startswith("en") or not sarvam.configured():
        return text
    try:
        return sarvam.from_english(text, language)
    except ProviderError as exc:
        log.warning("translation failed: %s", exc)
        return text


def send(phone: str, text: str, language: str = "en-IN", link: str | None = None,
         chat_id: str | None = None) -> bool:
    """Sends English `text` in the customer's language. Returns True only if WhatsApp accepted it."""
    number = normalize_phone(phone)
    chat = chat_id or (f"{number}@c.us" if number else "")
    if not chat:
        return False
    if not is_allowed(number):
        log.warning("not sending: number ending %s is not in ALLOWED_NUMBERS", number[-4:])
        return False
    body = translate(text, language)
    if link:
        body = f"{body}\n{link}"  # appended after translation so the URL stays intact
    delivered = True
    try:
        waha.send_text(chat, body)
    except ProviderError as exc:
        log.warning("WhatsApp send failed: %s", exc)
        delivered = False
    db.execute(
        'INSERT INTO munim_messages ("merchantId", "chatId", direction, body, delivered, "createdAt") '
        "VALUES (%s, %s, 'out', %s, %s, %s)",
        (settings.merchant_id, chat, body, delivered, now_ms()),
    )
    return delivered


def notify_owner(text: str) -> None:
    """Optional WhatsApp alert to the shopkeeper's second number."""
    if normalize_phone(settings.owner_phone):
        send(settings.owner_phone, text)
