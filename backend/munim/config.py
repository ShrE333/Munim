"""All settings come from environment variables (backend/.env locally, Easy Panel in the cloud)."""
import os
from pathlib import Path

from dotenv import load_dotenv

BASE_DIR = Path(__file__).resolve().parent.parent
load_dotenv(BASE_DIR / ".env")


def _str(name: str, default: str = "") -> str:
    value = os.getenv(name, "").strip()
    return value or default


def _int(name: str, default: int) -> int:
    try:
        return int(_str(name, str(default)))
    except ValueError:
        return default


def _bool(name: str, default: bool = False) -> bool:
    value = _str(name)
    return default if not value else value.lower() in {"1", "true", "yes", "on"}


class Settings:
    def __init__(self) -> None:
        self.reload()

    def reload(self) -> None:
        self.public_base_url = _str("PUBLIC_BASE_URL", "http://localhost:8000").rstrip("/")
        self.admin_api_key = _str("ADMIN_API_KEY")
        self.box_api_key = _str("BOX_API_KEY")
        self.webhook_secret = _str("WEBHOOK_SECRET")
        self.merchant_id = _str("MERCHANT_ID", "demo-merchant")
        self.database_url = _str("DATABASE_URL")

        self.allowed_numbers = _str("ALLOWED_NUMBERS")
        self.allow_all_numbers = _bool("ALLOW_ALL_NUMBERS")

        self.llm_api_key = _str("LLM_API_KEY") or _str("GROQ_API_KEY")
        self.llm_model = _str("LLM_MODEL")
        self.llm_base_url = _str("LLM_BASE_URL").rstrip("/")

        self.waha_url = _str("WAHA_URL").rstrip("/")
        self.waha_api_key = _str("WAHA_API_KEY")
        self.waha_session = _str("WAHA_SESSION", "default")
        self.shop_whatsapp_number = _str("SHOP_WHATSAPP_NUMBER")
        self.owner_phone = _str("OWNER_PHONE")

        self.bolna_api_key = _str("BOLNA_API_KEY")
        self.bolna_agent_id = _str("BOLNA_AGENT_ID")
        self.bolna_reminder_agent_id = _str("BOLNA_REMINDER_AGENT_ID")
        self.bolna_from_number = _str("BOLNA_FROM_NUMBER")
        self.call_window_start = _int("CALL_WINDOW_START", 8)
        self.call_window_end = _int("CALL_WINDOW_END", 19)
        self.call_cooldown_hours = _int("CALL_COOLDOWN_HOURS", 20)
        self.weekly_call_cap = _int("WEEKLY_CALL_CAP", 3)

        self.sarvam_api_key = _str("SARVAM_API_KEY")
        self.sarvam_stt_model = _str("SARVAM_STT_MODEL", "saaras:v4")
        self.sarvam_tts_model = _str("SARVAM_TTS_MODEL", "bulbul:v3")
        self.sarvam_tts_speaker = _str("SARVAM_TTS_SPEAKER", "priya")

        self.elevenlabs_api_key = _str("ELEVENLABS_API_KEY")
        self.elevenlabs_voice_id = _str("ELEVENLABS_VOICE_ID")
        self.elevenlabs_model = _str("ELEVENLABS_MODEL", "eleven_flash_v2_5")

        self.paytm_mid = _str("PAYTM_MID")
        self.paytm_key = _str("PAYTM_KEY")
        self.paytm_host = _str("PAYTM_HOST", "securestage.paytmpayments.com")
        self.paytm_status_host = _str("PAYTM_STATUS_HOST", "securegw-stage.paytmpayments.in")
        self.paytm_website = _str("PAYTM_WEBSITE", "WEBSTAGING")
        self.upi_vpa = _str("UPI_VPA")
        self.payment_demo_confirm = _bool("PAYMENT_DEMO_CONFIRM")

        self.cache_dir = Path(_str("CACHE_DIR", str(BASE_DIR / ".cache")))
        self.scheduler_enabled = _bool("SCHEDULER_ENABLED", True)


settings = Settings()
