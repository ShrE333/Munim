"""Calls to the Munim backend. The Pi holds only its own box key."""
import requests


class Backend:
    def __init__(self, url: str, key: str):
        self.url = url.rstrip("/")
        self.headers = {"X-API-Key": key}

    def _call(self, method: str, path: str, timeout: float = 15, **kwargs) -> dict:
        # One request per call keeps this safe to use from several threads.
        response = requests.request(method, self.url + path, headers=self.headers, timeout=timeout, **kwargs)
        if response.status_code >= 400:
            try:
                detail = response.json().get("detail")
            except ValueError:
                detail = response.text[:200]
            raise requests.HTTPError(f"{response.status_code}: {detail}")
        return response.json()

    def command(self, wav: bytes, require_wake: bool = False) -> dict:
        return self._call("POST", "/api/box/command", timeout=60,
                          files={"audio": ("command.wav", wav, "audio/wav")},
                          data={"requireWake": "true" if require_wake else "false"})

    def command_text(self, text: str) -> dict:
        return self._call("POST", "/api/box/command-text", timeout=60, json={"text": text})

    def events(self, after: int) -> dict:
        return self._call("GET", f"/api/box/events?after={after}", timeout=40)

    def screen(self) -> dict:
        return self._call("GET", "/api/box/screen", timeout=10)
