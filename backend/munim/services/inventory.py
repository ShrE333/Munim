"""Medical shop stock and medicine name matching."""
import logging
import re
from datetime import date, datetime, timedelta

import pandas as pd

from .. import db
from ..config import BASE_DIR, settings
from ..util import IST, new_id, now_ms, to_ms

log = logging.getLogger("munim.inventory")
EXCEL_FILE = BASE_DIR / "data" / "medicine_inventory.xlsx"
LOW_STOCK = 5

STOP_WORDS = {
    "is", "are", "the", "a", "an", "available", "availability", "do", "you", "have", "has", "can", "i", "get",
    "need", "want", "please", "tell", "me", "whether", "in", "stock", "what", "any", "of", "for", "it", "there",
    "this", "hai", "kya", "chahiye", "milega", "your", "shop", "some",
}
DOSAGE_FORMS = {
    "tablet", "tablets", "capsule", "capsules", "syrup", "injection", "injections", "cream", "ointment", "drops",
    "spray", "inhaler", "sachet", "powder", "tab", "tabs", "cap", "caps",
}


def normalize(text: str) -> str:
    text = str(text).lower()
    text = re.sub(r"(\d)([a-z])", r"\1 \2", text)  # "500mg" -> "500 mg"
    text = re.sub(r"([a-z])(\d)", r"\1 \2", text)
    return re.sub(r"[^\w]+", " ", text).strip()


def words(text: str) -> set[str]:
    return set(normalize(text).split()) - STOP_WORDS - DOSAGE_FORMS


def item_key(text: str) -> str:
    return " ".join(sorted(words(text))) or normalize(text)


def _with_expiry(item: dict) -> dict:
    """Adds `expiry` as epoch milliseconds, which is what the app reads."""
    try:
        day = datetime.strptime(item["expiryDate"] or "", "%Y-%m-%d").replace(tzinfo=IST)
        item["expiry"] = to_ms(day)
    except ValueError:
        item["expiry"] = None
    return item


def items() -> list[dict]:
    return [_with_expiry(row) for row in db.query(
        'SELECT i.id, i.name, i.available, i.quantity, i.price, i."expiryDate", i."updatedAt", m.category, m.rack, '
        'm."reorderLevel" FROM munim_inventory i LEFT JOIN munim_medicine_info m '
        'ON m."merchantId" = i."merchantId" AND m.name = i.name WHERE i."merchantId" = %s ORDER BY i.name',
        (settings.merchant_id,))]


def in_stock(item: dict) -> bool:
    expired = bool(item["expiryDate"]) and item["expiryDate"] < date.today().isoformat()
    return item["available"] and (item["quantity"] is None or item["quantity"] > 0) and not expired


def lookup(query: str) -> list[dict]:
    """Matching items. One result is a match; several mean the strength is unclear."""
    wanted = words(query)
    if not wanted:
        return []
    matches = []
    for item in items():
        core = set(normalize(item["name"]).split()) - DOSAGE_FORMS
        if wanted <= core:
            matches.append((item, core))
    exact = [item for item, core in matches if core == wanted]
    return exact if len(exact) == 1 else [item for item, _ in matches]


def save(name: str, available: bool = True, quantity: int | None = None, price: float | None = None,
         expiry: str | None = None) -> dict:
    return db.one(
        'INSERT INTO munim_inventory (id, "merchantId", name, available, quantity, price, "expiryDate", "updatedAt") '
        'VALUES (%s, %s, %s, %s, %s, %s, %s, %s) ON CONFLICT ("merchantId", name) DO UPDATE SET '
        'available = excluded.available, quantity = excluded.quantity, price = excluded.price, '
        '"expiryDate" = excluded."expiryDate", "updatedAt" = excluded."updatedAt" '
        'RETURNING id, name, available, quantity, price, "expiryDate", "updatedAt"',
        (new_id("I"), settings.merchant_id, name.strip()[:120], available, quantity, price, expiry, now_ms()))


def update(item_id: str, patch: dict) -> dict | None:
    changes = {k: v for k, v in patch.items()
               if k in {"name", "available", "quantity", "price", "expiryDate"} and v is not None}
    changes["updatedAt"] = now_ms()
    assignments = ", ".join(f'"{k}" = %s' for k in changes)
    return db.one(
        f'UPDATE munim_inventory SET {assignments} WHERE id = %s AND "merchantId" = %s '
        'RETURNING id, name, available, quantity, price, "expiryDate", "updatedAt"',
        (*changes.values(), item_id, settings.merchant_id))


def attention(everything: list[dict] | None = None) -> dict:
    """What needs restocking or checking."""
    soon = (date.today() + timedelta(days=90)).isoformat()
    everything = items() if everything is None else everything
    return {
        "outOfStock": [i["name"] for i in everything if not in_stock(i)],
        "lowStock": [{"name": i["name"], "quantity": i["quantity"]} for i in everything
                     if in_stock(i) and i["quantity"] is not None
                     and i["quantity"] <= (i.get("reorderLevel") or LOW_STOCK)],
        "expiringWithin90Days": [{"name": i["name"], "expiryDate": i["expiryDate"]} for i in everything
                                 if i["expiryDate"] and date.today().isoformat() <= i["expiryDate"] <= soon],
    }


def import_excel_if_empty() -> int:
    """Loads the sample medicine sheet the first time only."""
    if items() or not EXCEL_FILE.exists():
        return 0
    frame = pd.read_excel(EXCEL_FILE)
    frame.columns = frame.columns.str.strip()
    count = 0
    for _, row in frame.iterrows():
        try:
            expiry = pd.to_datetime(row["Exp. Date"]).date().isoformat()
        except (ValueError, TypeError):
            expiry = None
        available = str(row["Available"]).strip().lower() == "yes"
        save(str(row["Medicine Name"]), available, None if available else 0, None, expiry)
        count += 1
    log.info("imported %s medicines from the sample sheet", count)
    return count
