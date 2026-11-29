"""Voice in and out, with a disk cache so repeated lines cost nothing."""
import hashlib
import logging

from ..config import settings
from ..providers import ProviderError, elevenlabs, sarvam
from ..util import VOICE_LANGUAGES

log = logging.getLogger("munim.speech")


def transcribe(audio: bytes, filename: str = "audio.wav", mime: str = "audio/wav") -> tuple[str, str]:
    return sarvam.speech_to_text(audio, filename, mime)


def synthesize(text: str, language: str = "en-IN", premium: bool = False) -> bytes | None:
    """WAV bytes, or None when no voice service works (the soundbox then uses its own voice).

    `premium` uses ElevenLabs for Hindi and English; keep it for short fixed lines.
    """
    text = text.strip()
    if not text:
        return None
    if language not in VOICE_LANGUAGES:
        language = "hi-IN"
    use_eleven = elevenlabs.configured() and language in ("en-IN", "hi-IN")
    use_sarvam = sarvam.configured()
    order = []
    if use_eleven and (premium or not use_sarvam):
        order.append("elevenlabs")
    if use_sarvam:
        order.append("sarvam")
    for provider in order:
        voice = settings.elevenlabs_voice_id if provider == "elevenlabs" else settings.sarvam_tts_speaker
        key = hashlib.sha256(f"{provider}|{voice}|{language}|{text}".encode()).hexdigest()
        cached = settings.cache_dir / f"{key}.wav"
        if cached.exists():
            return cached.read_bytes()
        try:
            audio = (elevenlabs.text_to_speech(text) if provider == "elevenlabs"
                     else sarvam.text_to_speech(text, language))
        except ProviderError as exc:
            log.warning("speech failed: %s", exc)
            continue
        try:
            settings.cache_dir.mkdir(parents=True, exist_ok=True)
            cached.write_bytes(audio)
        except OSError as exc:
            log.warning("could not cache audio: %s", exc)
        return audio
    return None
