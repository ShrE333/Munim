"""What the soundbox screen should be showing."""
import json

import segno

from .. import db
from ..config import settings
from ..util import now_ms

DEFAULT_SECONDS = 120


def qr_image(text: str) -> str:
    return segno.make(text, error="m").png_data_uri(scale=10, border=2)


def show(data: dict, seconds: int = DEFAULT_SECONDS) -> dict:
    if data.get("qrText"):
        data = {**data, "qrImage": qr_image(data["qrText"])}
    db.execute(
        'INSERT INTO munim_screen ("merchantId", data, "expiresAt") VALUES (%s, %s, %s) '
        'ON CONFLICT ("merchantId") DO UPDATE SET data = excluded.data, "expiresAt" = excluded."expiresAt"',
        (settings.merchant_id, json.dumps(data), now_ms() + seconds * 1000))
    return data


def current() -> dict | None:
    row = db.one('SELECT data FROM munim_screen WHERE "merchantId" = %s AND "expiresAt" > %s',
                 (settings.merchant_id, now_ms()))
    return json.loads(row["data"]) if row else None


def clear() -> None:
    db.execute('DELETE FROM munim_screen WHERE "merchantId" = %s', (settings.merchant_id,))
