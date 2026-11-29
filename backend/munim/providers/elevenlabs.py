"""ElevenLabs text-to-speech."""
import io
import wave

from ..config import settings
from . import ProviderError, request

SAMPLE_RATE = 22050


def configured() -> bool:
    return bool(settings.elevenlabs_api_key and settings.elevenlabs_voice_id)


def text_to_speech(text: str) -> bytes:
    """WAV bytes, so the soundbox can analyse the audio for mouth movement."""
    if not configured():
        raise ProviderError("ElevenLabs is not configured")
    pcm = request(
        "ElevenLabs", "POST",
        f"https://api.elevenlabs.io/v1/text-to-speech/{settings.elevenlabs_voice_id}",
        params={"output_format": f"pcm_{SAMPLE_RATE}"},
        headers={"xi-api-key": settings.elevenlabs_api_key},
        json={"text": text[:1500], "model_id": settings.elevenlabs_model},
    ).content
    out = io.BytesIO()
    with wave.open(out, "wb") as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(SAMPLE_RATE)
        wav.writeframes(pcm)
    return out.getvalue()
