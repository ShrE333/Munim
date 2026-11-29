"""Tests run against a throwaway local Postgres, never the real database, with fake providers.

    docker run -d --rm --name munim-test-pg -e POSTGRES_PASSWORD=test -e POSTGRES_DB=munim -p 55432:5432 postgres:16-alpine
    python -m pytest
"""
import os
import sys
from pathlib import Path

BACKEND = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(BACKEND))
TEST_DB = os.getenv("TEST_DATABASE_URL", "postgresql://postgres:test@127.0.0.1:55432/munim")
assert "127.0.0.1" in TEST_DB or "localhost" in TEST_DB, "tests wipe the database; use a local one"

CUSTOMER = "919000000001"
CUSTOMER_2 = "919000000002"
STRANGER = "919999999999"

# Set before the app is imported, so values in backend/.env cannot leak into tests.
os.environ.update({
    "DATABASE_URL": TEST_DB, "ADMIN_API_KEY": "admin-key", "BOX_API_KEY": "box-key", "WEBHOOK_SECRET": "hook-secret",
    "MERCHANT_ID": "demo-merchant", "ALLOWED_NUMBERS": f"{CUSTOMER},{CUSTOMER_2}", "ALLOW_ALL_NUMBERS": "false",
    "PUBLIC_BASE_URL": "https://munim.test", "SHOP_WHATSAPP_NUMBER": "919111111111", "OWNER_PHONE": "",
    "SCHEDULER_ENABLED": "false", "CALL_WINDOW_START": "0", "CALL_WINDOW_END": "24", "PAYMENT_DEMO_CONFIRM": "true",
    "UPI_VPA": "shop@upi", "BOLNA_AGENT_ID": "agent-1", "BOLNA_REMINDER_AGENT_ID": "", "BOLNA_FROM_NUMBER": "",
    "BOLNA_API_KEY": "", "WAHA_URL": "", "WAHA_API_KEY": "", "LLM_API_KEY": "", "GROQ_API_KEY": "",
    "SARVAM_API_KEY": "", "ELEVENLABS_API_KEY": "", "PAYTM_MID": "", "PAYTM_KEY": "", "WEEKLY_CALL_CAP": "3",
    "CALL_COOLDOWN_HOURS": "20",
})

import psycopg  # noqa: E402
import pytest  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402


class Fakes:
    def __init__(self):
        self.sent: list[tuple[str, str]] = []
        self.placed: list[tuple[str, dict]] = []
        self.executions: dict[str, dict] = {}


@pytest.fixture
def fakes(monkeypatch):
    from munim.providers import bolna, waha

    state = Fakes()

    def place(phone, agent_id, user_data):
        state.placed.append((phone, user_data))
        execution_id = f"exec-{len(state.placed)}"
        state.executions[execution_id] = {"id": execution_id, "status": "ringing"}
        return execution_id

    monkeypatch.setattr(waha, "configured", lambda: True)
    monkeypatch.setattr(waha, "send_text", lambda chat, text: state.sent.append((chat, text)))
    monkeypatch.setattr(bolna, "place_call", place)
    monkeypatch.setattr(bolna, "get_execution", lambda execution_id: state.executions[execution_id])
    return state


@pytest.fixture
def client(fakes):
    # A clean database shaped like the one the Flutter app already created.
    with psycopg.connect(TEST_DB, autocommit=True) as conn:
        conn.execute("DROP SCHEMA public CASCADE; CREATE SCHEMA public")
        conn.execute((BACKEND / "tests" / "app_tables.sql").read_text(encoding="utf-8"))
    from main import app

    with TestClient(app) as test_client:
        yield test_client


@pytest.fixture
def admin():
    return {"X-API-Key": "admin-key"}


@pytest.fixture
def box():
    return {"X-API-Key": "box-key"}
