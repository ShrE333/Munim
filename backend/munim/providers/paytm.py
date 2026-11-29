"""Paytm Payment Gateway (staging) with Paytm's checksum scheme.

The checksum is AES-128-CBC( sha256(payload|salt) + salt ), base64 encoded.
"""
import base64
import hashlib
import hmac
import json
import secrets
import string

from Crypto.Cipher import AES
from Crypto.Util.Padding import pad, unpad

from ..config import settings
from . import ProviderError, request

_IV = b"@@@@&&&&####$$$$"


def configured() -> bool:
    return bool(settings.paytm_mid and settings.paytm_key)


def _cipher(key: str):
    raw = key.encode()
    if len(raw) not in (16, 24, 32):
        raise ProviderError("PAYTM_KEY has an unexpected length")
    return AES.new(raw, AES.MODE_CBC, _IV)


def _digest(payload: str, salt: str) -> str:
    return hashlib.sha256(f"{payload}|{salt}".encode()).hexdigest() + salt


def sign(payload: str, key: str) -> str:
    salt = "".join(secrets.choice(string.ascii_letters + string.digits) for _ in range(4))
    return base64.b64encode(_cipher(key).encrypt(pad(_digest(payload, salt).encode(), 16))).decode()


def verify(payload: str, key: str, signature: str) -> bool:
    try:
        plain = unpad(_cipher(key).decrypt(base64.b64decode(signature)), 16).decode()
    except (ValueError, UnicodeDecodeError, ProviderError):
        return False
    return len(plain) > 4 and hmac.compare_digest(plain, _digest(payload, plain[-4:]))


def _post(url: str, body: dict, extra_head: dict | None = None) -> dict:
    # The signature covers the exact body bytes, so serialise once and reuse.
    body_json = json.dumps(body, separators=(",", ":"))
    head = {**(extra_head or {}), "signature": sign(body_json, settings.paytm_key)}
    payload = f'{{"head":{json.dumps(head)},"body":{body_json}}}'
    return request("Paytm", "POST", url, content=payload.encode(),
                   headers={"Content-Type": "application/json"}).json()


def create_order(order_id: str, amount: float, customer_id: str, callback_url: str) -> str:
    """Returns a txnToken for the hosted payment page."""
    data = _post(
        f"https://{settings.paytm_host}/theia/api/v1/initiateTransaction"
        f"?mid={settings.paytm_mid}&orderId={order_id}",
        {
            "requestType": "Payment", "mid": settings.paytm_mid, "websiteName": settings.paytm_website,
            "orderId": order_id, "callbackUrl": callback_url,
            "txnAmount": {"value": f"{amount:.2f}", "currency": "INR"},
            "userInfo": {"custId": customer_id},
        },
    )
    body = data.get("body") or {}
    token = body.get("txnToken")
    if not token:
        reason = (body.get("resultInfo") or {}).get("resultMsg", "no token returned")
        raise ProviderError(f"Paytm rejected the order: {reason}")
    return token


def checkout_url(order_id: str) -> str:
    return (f"https://{settings.paytm_host}/theia/api/v1/showPaymentPage"
            f"?mid={settings.paytm_mid}&orderId={order_id}")


def order_status(order_id: str) -> dict:
    """The only trusted proof of payment. Returns Paytm's response body."""
    data = _post(f"https://{settings.paytm_status_host}/v3/order/status",
                 {"mid": settings.paytm_mid, "orderId": order_id})
    return data.get("body") or {}
