"""API used by the Raspberry Pi soundbox."""
import base64
import logging
import time

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile
from pydantic import BaseModel

from .. import db
from ..config import settings
from ..providers import ProviderError, sarvam
from ..services import assistant, events, insights, messaging, screen, shop, speech
from ..util import language_code
from .auth import require_box

router = APIRouter(prefix="/api/box", dependencies=[Depends(require_box)])
log = logging.getLogger("munim.box")
MAX_AUDIO = 2_000_000  # about 60 seconds of 16 kHz mono
STATS_SECONDS = 6
_stats: dict = {"at": 0.0, "data": None}
GREETINGS = {"hi-IN": "जी, बोलिए", "mr-IN": "हो, बोला", "en-IN": "Yes, tell me"}


def _audio(text: str, language: str, premium: bool = False) -> str | None:
    data = speech.synthesize(text, language, premium)
    return base64.b64encode(data).decode() if data else None


def _respond(text: str, language: str | None) -> dict:
    result = assistant.handle(text, language, session="box")
    if result.get("ignored"):
        return {"ignored": True, "heard": result["heard"]}
    result["audio"] = _audio(result["reply"], result["language"])
    return result


class TextIn(BaseModel):
    text: str
    language: str | None = None


@router.post("/command")
def command(audio: UploadFile = File(...), requireWake: bool = Form(False)):
    data = audio.file.read(MAX_AUDIO + 1)
    if len(data) > MAX_AUDIO:
        raise HTTPException(413, "Recording is too long")
    if not sarvam.configured():
        raise HTTPException(503, "SARVAM_API_KEY is needed to understand speech")
    try:
        heard, language = speech.transcribe(data)
    except ProviderError as exc:
        raise HTTPException(502, str(exc)) from exc
    if not heard or (requireWake and not assistant.WAKE.match(heard)):
        return {"ignored": True, "heard": heard}
    return _respond(heard, language)


@router.post("/command-text")
def command_text(body: TextIn):
    return _respond(body.text, body.language)


@router.get("/phrase")
def phrase():
    """The short answer to the wake word, in the shop's language."""
    language = language_code(shop.get()["language"])
    language = language if language in GREETINGS else "en-IN"
    return {"text": GREETINGS[language], "language": language, "audio": _audio(GREETINGS[language], language, True)}


@router.get("/events")
def box_events(after: int = -1):
    """Announcements in the shop's language. after=-1 only returns the current position."""
    if after < 0:
        return {"last": events.latest_id(), "events": []}
    found = events.after(after, limit=10)
    language = language_code(shop.get()["language"])
    result = []
    for event in found:
        item = {"id": event["id"], "type": event["type"], "title": event["title"], "speak": None, "audio": None}
        if event["speak"]:
            text = messaging.translate(event["speak"], language)
            spoken_language = language if text != event["speak"] else "en-IN"
            item.update(speak=text, language=spoken_language, audio=_audio(text, spoken_language))
        result.append(item)
    return {"last": found[-1]["id"] if found else after, "events": result}


def _cached_stats() -> dict:
    """The box polls often; the totals only need to be a few seconds fresh."""
    if _stats["data"] is None or time.monotonic() - _stats["at"] > STATS_SECONDS:
        _stats.update(at=time.monotonic(), data=insights.dashboard())
    return _stats["data"]


@router.get("/screen")
def box_screen():
    data = _cached_stats()
    active = db.one(
        'SELECT "customerName" FROM munim_calls WHERE "merchantId" = %s AND status IN '
        "('placing', 'initiated', 'ringing', 'in-progress') LIMIT 1", (settings.merchant_id,))
    return {
        "screen": screen.current(), "shop": shop.get()["name"], "shopType": shop.get()["type"],
        "stats": {k: data[k] for k in ("todayCollected", "todayCount", "pendingApprovals", "pendingRequests",
                                        "overdueCount")},
        "calling": active["customerName"] if active else None,
    }


@router.post("/screen/clear")
def clear_screen():
    screen.clear()
    return {"ok": True}
