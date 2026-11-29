"""What to stock next: sales per item, adjusted for season and upcoming festivals.

The season and festival boosts are planning assumptions, not learned from data.
"""
import math
from datetime import date, timedelta

from .. import db
from ..config import settings
from ..util import DAY_MS, new_id, now_ist, now_ms
from . import events, inventory

HISTORY_DAYS = 90

CATEGORIES = {
    "fever and pain": {"paracetamol", "ibuprofen", "diclofenac", "nimesulide", "naproxen", "etoricoxib"},
    "cold and allergy": {"cetirizine", "levocetirizine", "fexofenadine", "chlorpheniramine", "loratadine",
                         "montelukast", "cough", "ambroxol", "guaifenesin", "salbutamol", "budesonide",
                         "fluticasone", "saline"},
    "stomach": {"pantoprazole", "omeprazole", "rabeprazole", "ranitidine", "antacid", "domperidone", "ondansetron",
                "loperamide", "sucralfate", "simethicone", "aluminium", "dicyclomine", "hyoscine", "psyllium",
                "lactulose", "bisacodyl", "senna", "probiotic", "bicarbonate"},
    "hydration": {"ors", "electrolyte", "glucose", "zinc"},
    "long term": {"metformin", "gliclazide", "glimepiride", "sitagliptin", "insulin", "amlodipine", "losartan",
                  "telmisartan", "enalapril", "bisoprolol", "carvedilol", "hydrochlorothiazide", "furosemide",
                  "spironolactone", "atorvastatin", "rosuvastatin", "levothyroxine", "aspirin", "clopidogrel"},
    "skin": {"calamine", "clotrimazole", "mupirocin", "ointment", "cream", "lotion", "permethrin"},
    "vitamins": {"vitamin", "calcium", "iron", "multivitamin", "complex", "magnesium", "cholecalciferol"},
}

SEASONS = {
    "winter": ((11, 12, 1, 2), {"cold and allergy": 1.3, "skin": 1.15, "fever and pain": 1.1}),
    "summer": ((3, 4, 5), {"hydration": 1.35, "stomach": 1.1}),
    "monsoon": ((6, 7, 8, 9), {"hydration": 1.2, "stomach": 1.25, "fever and pain": 1.2, "skin": 1.15}),
    "post monsoon": ((10,), {"cold and allergy": 1.15, "fever and pain": 1.1}),
}

# (date, name, medicine category boosts, grocery items). Lunar festival dates can shift by a day or more.
FESTIVALS = (
    (date(2026, 12, 25), "Christmas", {"stomach": 1.15}, ["cake ingredients", "dry fruits", "chocolates"]),
    (date(2027, 1, 1), "New Year", {"stomach": 1.2, "fever and pain": 1.1}, ["soft drinks", "snacks"]),
    (date(2027, 1, 14), "Makar Sankranti", {"cold and allergy": 1.05}, ["sesame (til)", "jaggery", "ghee"]),
    (date(2027, 1, 26), "Republic Day", {}, ["sweets"]),
    (date(2027, 3, 6), "Maha Shivaratri", {"stomach": 1.1}, ["sabudana", "peanuts"]),
    (date(2027, 3, 10), "Eid al-Fitr", {"stomach": 1.1}, ["vermicelli", "dates", "milk"]),
    (date(2027, 3, 22), "Holi", {"skin": 1.3, "cold and allergy": 1.15}, ["colours", "thandai", "gujiya ingredients"]),
    (date(2027, 10, 29), "Diwali", {"stomach": 1.25, "skin": 1.2, "cold and allergy": 1.2},
     ["dry fruits", "ghee", "oil", "diyas"]),
)


def category(name: str) -> str:
    words = set(inventory.normalize(name).split())
    return next((label for label, keys in CATEGORIES.items() if words & keys), "other")


def season(day: date) -> tuple[str, dict]:
    return next(((label, boosts) for label, (months, boosts) in SEASONS.items() if day.month in months),
                ("normal", {}))


def upcoming(days: int = 45, today: date | None = None) -> list[dict]:
    today = today or now_ist().date()
    return [{"name": name, "date": when.isoformat(), "daysAway": (when - today).days, "medicine": boosts,
             "grocery": grocery}
            for when, name, boosts, grocery in FESTIVALS if 0 <= (when - today).days <= days]


def record_sale(items: list[tuple[str, int]], sale_id: str | None = None, conn=None) -> None:
    """Saves what was sold, lowers stock and warns when something runs out."""
    sale_id = sale_id or new_id("S")
    for index, (name, quantity) in enumerate(items):
        if quantity <= 0:
            continue
        matches = inventory.lookup(name)
        item = matches[0] if len(matches) == 1 else None
        label = item["name"] if item else name.strip()[:120]
        added = db.execute(
            'INSERT INTO munim_item_sales (id, "merchantId", item, quantity, at, source) '
            "VALUES (%s, %s, %s, %s, %s, 'sale') ON CONFLICT (id) DO NOTHING",
            (f"{sale_id}-{index}", settings.merchant_id, label, quantity, now_ms()))
        if added and item and item["quantity"] is not None:
            left = max(item["quantity"] - quantity, 0)
            inventory.update(item["id"], {"quantity": left})
            if left == 0 and item["quantity"] > 0:
                events.emit("out_of_stock", f"{label} is out of stock", "Please reorder", item["id"],
                            f"{label} is now out of stock. Please order it.")


def plan(days: int = 30) -> dict:
    """Expected demand per item for the next `days`, and how much to order."""
    today = now_ist().date()
    rows = db.query(
        'SELECT item, SUM(quantity) AS total, SUM(CASE WHEN at >= %s THEN quantity ELSE 0 END) AS recent, '
        "MIN(at) AS first, BOOL_OR(source = 'demo') AS demo FROM munim_item_sales "
        'WHERE "merchantId" = %s AND at >= %s GROUP BY item',
        (now_ms() - 30 * DAY_MS, settings.merchant_id, now_ms() - HISTORY_DAYS * DAY_MS))
    sold = {r["item"]: r for r in rows}
    span = max(7, min(HISTORY_DAYS, round((now_ms() - min((r["first"] for r in rows), default=now_ms())) / DAY_MS)))
    middle = today + timedelta(days=days // 2)
    season_name, season_boosts = season(middle)
    festivals = upcoming(days + 7, today)
    result = []
    for item in inventory.items():
        history = sold.get(item["name"])
        if not history:
            continue
        rate = float(history["total"]) / span
        recent = float(history["recent"]) / min(30, span)
        trend = min(1.4, max(0.7, recent / rate)) if rate else 1.0
        group = category(item["name"])
        reasons = []
        boost = season_boosts.get(group, 1.0)
        if boost > 1:
            reasons.append(f"{season_name} season")
        festival = max((f["medicine"].get(group, 1.0) for f in festivals), default=1.0)
        if festival > 1:
            reasons.append(next(f["name"] for f in festivals if f["medicine"].get(group, 1.0) == festival))
        if trend > 1.1:
            reasons.append("sales rising")
        expected = math.ceil(rate * days * trend * boost * festival)
        stock = 0 if not item["available"] else item["quantity"]
        result.append({
            "name": item["name"], "category": group, "soldLast90Days": int(history["total"]),
            "expected": expected, "inStock": stock,
            "order": None if stock is None else max(expected - stock, 0),
            "reason": ", ".join(reasons) or "regular demand",
        })
    result.sort(key=lambda r: (r["order"] or 0, r["expected"]), reverse=True)
    return {
        "days": days, "hasSalesData": bool(result), "usesDemoData": any(r["demo"] for r in rows),
        "season": season_name, "festivals": [{k: f[k] for k in ("name", "date", "daysAway", "grocery")}
                                             for f in festivals],
        "items": result[:30],
        "note": "Season and festival boosts are planning assumptions.",
    }
