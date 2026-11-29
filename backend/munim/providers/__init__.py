"""Clients for outside services. Each one raises ProviderError with a readable message."""
import httpx

TIMEOUT = httpx.Timeout(25.0, connect=10.0)


class ProviderError(Exception):
    pass


def request(service: str, method: str, url: str, **kwargs) -> httpx.Response:
    if not url.startswith(("http://", "https://")):
        raise ProviderError(f"{service} is not configured")
    try:
        response = httpx.request(method, url, timeout=kwargs.pop("timeout", TIMEOUT), **kwargs)
    except httpx.HTTPError as exc:
        raise ProviderError(f"{service} unreachable: {type(exc).__name__}") from exc
    if response.status_code >= 400:
        raise ProviderError(f"{service} HTTP {response.status_code}: {response.text[:300]}")
    return response
