"""Bolna voice calls."""
from ..config import settings
from . import ProviderError, request

BASE = "https://api.bolna.ai"


def configured() -> bool:
    return bool(settings.bolna_api_key and settings.bolna_agent_id)


def _call(method: str, path: str, **kwargs):
    if not settings.bolna_api_key:
        raise ProviderError("Bolna is not configured")
    headers = {"Authorization": f"Bearer {settings.bolna_api_key}"}
    return request("Bolna", method, BASE + path, headers=headers, **kwargs)


def place_call(phone: str, agent_id: str, user_data: dict) -> str:
    if not agent_id:
        raise ProviderError("BOLNA_AGENT_ID is not set")
    body = {"agent_id": agent_id, "recipient_phone_number": "+" + phone, "user_data": user_data}
    if settings.bolna_from_number:
        body["from_phone_number"] = settings.bolna_from_number
    data = _call("POST", "/call", json=body).json()
    execution_id = data.get("execution_id") or data.get("run_id")
    if not execution_id:
        raise ProviderError(f"Bolna did not return an execution id: {str(data)[:200]}")
    return str(execution_id)


def get_execution(execution_id: str) -> dict:
    return _call("GET", f"/executions/{execution_id}").json()


def get_agent(agent_id: str) -> dict:
    return _call("GET", f"/v2/agent/{agent_id}").json()
