"""Shop settings."""
import re

from .. import db
from ..config import settings

_EDITABLE = {"name", "type", "toleranceDays", "autoMode", "autoTime", "openTime", "closeTime", "language", "phone"}
_TIME = re.compile(r"^([01]\d|2[0-3]):[0-5]\d$")


def get() -> dict:
    row = db.one('SELECT * FROM munim_shop WHERE "merchantId" = %s', (settings.merchant_id,))
    if row is None:
        db.execute('INSERT INTO munim_shop ("merchantId", name) VALUES (%s, %s) ON CONFLICT DO NOTHING',
                   (settings.merchant_id, "Sharma General Store"))
        row = db.one('SELECT * FROM munim_shop WHERE "merchantId" = %s', (settings.merchant_id,))
    row.pop("merchantId", None)
    row.pop("lastAutoRunDay", None)
    return row


def update(patch: dict) -> dict:
    changes = {k: v for k, v in patch.items() if k in _EDITABLE and v is not None}
    if "type" in changes and changes["type"] not in ("kirana", "medical"):
        raise ValueError("type must be 'kirana' or 'medical'")
    if "toleranceDays" in changes and not 0 <= int(changes["toleranceDays"]) <= 365:
        raise ValueError("toleranceDays must be between 0 and 365")
    for key in ("autoTime", "openTime", "closeTime"):
        if key in changes and not _TIME.match(str(changes[key])):
            raise ValueError(f"{key} must look like 09:30")
    get()
    if changes:
        # Column names come from the fixed set above, never from the caller.
        assignments = ", ".join(f'"{k}" = %s' for k in changes)
        db.execute(f'UPDATE munim_shop SET {assignments} WHERE "merchantId" = %s',
                   (*changes.values(), settings.merchant_id))
    return get()


def hours_text(shop: dict) -> str:
    return f"{shop['openTime']} to {shop['closeTime']}"
