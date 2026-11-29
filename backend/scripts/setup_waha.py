"""Points the WAHA session's webhook at this backend. Run from backend/:  python scripts/setup_waha.py

WAHA restarts the session to apply it. This replaces any other webhook on the session.
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from munim.config import settings  # noqa: E402
from munim.providers import waha  # noqa: E402


def main() -> None:
    if not (waha.configured() and settings.webhook_secret):
        sys.exit("Set WAHA_URL, WAHA_API_KEY and WEBHOOK_SECRET first")
    if not settings.public_base_url.startswith("http") or "localhost" in settings.public_base_url:
        sys.exit("Set PUBLIC_BASE_URL to an address that WAHA can reach")
    current = (waha.session_info().get("config") or {}).get("webhooks") or []
    if current:
        print("Replacing existing webhook(s):", ", ".join(str(w.get("url")) for w in current))
    url = f"{settings.public_base_url}/api/waha/webhook"
    waha.set_webhook(url, settings.webhook_secret)
    print(f"Webhook set to {url}")


if __name__ == "__main__":
    main()
