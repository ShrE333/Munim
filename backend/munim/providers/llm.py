"""Chat model over the OpenAI-compatible API used by both Groq and xAI Grok."""
import json
import re

from ..config import settings
from . import ProviderError, request

_model_cache: dict[str, str] = {}


def configured() -> bool:
    return bool(settings.llm_api_key)


def _base_url() -> str:
    if settings.llm_base_url:
        return settings.llm_base_url
    return "https://api.x.ai/v1" if settings.llm_api_key.startswith("xai-") else "https://api.groq.com/openai/v1"


def _headers() -> dict:
    return {"Authorization": f"Bearer {settings.llm_api_key}"}


def model_name() -> str:
    if settings.llm_model:
        return settings.llm_model
    base = _base_url()
    if "x.ai" not in base:
        return "openai/gpt-oss-20b"
    if base not in _model_cache:
        # xAI renames models often, so ask which exist and take the newest Grok.
        data = request("LLM", "GET", f"{base}/models", headers=_headers()).json()
        ids = [m["id"] for m in data.get("data", [])
               if m.get("id", "").startswith("grok-") and not re.search(r"image|video|vision|code", m["id"])]
        if not ids:
            raise ProviderError("No Grok chat model available. Set LLM_MODEL.")
        _model_cache[base] = max(ids, key=lambda i: [int(n) for n in re.findall(r"\d+", i)[:2]])
    return _model_cache[base]


def chat(messages: list[dict], json_mode: bool = False, temperature: float = 0.2) -> str:
    if not configured():
        raise ProviderError("LLM is not configured")
    body = {"model": model_name(), "messages": messages, "temperature": temperature}
    if json_mode:
        body["response_format"] = {"type": "json_object"}
    data = request("LLM", "POST", f"{_base_url()}/chat/completions", headers=_headers(), json=body).json()
    try:
        return (data["choices"][0]["message"]["content"] or "").strip()
    except (KeyError, IndexError, TypeError) as exc:
        raise ProviderError("LLM returned an unexpected response") from exc


def chat_json(system: str, user: str) -> dict:
    text = chat([{"role": "system", "content": system}, {"role": "user", "content": user}],
                json_mode=True, temperature=0)
    match = re.search(r"\{.*\}", text, re.DOTALL)
    try:
        result = json.loads(match.group(0) if match else text)
    except json.JSONDecodeError as exc:
        raise ProviderError("LLM did not return JSON") from exc
    if not isinstance(result, dict):
        raise ProviderError("LLM did not return a JSON object")
    return result
