"""Sarvam: Indian language speech-to-text, translation and text-to-speech."""
import base64
import re

from ..config import settings
from . import ProviderError, request

BASE = "https://api.sarvam.ai"
_TRANSLATE_LIMIT = 900


def spell_rupees(text: str) -> str:
    """'₹1,000' becomes '1,000 rupees', which translates and reads aloud correctly."""
    return re.sub(r"₹\s?(\d[\d,]*(?:\.\d+)?)", r"\1 rupees", text)


def configured() -> bool:
    return bool(settings.sarvam_api_key)


def _post(path: str, **kwargs) -> dict:
    if not configured():
        raise ProviderError("Sarvam is not configured")
    headers = {"api-subscription-key": settings.sarvam_api_key}
    return request("Sarvam", "POST", BASE + path, headers=headers, **kwargs).json()


def speech_to_text(audio: bytes, filename: str = "audio.wav", mime: str = "audio/wav") -> tuple[str, str]:
    """Returns (transcript, language code). The REST API is meant for clips under 30 seconds."""
    data = _post(
        "/speech-to-text",
        data={"model": settings.sarvam_stt_model, "language_code": "unknown"},
        files={"file": (filename, audio, mime)},
    )
    return (data.get("transcript") or "").strip(), data.get("language_code") or "en-IN"


def to_english(text: str) -> tuple[str, str]:
    """Returns (English text, detected source language code)."""
    data = _post("/translate", json={
        "input": text[:_TRANSLATE_LIMIT], "source_language_code": "auto",
        "target_language_code": "en-IN", "model": "mayura:v1",
    })
    return data.get("translated_text") or text, data.get("source_language_code") or "en-IN"


def _chunks(text: str, size: int) -> list[str]:
    parts, current = [], ""
    for line in text.split("\n"):
        while len(line) > size:
            parts.append(line[:size])
            line = line[size:]
        if current and len(current) + len(line) + 1 > size:
            parts.append(current)
            current = line
        else:
            current = f"{current}\n{line}" if current else line
    return parts + ([current] if current else [])


def from_english(text: str, target: str) -> str:
    translated = []
    for chunk in _chunks(spell_rupees(text), _TRANSLATE_LIMIT):
        data = _post("/translate", json={
            "input": chunk, "source_language_code": "en-IN",
            "target_language_code": target, "model": "sarvam-translate:v1",
        })
        translated.append(data.get("translated_text") or chunk)
    return "\n".join(translated)


def text_to_speech(text: str, language: str) -> bytes:
    """WAV bytes."""
    body = {"text": spell_rupees(text)[:2400], "model": settings.sarvam_tts_model, "speaker": settings.sarvam_tts_speaker,
            "output_audio_codec": "wav"}
    try:
        data = _post("/text-to-speech", json={**body, "target_language_code": language})
    except ProviderError as exc:
        if "HTTP 400" not in str(exc) and "HTTP 422" not in str(exc):
            raise
        # Newer API versions name this field differently.
        data = _post("/text-to-speech", json={**body, "language_code": language})
    audios = data.get("audios") or []
    if not audios:
        raise ProviderError("Sarvam returned no audio")
    return base64.b64decode(audios[0])
