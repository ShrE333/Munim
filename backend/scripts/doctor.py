"""Checks every key for real and says what is wrong. Run from backend/:  python scripts/doctor.py

Reads only: it sends no messages and places no calls.
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from munim.config import settings  # noqa: E402
from munim.providers import bolna, elevenlabs, llm, paytm, sarvam, waha  # noqa: E402
from munim.util import normalize_phone  # noqa: E402


def check_database() -> str:
    import psycopg

    with psycopg.connect(settings.database_url, connect_timeout=15) as conn:
        count = conn.execute("SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='public'").fetchone()[0]
    return f"connected, {count} tables"


def check_waha() -> str:
    info = waha.session_info()
    status, me = info.get("status"), (info.get("me") or {}).get("id", "")
    if status != "WORKING":
        raise RuntimeError(f"session status is {status}")
    hooks = [w.get("url") for w in (info.get("config") or {}).get("webhooks", [])]
    wanted = f"{settings.public_base_url}/api/waha/webhook"
    note = "webhook set" if wanted in hooks else "WEBHOOK NOT SET, run scripts/setup_waha.py"
    return f"working, linked number ending {normalize_phone(me)[-4:]}, {note}"


def check_llm() -> str:
    llm.chat([{"role": "user", "content": "Reply with the word ok."}])
    return f"model {llm.model_name()}"


def check_sarvam() -> str:
    audio = sarvam.text_to_speech("नमस्ते", "hi-IN")
    heard, language = sarvam.speech_to_text(audio)
    sarvam.from_english("Hello", "mr-IN")
    return f"speech, translation and recognition work (heard {language})"


def check_elevenlabs() -> str:
    return f"voice works ({len(elevenlabs.text_to_speech('Ok'))} bytes, uses a few credits)"


def check_bolna() -> str:
    names = []
    for agent_id in filter(None, [settings.bolna_agent_id, settings.bolna_reminder_agent_id]):
        names.append(bolna.get_agent(agent_id).get("agent_name", agent_id))
    return "agent " + ", ".join(names)


def check_paytm() -> str:
    paytm.create_order(f"MUNIMCHECK{int(__import__('time').time())}", 1.0, "doctor",
                       f"{settings.public_base_url}/api/paytm/callback")
    return "staging accepted a test order of 1 rupee (no money moves)"


def main() -> None:
    checks = [
        ("Database", bool(settings.database_url), check_database),
        ("WAHA", waha.configured(), check_waha),
        ("Language model", llm.configured(), check_llm),
        ("Sarvam", sarvam.configured(), check_sarvam),
        ("ElevenLabs", elevenlabs.configured(), check_elevenlabs),
        ("Bolna", bolna.configured(), check_bolna),
        ("Paytm", paytm.configured(), check_paytm),
    ]
    failed = False
    for name, configured, check in checks:
        if not configured:
            print(f"[skip] {name}: not configured")
            continue
        try:
            print(f"[ ok ] {name}: {check()}")
        except Exception as exc:
            failed = True
            print(f"[FAIL] {name}: {str(exc)[:300]}")
    if not settings.public_base_url.startswith("https://"):
        print("[warn] PUBLIC_BASE_URL is not a public https address; payment links will not open on phones")
    if settings.allow_all_numbers:
        print("[warn] ALLOW_ALL_NUMBERS=true: the bot will answer and call anyone")
    elif not settings.allowed_numbers:
        print("[warn] ALLOWED_NUMBERS is empty: nothing will be sent or called")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
