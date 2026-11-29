"""'Do you have this?' questions on WhatsApp, answered from stock or by the shopkeeper."""
from datetime import datetime, timedelta

from .. import db
from ..config import settings
from ..util import DAY_MS, IST, new_ref, now_ist, now_ms, pretty_date, start_of_day_ms, to_ms
from . import calls, events, inventory, messaging, screen, shop

OPEN_STATUSES = ("open", "scheduled")


class RequestError(ValueError):
    pass


def _log_inquiry(phone: str, item: str, query: str, availability: str) -> None:
    db.execute(
        'INSERT INTO munim_inquiries ("merchantId", phone, item, query, availability, "createdAt") '
        "VALUES (%s, %s, %s, %s, %s, %s)", (settings.merchant_id, phone, item, query[:500], availability, now_ms()))


def inquiries(limit: int = 200) -> list[dict]:
    rows = db.query('SELECT id, phone, item, query, availability, "createdAt" FROM munim_inquiries '
                    'WHERE "merchantId" = %s ORDER BY id DESC LIMIT %s', (settings.merchant_id, limit))
    for row in rows:
        row["customerName"] = f"Customer {(row['phone'] or '')[-4:]}"
        row["status"] = row["availability"].replace("_", " ").lower()
    return rows


_SELECT = ('SELECT id, "chatId", phone, "customerName", item, language, status, "createdAt", "answeredAt", '
           '"readyDate", note FROM munim_requests ')


def get(request_id: str) -> dict | None:
    return db.one(_SELECT + 'WHERE id = %s AND "merchantId" = %s', (request_id.upper(), settings.merchant_id))


def requests(status: str | None = None) -> list[dict]:
    if status:
        return db.query(_SELECT + 'WHERE "merchantId" = %s AND status = %s ORDER BY "createdAt" DESC',
                        (settings.merchant_id, status))
    return db.query(_SELECT + 'WHERE "merchantId" = %s ORDER BY "createdAt" DESC LIMIT 100', (settings.merchant_id,))


def _open_hours(info: dict) -> str:
    return f"The shop is open from {shop.hours_text(info)}, so you can come any time then."


def ask(item: str, query: str, chat_id: str, phone: str, name: str, language: str) -> dict:
    """Returns {'reply': English text, 'choices': [...] when the strength is unclear}."""
    info = shop.get()
    item = " ".join(item.split())[:120]
    if info["type"] == "medical":
        matches = inventory.lookup(item) or inventory.lookup(query)
        if len(matches) > 1:
            choices = [m["name"] for m in matches[:6]]
            return {"reply": "Which one do you need?\n" + "\n".join(
                f"{n}. {c}" for n, c in enumerate(choices, 1)) + "\nReply with the number.", "choices": choices}
        if matches and inventory.in_stock(matches[0]):
            _log_inquiry(phone, matches[0]["name"], query, "AVAILABLE")
            return {"reply": f"Yes, {matches[0]['name']} is available. {_open_hours(info)}"}
        if matches:
            item = matches[0]["name"]
        _log_inquiry(phone, item, query, "UNAVAILABLE" if matches else "UNKNOWN")
    else:
        # No stock tracking: reuse the answer the shopkeeper already gave today.
        earlier = db.one(
            _SELECT + 'WHERE "merchantId" = %s AND "itemKey" = %s AND status IN (\'answered_yes\', \'answered_no\') '
            'AND "answeredAt" >= %s ORDER BY "answeredAt" DESC LIMIT 1',
            (settings.merchant_id, inventory.item_key(item), start_of_day_ms()))
        if earlier:
            yes = earlier["status"] == "answered_yes"
            _log_inquiry(phone, item, query, "AVAILABLE" if yes else "UNAVAILABLE")
            return {"reply": f"Yes, {item} is available. {_open_hours(info)}" if yes
                    else f"Sorry, {item} is not available today."}
        _log_inquiry(phone, item, query, "ASKED_SHOP")

    request_id = new_ref("R")
    created = db.execute(
        'INSERT INTO munim_requests (id, "merchantId", "chatId", phone, "customerName", item, "itemKey", language, '
        '"createdAt") VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s) ON CONFLICT DO NOTHING',
        (request_id, settings.merchant_id, chat_id, phone, name, item, inventory.item_key(item), language, now_ms()))
    if not created:
        return {"reply": f"We are still checking {item} with the shop. We will message you soon."}
    question = (f"A customer needs {item}. How long will it take to get it?" if info["type"] == "medical"
                else f"A customer is asking for {item}. Is it available?")
    events.emit("availability_request", question, name, request_id, question)
    if (screen.current() or {}).get("type") != "qr":
        hint = "Say: it will take 2 days" if info["type"] == "medical" else "Say: yes, it is available"
        screen.show({"type": "queue", "title": "Customer needs",
                     "items": [{"name": item, "amount": "", "note": hint}]}, 90)
    messaging.notify_owner(f"{question}\nReply '{request_id} yes', '{request_id} no' or '{request_id} 2 days'.")
    return {"reply": f"Let me check {item} with the shop. We will message you shortly."}


def _ready_ms(info: dict, ready_date, ready_in_days, ready_in_minutes) -> int | None:
    """When the item arrives. A plain date means opening time plus one hour on that day."""
    if ready_in_minutes is not None:
        return now_ms() + int(ready_in_minutes) * 60_000
    hour, minute = (int(p) for p in info["openTime"].split(":"))
    if ready_in_days is not None:
        day = now_ist() + timedelta(days=int(ready_in_days))
    elif isinstance(ready_date, (int, float)):
        return int(ready_date)
    elif ready_date:
        try:
            day = datetime.strptime(str(ready_date)[:10], "%Y-%m-%d").replace(tzinfo=IST)
        except ValueError as exc:
            raise RequestError("readyDate must be YYYY-MM-DD") from exc
    else:
        return None
    return to_ms(day.replace(hour=min(hour + 1, 23), minute=minute, second=0, microsecond=0))


def answer(request_id: str, available: bool, ready_date=None, ready_in_days=None, ready_in_minutes=None,
           note: str = "") -> dict:
    """The shopkeeper's reply. Only the first answer counts."""
    request = get(request_id)
    if not request:
        raise RequestError("Request not found")
    if request["status"] != "open":
        raise RequestError(f"This request was already answered ({request['status']})")
    info = shop.get()
    ready = _ready_ms(info, ready_date, ready_in_days, ready_in_minutes)
    if ready is not None and not now_ms() - DAY_MS < ready < now_ms() + 365 * DAY_MS:
        raise RequestError("The arrival date must be within the next year")
    later = ready is not None and ready > now_ms()
    status = "scheduled" if later else "answered_yes" if available else "answered_no"
    changed = db.execute(
        'UPDATE munim_requests SET status = %s, "answeredAt" = %s, "readyDate" = %s, note = %s '
        "WHERE id = %s AND status = 'open'", (status, now_ms(), ready if later else None, note[:300], request["id"]))
    if not changed:
        raise RequestError("This request was already answered")
    item = request["item"]
    if status == "scheduled":
        text = (f"{item} will be ready for you on {pretty_date(ready)}. We will remind you that day. "
                f"The shop is open from {shop.hours_text(info)}.")
    elif status == "answered_yes":
        text = f"Yes, {item} is available. {_open_hours(info)}"
    else:
        text = f"Sorry, {item} is not available at the moment."
    if note:
        text += f" Note from the shop: {note}"
    sent = messaging.send(request["phone"], text, request["language"], chat_id=request["chatId"])
    events.emit("availability_answered", f"{item}: {status.replace('_', ' ')}",
                "Customer informed" if sent else "Could not message the customer", request["id"])
    result = get(request["id"])
    result["customerInformed"] = sent
    return result


def send_due_reminders() -> int:
    """On the arrival day, message the customer and queue a reminder call."""
    if not calls.in_call_window():
        return 0
    due = db.query(_SELECT + 'WHERE "merchantId" = %s AND status = \'scheduled\' AND "readyDate" <= %s',
                   (settings.merchant_id, now_ms()))
    sent = 0
    for request in due:
        claimed = db.execute(
            'UPDATE munim_requests SET status = \'reminded\', "remindedAt" = %s WHERE id = %s AND status = \'scheduled\'',
            (now_ms(), request["id"]))
        if not claimed:
            continue
        messaging.send(request["phone"],
                       f"Reminder: your {request['item']} is expected today at {shop.get()['name']}.",
                       request["language"], chat_id=request["chatId"])
        calls.queue_reminder(request["customerName"], request["phone"], request["language"], request["id"])
        events.emit("reminder", f"Reminder sent for {request['item']}", request["customerName"] or "", request["id"],
                    f"I have reminded the customer about {request['item']}.")
        sent += 1
    return sent
