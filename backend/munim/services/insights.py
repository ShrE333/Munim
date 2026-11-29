"""Sales figures, forecast and the restock picture. All numbers come from the database."""
import calendar
from datetime import date, datetime, timedelta

from .. import db
from ..config import settings
from ..util import DAY_MS, IST, from_ms, now_ist, now_ms, start_of_day_ms, to_ms
from . import calls, inventory, khata, shop, stock

HISTORY_DAYS = 90


def _total(since: int, until: int | None = None, include_khata: bool = True) -> tuple[float, int]:
    row = db.one(
        'SELECT COALESCE(SUM(amount), 0) AS total, COUNT(*) AS count FROM txns '
        'WHERE "merchantId" = %s AND status = \'success\' AND at >= %s AND at < %s AND (%s OR source <> \'khata\')',
        (settings.merchant_id, since, until or now_ms() + DAY_MS, include_khata))
    return round(float(row["total"]), 2), row["count"]


def last_payment() -> dict | None:
    return db.one(
        'SELECT "payerName", amount, at, method FROM txns WHERE "merchantId" = %s AND status = \'success\' '
        "ORDER BY at DESC LIMIT 1", (settings.merchant_id,))


def daily_sales(days: int = HISTORY_DAYS) -> dict:
    """Sales per day, excluding khata repayments, which are money for older sales."""
    rows = db.query(
        'SELECT at, amount FROM txns WHERE "merchantId" = %s AND status = \'success\' AND source <> \'khata\' '
        "AND at >= %s", (settings.merchant_id, start_of_day_ms(days)))
    totals: dict = {}
    for row in rows:
        day = from_ms(row["at"]).date()
        totals[day] = totals.get(day, 0) + row["amount"]
    return totals


def predict(history: dict, target_days: list, today) -> tuple[list[float], str]:
    """Weekday averages scaled by the recent trend. `history` is {date: total}."""
    past = {d: v for d, v in history.items() if d < today}
    if not past:
        return [0.0] * len(target_days), "none"
    first = min(past)
    # Days with no sales inside the covered period count as zero.
    series = {first + timedelta(days=i): past.get(first + timedelta(days=i), 0.0)
              for i in range((today - first).days)}
    values = list(series.values())
    mean = sum(values) / len(values)
    if len(values) < 14:
        return [round(mean, 2)] * len(target_days), "low"
    weekday = {}
    for day, value in series.items():
        weekday.setdefault(day.weekday(), []).append(value)
    recent = sum(values[-14:]) / 14
    before = values[-28:-14]
    earlier = sum(before) / len(before) if before else recent
    trend = min(1.2, max(0.8, recent / earlier)) if earlier else 1.0
    recent_mean = sum(values[-28:]) / len(values[-28:])
    result = []
    for day in target_days:
        same = weekday.get(day.weekday(), [])
        factor = (sum(same) / len(same)) / mean if same and mean else 1.0
        result.append(round(recent_mean * factor * trend, 2))
    return result, "good" if len(values) >= 56 else "medium"


def _midnight_ms(day: date) -> int:
    return to_ms(datetime(day.year, day.month, day.day, tzinfo=IST))


def forecast() -> dict:
    today = now_ist().date()
    history = daily_sales()
    year, month = (today.year + 1, 1) if today.month == 12 else (today.year, today.month + 1)
    next_month = [today.replace(year=year, month=month, day=d)
                  for d in range(1, calendar.monthrange(year, month)[1] + 1)]
    next_values, confidence = predict(history, next_month, today)
    ahead = [today + timedelta(days=i) for i in range(1, 15)]
    ahead_values, _ = predict(history, ahead, today)
    month_start = to_ms(now_ist().replace(day=1, hour=0, minute=0, second=0, microsecond=0))
    daily = [{"date": _midnight_ms(today - timedelta(days=i)),
              "amount": round(history.get(today - timedelta(days=i), 0.0), 2), "predicted": False}
             for i in range(29, -1, -1)]
    daily += [{"date": _midnight_ms(d), "amount": v, "predicted": True} for d, v in zip(ahead, ahead_values)]
    return {
        "todaySales": _total(start_of_day_ms(), include_khata=False)[0],
        "monthSales": _total(month_start, include_khata=False)[0],
        "nextMonthSales": round(sum(next_values), 2),
        "nextMonth": f"{calendar.month_name[month]} {year}",
        "confidence": confidence,
        "daysOfHistory": (today - min(history)).days if history else 0,
        "daily": daily,
    }


def dashboard() -> dict:
    everyone = khata.customers()
    today = _total(start_of_day_ms())
    return {
        "todayCollected": today[0], "todayCount": today[1],
        "yesterdayCollected": _total(start_of_day_ms(1), start_of_day_ms())[0],
        "totalOutstanding": round(sum(c["outstanding"] for c in everyone), 2),
        "overdueAmount": round(sum(c["overdue"] for c in everyone), 2),
        "overdueCount": sum(1 for c in everyone if c["overdue"] > 0),
        "pendingApprovals": len(khata.requests("pending_approval")),
        "pendingRequests": db.one(
            'SELECT COUNT(*) AS n FROM munim_requests WHERE "merchantId" = %s AND status = \'open\'',
            (settings.merchant_id,))["n"],
    }


def today_summary() -> dict:
    """Just what "how was business today" needs, in as few queries as possible."""
    today = _total(start_of_day_ms())
    return {"todayCollected": today[0], "todayCount": today[1],
            "yesterdayCollected": _total(start_of_day_ms(1), start_of_day_ms())[0],
            "collectedLast7Days": _total(start_of_day_ms(6))[0]}


def demand(days: int = 30) -> list[dict]:
    """What customers asked for that was not simply available."""
    return db.query(
        'SELECT MIN(item) AS item, COUNT(*) AS asked FROM munim_inquiries WHERE "merchantId" = %s '
        "AND availability <> 'AVAILABLE' AND \"createdAt\" >= %s GROUP BY lower(item) ORDER BY asked DESC LIMIT 10",
        (settings.merchant_id, now_ms() - days * DAY_MS))


def restock() -> dict:
    stock = inventory.attention() if shop.get()["type"] == "medical" else {
        "outOfStock": [], "lowStock": [], "expiringWithin90Days": []}
    return {**stock, "askedByCustomers": demand()}


def snapshot() -> dict:
    """Everything Munim is allowed to talk about."""
    prediction = forecast()
    prediction.pop("daily")
    last = last_payment()
    if last:
        last = {**last, "at": from_ms(last["at"]).strftime("%d %B %H:%M")}
    late = calls.queue_list()
    return {
        "now": now_ist().strftime("%A %d %B %Y, %H:%M"),
        "shop": {k: shop.get()[k] for k in ("name", "type", "openTime", "closeTime", "toleranceDays")},
        "money": dashboard(),
        "collectedLast7Days": _total(start_of_day_ms(6))[0],
        "collectedLast30Days": _total(start_of_day_ms(29))[0],
        "lastPayment": last,
        "forecast": prediction,
        "overdueCustomers": [{k: c[k] for k in ("name", "amount", "daysOverdue", "reason")} for c in late[:8]],
        "restock": restock(),
        "festivalsAhead": stock.upcoming(),
        "stockPlanNext30Days": stock.plan()["items"][:8],
    }
