"""Adds clearly marked demo data. Run from backend/:

    python scripts/seed_demo.py --phone 98XXXXXXXX --name "Test Customer"

Creates 90 days of sample counter sales (source 'demo') and, with --phone, one customer with an
overdue amount for call testing. Safe to run twice. Remove the sales again with --remove.
"""
import argparse
import random
import sys
from datetime import timedelta
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from munim import db  # noqa: E402
from munim.config import settings  # noqa: E402
from munim.services import inventory, khata, shop, stock  # noqa: E402
from munim.util import DAY_MS, is_allowed, now_ist, now_ms, to_ms  # noqa: E402

DAYS = 90


def seed_sales() -> int:
    rng = random.Random(7)  # same data every time
    added = 0
    with db.tx() as conn:
        for days_ago in range(DAYS, 0, -1):
            day = (now_ist() - timedelta(days=days_ago)).replace(hour=10, minute=0, second=0, microsecond=0)
            weekend = 1.35 if day.weekday() >= 5 else 1.0
            growth = 1 + (DAYS - days_ago) / DAYS * 0.15
            for number in range(rng.randint(8, 14)):
                txn_id = f"DEMO-{settings.merchant_id}-{day.date()}-{number}"
                amount = round(rng.choice([40, 60, 90, 120, 180, 240, 350, 520]) * weekend * growth)
                added += conn.execute(
                    'INSERT INTO txns (id, "merchantId", "payerName", "payerVpa", amount, at, method, status, rrn, '
                    'settled, source) VALUES (%s, %s, \'Demo sale\', \'\', %s, %s, \'upi\', \'success\', %s, 1, '
                    "'demo') ON CONFLICT (id) DO NOTHING",
                    (txn_id, settings.merchant_id, amount, to_ms(day + timedelta(minutes=rng.randint(0, 660))),
                     txn_id)).rowcount
    return added


def seed_medicines() -> int:
    """Sample category, rack, price, reorder level and quantity for every medicine, filling gaps only."""
    rng = random.Random(41)
    levels = {"fever and pain": 30, "cold and allergy": 25, "stomach": 20, "long term": 20, "hydration": 15,
              "vitamins": 10, "skin": 8, "other": 6}
    prices = (("injection", 90, 650), ("inhaler", 180, 450), ("syrup", 55, 160), ("suspension", 45, 130),
              ("drops", 40, 150), ("cream", 35, 160), ("ointment", 35, 140), ("gel", 60, 180),
              ("sachet", 8, 25), ("capsule", 30, 190), ("tablet", 15, 180))
    racks: dict[str, int] = {}
    rows, changes = [], []
    for item in inventory.items():
        group = stock.category(item["name"])
        racks[group] = racks.get(group, 0) + 1
        letter = "ABCDEFGH"[list(levels).index(group)]
        rack = f"{letter}-{(racks[group] - 1) // 6 + 1:02d}"
        level = levels[group]
        low, high = next(((lo, hi) for word, lo, hi in prices if word in item["name"].lower()), (30, 220))
        price = item["price"] or rng.randint(low, high)
        quantity = item["quantity"]
        if quantity is None:
            # Roughly one in six is running low, so there is something to reorder.
            quantity = (rng.randint(1, level) if rng.random() < 0.16 else rng.randint(level + 5, level * 4)) \
                if item["available"] else 0
        rows.append((settings.merchant_id, item["name"], group, rack, level))
        changes.append((quantity, price, item["id"]))
    with db.tx() as conn:
        cursor = conn.cursor()
        cursor.executemany(
            'INSERT INTO munim_medicine_info ("merchantId", name, category, rack, "reorderLevel") '
            "VALUES (%s, %s, %s, %s, %s) ON CONFLICT DO NOTHING", rows)
        cursor.executemany("UPDATE munim_inventory SET quantity = %s, price = %s WHERE id = %s", changes)
    return len(rows)


def seed_item_sales() -> int:
    """90 days of made-up weekly medicine sales, marked 'demo', so stock prediction can be shown."""
    rng = random.Random(23)
    weekly = {"fever and pain": 28, "cold and allergy": 22, "stomach": 18, "long term": 14, "hydration": 12,
              "vitamins": 8, "skin": 6, "other": 3}
    rows = []
    for item in inventory.items():
        base = weekly[stock.category(item["name"])] * rng.uniform(0.4, 1.4)
        for week in range(13):
            when = now_ms() - (week * 7 + 1) * DAY_MS
            growth = 1.25 - week * 0.03 if stock.category(item["name"]) == "cold and allergy" else 1.0
            quantity = max(0, round(base * growth * rng.uniform(0.8, 1.2)))
            if quantity:
                rows.append((f"DEMO-{item['id']}-{week}", settings.merchant_id, item["name"], quantity, when))
    with db.tx() as conn:
        conn.cursor().executemany(
            'INSERT INTO munim_item_sales (id, "merchantId", item, quantity, at, source) '
            "VALUES (%s, %s, %s, %s, %s, 'demo') ON CONFLICT (id) DO NOTHING", rows)
    return len(rows)


def seed_debtor(phone: str, name: str, amount: float) -> None:
    customer = khata.create_customer(name, phone, "Hindi", consent=True)
    khata.update_customer(customer["id"], {"consentGiven": True})
    entry_id = f"E-DEMO-{customer['id']}"
    khata.add_entry(customer["id"], amount, "Demo grocery udhaar", True, entry_id)
    age = (shop.get()["toleranceDays"] + 5) * DAY_MS
    db.execute("UPDATE udhaar_entries SET at = %s WHERE id = %s", (now_ms() - age, entry_id))
    khata.refresh_state(customer["id"])
    print(f"{customer['name']} owes {amount:.0f} and is overdue.")
    if not is_allowed(phone):
        print("Add this number to ALLOWED_NUMBERS, or it will not be called.")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--phone", help="a phone you control, to receive test calls")
    parser.add_argument("--name", default="Test Customer")
    parser.add_argument("--amount", type=float, default=500)
    parser.add_argument("--medicines-only", action="store_true", help="only the medicine catalogue and its sales")
    parser.add_argument("--remove", action="store_true", help="delete the demo sales")
    args = parser.parse_args()
    db.init(settings.database_url)
    db.migrate()
    try:
        if args.remove:
            print(db.execute('DELETE FROM txns WHERE "merchantId" = %s AND source = \'demo\'',
                             (settings.merchant_id,)), "demo sales removed")
            print(db.execute('DELETE FROM munim_item_sales WHERE "merchantId" = %s AND source = \'demo\'',
                             (settings.merchant_id,)), "demo medicine sales removed")
            return
        if not args.medicines_only:
            print(seed_sales(), "demo sales added")
        inventory.import_excel_if_empty()
        print(seed_medicines(), "medicines given sample category, rack, price and quantity")
        print(seed_item_sales(), "weekly demo medicine sales ready")
        if args.phone:
            seed_debtor(args.phone, args.name, args.amount)
    finally:
        db.close()


if __name__ == "__main__":
    main()
