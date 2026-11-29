"""Small shared helpers: ids, time in India, phone numbers, languages."""
import re
import secrets
import time
from datetime import datetime, timedelta
from zoneinfo import ZoneInfo

from .config import settings

IST = ZoneInfo("Asia/Kolkata")
DAY_MS = 86_400_000
_REF_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

# Language names as the app stores them -> BCP-47 codes used by Sarvam.
LANGUAGES = {
    "English": "en-IN", "Hinglish": "en-IN", "Hindi": "hi-IN", "Marathi": "mr-IN",
    "Bengali": "bn-IN", "Tamil": "ta-IN", "Telugu": "te-IN", "Gujarati": "gu-IN",
    "Kannada": "kn-IN", "Malayalam": "ml-IN", "Punjabi": "pa-IN", "Odia": "od-IN",
    "Assamese": "as-IN", "Urdu": "ur-IN", "Nepali": "ne-IN", "Konkani": "kok-IN",
    "Kashmiri": "ks-IN", "Sindhi": "sd-IN", "Sanskrit": "sa-IN", "Santali": "sat-IN",
    "Manipuri": "mni-IN", "Bodo": "brx-IN", "Maithili": "mai-IN", "Dogri": "doi-IN",
}
VOICE_LANGUAGES = {
    "en-IN", "hi-IN", "mr-IN", "bn-IN", "ta-IN", "te-IN", "gu-IN", "kn-IN", "ml-IN", "pa-IN", "od-IN",
}


def language_code(name_or_code: str | None) -> str:
    """Accepts a name ('Marathi'), a short code ('mr') as the app sends it, or 'mr-IN'."""
    wanted = str(name_or_code or "").strip().lower()
    for name, code in LANGUAGES.items():
        if wanted in (name.lower(), code.lower(), code.split("-")[0]):
            return code
    return "en-IN"


def language_name(code: str | None) -> str:
    for name, value in LANGUAGES.items():
        if value == code and name != "Hinglish":
            return name
    return "English"


def now_ms() -> int:
    return int(time.time() * 1000)


def now_ist() -> datetime:
    return datetime.now(IST)


def from_ms(ms: int) -> datetime:
    return datetime.fromtimestamp(ms / 1000, IST)


def to_ms(value: datetime) -> int:
    return int(value.timestamp() * 1000)


def start_of_day_ms(days_ago: int = 0) -> int:
    day = now_ist().replace(hour=0, minute=0, second=0, microsecond=0) - timedelta(days=days_ago)
    return to_ms(day)


def pretty_date(ms: int) -> str:
    value = from_ms(ms)
    return f"{value.day} {value.strftime('%B')}"


def new_id(prefix: str) -> str:
    return f"{prefix}-{secrets.token_hex(8)}"


def new_ref(prefix: str) -> str:
    return prefix + "".join(secrets.choice(_REF_ALPHABET) for _ in range(5))


def rupees(amount: float) -> str:
    return f"₹{amount:,.0f}" if float(amount).is_integer() else f"₹{amount:,.2f}"


def normalize_phone(raw: str | None) -> str:
    """Digits with country code, e.g. 919876543210. Empty string when unusable."""
    digits = re.sub(r"\D", "", str(raw or "").split("@")[0])
    if digits.startswith("00"):
        digits = digits[2:]
    if len(digits) == 11 and digits.startswith("0"):
        digits = digits[1:]
    if len(digits) == 10:
        digits = "91" + digits
    return digits if 11 <= len(digits) <= 15 else ""


def is_allowed(phone: str) -> bool:
    """Outbound safety gate: nobody outside the allow list is messaged or called."""
    number = normalize_phone(phone)
    if not number:
        return False
    if settings.allow_all_numbers:
        return True
    allowed = {normalize_phone(p) for p in settings.allowed_numbers.split(",")}
    allowed.add(normalize_phone(settings.owner_phone))
    return number in allowed
