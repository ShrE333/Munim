"""Customers, credit entries, repayments and QR requests that need the shopkeeper's approval."""
import difflib
from urllib.parse import quote

from .. import db
from ..config import settings
from ..providers import ProviderError, waha
from ..util import DAY_MS, language_name, new_id, new_ref, normalize_phone, now_ms, rupees
from . import events, messaging, shop

MAX_AMOUNT = 100_000


class KhataError(ValueError):
    pass


def check_amount(amount) -> float:
    try:
        value = round(float(amount), 2)
    except (TypeError, ValueError) as exc:
        raise KhataError("Amount must be a number") from exc
    if not 0 < value <= MAX_AMOUNT:
        raise KhataError(f"Amount must be between 1 and {MAX_AMOUNT}")
    return value


# ---------------------------------------------------------------- balances

def ledger(entries: list[dict], repayments: list[dict], tolerance_days: int, now: int | None = None) -> dict:
    """Repayments clear the oldest credit first; what is left and older than the window is overdue."""
    now = now or now_ms()
    paid = sum(r["amount"] for r in repayments)
    outstanding = overdue = unconfirmed = 0.0
    days_overdue = 0
    for entry in sorted(entries, key=lambda e: e["at"]):
        used = min(paid, entry["amount"])
        paid -= used
        remaining = entry["amount"] - used
        if remaining <= 0.005:
            continue
        outstanding += remaining
        late_ms = now - (entry["at"] + tolerance_days * DAY_MS)
        if late_ms >= 0:
            overdue += remaining
            days_overdue = max(days_overdue, late_ms // DAY_MS)
            if not entry["customerConfirmed"]:
                unconfirmed += remaining
    return {
        "outstanding": round(outstanding, 2), "overdue": round(overdue, 2),
        "daysOverdue": int(days_overdue), "unconfirmedOverdue": round(unconfirmed, 2),
    }


def customers() -> list[dict]:
    """Every customer with balances."""
    merchant = (settings.merchant_id,)
    rows = db.query('SELECT * FROM customers WHERE "merchantId" = %s ORDER BY name', merchant)
    entries, repayments = {}, {}
    for row in db.query('SELECT * FROM udhaar_entries WHERE "merchantId" = %s', merchant):
        entries.setdefault(row["customerId"], []).append(row)
    for row in db.query('SELECT * FROM repayments WHERE "merchantId" = %s', merchant):
        repayments.setdefault(row["customerId"], []).append(row)
    tolerance = shop.get()["toleranceDays"]
    result = []
    for row in rows:
        row.pop("updatedAt", None)
        row.pop("merchantId", None)
        row["consentGiven"] = bool(row["consentGiven"])
        row.update(ledger(entries.get(row["id"], []), repayments.get(row["id"], []), tolerance))
        result.append(row)
    return result


def ledger_book() -> list[dict]:
    """Every customer with their entries and repayments, in two queries."""
    merchant = (settings.merchant_id,)
    entries, repayments = {}, {}
    for row in db.query('SELECT id, "customerId", amount, at, items, "customerConfirmed", "confirmationRef" '
                        'FROM udhaar_entries WHERE "merchantId" = %s ORDER BY at', merchant):
        row["customerConfirmed"] = bool(row["customerConfirmed"])
        entries.setdefault(row["customerId"], []).append(row)
    for row in db.query('SELECT id, "customerId", amount, at, via FROM repayments WHERE "merchantId" = %s ORDER BY at',
                        merchant):
        repayments.setdefault(row["customerId"], []).append(row)
    return [{**c, "entries": entries.get(c["id"], []), "repayments": repayments.get(c["id"], [])}
            for c in customers()]


def get_customer(customer_id: str, detail: bool = False) -> dict | None:
    found = next((c for c in customers() if c["id"] == customer_id), None)
    if found and detail:
        found["entries"] = db.query(
            'SELECT id, amount, at, items, "customerConfirmed", "confirmationRef" FROM udhaar_entries '
            'WHERE "customerId" = %s ORDER BY at DESC', (customer_id,))
        for entry in found["entries"]:
            entry["customerConfirmed"] = bool(entry["customerConfirmed"])
        found["repayments"] = db.query(
            'SELECT id, amount, at, via FROM repayments WHERE "customerId" = %s ORDER BY at DESC',
            (customer_id,))
    return found


def find_by_phone(phone: str) -> dict | None:
    number = normalize_phone(phone)
    return next((c for c in customers() if number and normalize_phone(c["phone"]) == number), None)


HONORIFICS = {"ji", "jee", "bhai", "sir", "madam", "mr", "mrs", "shri"}


def names_alike(spoken: str, saved: str) -> bool:
    """'Vishal Shukla ji' matches the saved name 'vish'."""
    said = [w for w in spoken.lower().split() if w not in HONORIFICS]
    kept = saved.lower().split()
    return any(len(a) >= 3 and len(b) >= 3 and (a.startswith(b) or b.startswith(a)) for a in said for b in kept)


def find_by_name(name: str) -> list[dict]:
    """Best matches for a spoken name."""
    wanted = " ".join(w for w in name.lower().split() if w not in HONORIFICS)
    if not wanted:
        return []
    everyone = customers()
    exact = [c for c in everyone if c["name"].lower() == wanted]
    if exact:
        return exact
    words = [c for c in everyone if set(wanted.split()) <= set(c["name"].lower().split())]
    if words:
        return words
    alike = [c for c in everyone if names_alike(wanted, c["name"])]
    if len(alike) == 1:
        return alike
    scored = []
    for c in everyone:
        score = max(difflib.SequenceMatcher(None, wanted, part).ratio()
                    for part in [c["name"].lower(), *c["name"].lower().split()])
        if score >= 0.75:
            scored.append((score, c))
    if not scored:
        return []
    best = max(s for s, _ in scored)
    return [c for s, c in scored if s >= best - 0.01]


# ---------------------------------------------------------------- changes

def _insert_customer(conn, name: str, phone: str, language: str, consent: bool) -> str:
    customer_id = new_id("C")
    due = now_ms() + shop.get()["toleranceDays"] * DAY_MS
    conn.execute(
        'INSERT INTO customers (id, "merchantId", name, phone, language, "riskBand", "paydayDayOfMonth", '
        '"avgDaysLate", "dueDate", state, "consentGiven") VALUES (%s, %s, %s, %s, %s, 3, 1, 0, %s, %s, %s)',
        (customer_id, settings.merchant_id, name, phone, language, due, "open", int(consent)),
    )
    return customer_id


def create_customer(name: str, phone: str, language: str = "Hindi", consent: bool = False) -> dict:
    number = normalize_phone(phone)
    if not name.strip() or not number:
        raise KhataError("A name and a valid phone number are required")
    existing = find_by_phone(number)
    if existing:
        return existing
    with db.tx() as conn:
        customer_id = _insert_customer(conn, name.strip()[:80], number, language, consent)
    return get_customer(customer_id)


def update_customer(customer_id: str, patch: dict) -> dict:
    changes = {k: v for k, v in patch.items() if k in {"name", "phone", "language", "consentGiven"} and v is not None}
    if "phone" in changes:
        changes["phone"] = normalize_phone(changes["phone"])
        if not changes["phone"]:
            raise KhataError("Invalid phone number")
    if "consentGiven" in changes:
        changes["consentGiven"] = int(bool(changes["consentGiven"]))
    if changes:
        assignments = ", ".join(f'"{k}" = %s' for k in changes)
        db.execute(f'UPDATE customers SET {assignments}, "updatedAt" = now() WHERE id = %s AND "merchantId" = %s',
                   (*changes.values(), customer_id, settings.merchant_id))
    found = get_customer(customer_id)
    if not found:
        raise KhataError("Customer not found")
    return found


def add_entry(customer_id: str, amount, items: str = "", confirmed: bool = False,
              entry_id: str | None = None) -> dict:
    """Repeating the same entry_id never records the credit twice."""
    if not get_customer(customer_id):
        raise KhataError("Customer not found")
    entry = {"id": entry_id or new_id("E"), "customerId": customer_id, "amount": check_amount(amount),
             "at": now_ms(), "items": items.strip()[:300] or "Udhaar"}
    db.execute(
        'INSERT INTO udhaar_entries (id, "merchantId", "customerId", amount, at, items, "customerConfirmed") '
        "VALUES (%s, %s, %s, %s, %s, %s, %s) ON CONFLICT (id) DO NOTHING",
        (entry["id"], settings.merchant_id, customer_id, entry["amount"], entry["at"], entry["items"], int(confirmed)),
    )
    refresh_state(customer_id)
    return db.one('SELECT id, "customerId", amount, at, items, "customerConfirmed" FROM udhaar_entries WHERE id = %s',
                  (entry["id"],))


def confirm_entry(entry_id: str) -> None:
    if not db.execute('UPDATE udhaar_entries SET "customerConfirmed" = 1, "updatedAt" = now() '
                      'WHERE id = %s AND "merchantId" = %s', (entry_id, settings.merchant_id)):
        raise KhataError("Entry not found")


def insert_repayment(conn, repayment_id: str, customer_id: str, amount: float, via: str) -> bool:
    return conn.execute(
        'INSERT INTO repayments (id, "merchantId", "customerId", amount, at, via) '
        "VALUES (%s, %s, %s, %s, %s, %s) ON CONFLICT (id) DO NOTHING",
        (repayment_id, settings.merchant_id, customer_id, amount, now_ms(), via[:60]),
    ).rowcount == 1


def add_repayment(customer_id: str, amount, via: str = "Cash", repayment_id: str | None = None) -> dict:
    customer = get_customer(customer_id)
    if not customer:
        raise KhataError("Customer not found")
    value = check_amount(amount)
    repayment_id = repayment_id or new_id("R")
    with db.tx() as conn:
        created = insert_repayment(conn, repayment_id, customer_id, value, via)
        if created:
            events.emit("repayment", f"{rupees(value)} repaid by {customer['name']}", f"Via {via}",
                        customer_id, f"Received {rupees(value)} from {customer['name']}.", conn=conn)
    refresh_state(customer_id)
    return db.one('SELECT id, "customerId", amount, at, via FROM repayments WHERE id = %s', (repayment_id,))


def refresh_state(customer_id: str) -> None:
    """Keeps the columns the app already reads in step with the ledger."""
    customer = get_customer(customer_id)
    if not customer:
        return
    if customer["outstanding"] <= 0:
        state = "cleared"
    elif customer["overdue"] > 0:
        state = "overdue"
    elif customer.get("promiseDate") and customer["promiseDate"] > now_ms():
        state = "promised"
    else:
        state = "open"
    oldest = db.one('SELECT MIN(at) AS at FROM udhaar_entries WHERE "customerId" = %s', (customer_id,))
    due = (oldest["at"] or now_ms()) + shop.get()["toleranceDays"] * DAY_MS
    db.execute('UPDATE customers SET state = %s, "dueDate" = %s, "updatedAt" = now() WHERE id = %s',
               (state, due, customer_id))


# ---------------------------------------------------------------- QR requests

def shop_whatsapp_number() -> str:
    number = normalize_phone(settings.shop_whatsapp_number)
    if not number and waha.configured():
        try:
            number = normalize_phone((waha.session_info().get("me") or {}).get("id"))
        except ProviderError:
            number = ""
    if not number:
        raise KhataError("Set SHOP_WHATSAPP_NUMBER to create khata QR codes")
    return number


def qr_text(ref: str | None, purpose: str) -> str:
    words = ["KHATA"] + (["PAY"] if purpose == "repay" else []) + ([ref] if ref else [])
    return f"https://wa.me/{shop_whatsapp_number()}?text={quote(' '.join(words))}"


def create_qr(amount=None, customer_id: str | None = None, purpose: str = "credit", note: str = "") -> dict:
    if purpose not in ("credit", "repay"):
        raise KhataError("purpose must be 'credit' or 'repay'")
    value = check_amount(amount) if amount not in (None, "") else None
    customer = None
    if customer_id:
        customer = get_customer(customer_id)
        if not customer:
            raise KhataError("Customer not found")
    ref = new_ref("K")
    text = qr_text(ref, purpose)
    db.execute(
        'INSERT INTO khata_requests (id, "merchantId", "customerId", "customerName", amount, mode, purpose, note, '
        '"createdAt", status) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, \'open\')',
        (ref, settings.merchant_id, customer_id, customer["name"] if customer else None, value,
         "fixed" if value else "open", purpose, note[:300], now_ms()),
    )
    return {"ref": ref, "amount": value, "purpose": purpose, "status": "open", "qrText": text}


_REQUEST_SELECT = (
    'SELECT r.id AS ref, r."customerId", COALESCE(r."customerName", c.name) AS "customerName", c.phone, '
    'r.amount, r.purpose, r.status, r.note, r."createdAt", r."resolvedAt", c.language AS "claimLanguage", '
    'c."chatId" FROM khata_requests r LEFT JOIN munim_khata_claims c ON c.ref = r.id '
)


def get_request(ref: str) -> dict | None:
    return db.one(_REQUEST_SELECT + 'WHERE r.id = %s AND r."merchantId" = %s', (ref.upper(), settings.merchant_id))


def requests(status: str | None = None) -> list[dict]:
    if status:
        return db.query(_REQUEST_SELECT + 'WHERE r."merchantId" = %s AND r.status = %s ORDER BY r."createdAt" DESC',
                        (settings.merchant_id, status))
    return db.query(_REQUEST_SELECT + 'WHERE r."merchantId" = %s ORDER BY r."createdAt" DESC LIMIT 100',
                    (settings.merchant_id,))


def claim(ref: str, phone: str, chat_id: str, name: str, amount: float, language: str) -> str:
    """A customer sent the QR message. Returns 'pending', 'repeat', 'used' or 'missing'."""
    ref = ref.upper()
    number = normalize_phone(phone)
    with db.tx() as conn:
        row = conn.execute('SELECT * FROM khata_requests WHERE id = %s AND "merchantId" = %s FOR UPDATE',
                           (ref, settings.merchant_id)).fetchone()
        if not row:
            return "missing"
        if row["status"] != "open":
            owner = conn.execute('SELECT "chatId" FROM munim_khata_claims WHERE ref = %s', (ref,)).fetchone()
            return "repeat" if owner and owner["chatId"] == chat_id else "used"
        conn.execute(
            'INSERT INTO munim_khata_claims (ref, "merchantId", phone, "chatId", name, language, "claimedAt") '
            "VALUES (%s, %s, %s, %s, %s, %s, %s)",
            (ref, settings.merchant_id, number, chat_id, name, language, now_ms()),
        )
        value = row["amount"] or amount
        if not value:
            raise KhataError("This request needs an amount")
        display = row["customerName"] or name
        conn.execute(
            'UPDATE khata_requests SET status = \'pending_approval\', amount = %s, "customerName" = %s, '
            '"updatedAt" = now() WHERE id = %s', (value, display, ref))
        warning = ""
        if row["customerId"]:
            expected = conn.execute("SELECT phone FROM customers WHERE id = %s", (row["customerId"],)).fetchone()
            if expected and normalize_phone(expected["phone"]) != number:
                warning = " Note: sent from a different number than this customer's."
        events.emit(
            "khata_pending", f"Approve {rupees(value)} khata for {display}?",
            f"From number ending {number[-4:]}.{warning}", ref,
            f"{display} wants to add {rupees(value)} to the khata. Please approve or reject.{warning}", conn=conn)
    messaging.notify_owner(f"Khata request {ref}: {display}, {rupees(value)}. Reply 'approve {ref}' or 'reject {ref}'.")
    return "pending"


def new_request_from_chat(phone: str, chat_id: str, name: str, amount: float, language: str) -> str:
    """Counter QR or a typed 'KHATA 100' without a reference."""
    value = check_amount(amount)
    number = normalize_phone(phone)
    duplicate = db.one(
        'SELECT r.id FROM khata_requests r JOIN munim_khata_claims c ON c.ref = r.id '
        'WHERE r."merchantId" = %s AND c.phone = %s AND r.amount = %s AND r.status = \'pending_approval\' '
        'AND r."createdAt" > %s', (settings.merchant_id, number, value, now_ms() - 120_000))
    if duplicate:
        return duplicate["id"]
    ref = new_ref("K")
    known = find_by_phone(number)
    db.execute(
        'INSERT INTO khata_requests (id, "merchantId", "customerId", "customerName", mode, purpose, "createdAt", status) '
        "VALUES (%s, %s, %s, %s, 'open', 'credit', %s, 'open')",
        (ref, settings.merchant_id, known["id"] if known else None, known["name"] if known else None, now_ms()))
    claim(ref, number, chat_id, name, value, language)
    return ref


def approve(ref: str, amount=None) -> dict:
    """The human in the loop. Safe to call twice."""
    ref = ref.upper()
    override = check_amount(amount) if amount not in (None, "") else None
    request = get_request(ref)
    if not request:
        raise KhataError("Request not found")
    if request["status"] == "approved":
        return request
    if request["status"] != "pending_approval":
        raise KhataError(f"Request is {request['status']}, not waiting for approval")
    customer_id = request["customerId"]
    if not customer_id:
        known = find_by_phone(request["phone"])
        customer_id = known["id"] if known else None
    existing = get_customer(customer_id) if customer_id else None
    # Sending the khata message is agreement to reminders, but only from the customer's own number.
    own_number = bool(existing) and normalize_phone(existing["phone"]) == request["phone"]
    with db.tx() as conn:
        row = conn.execute(
            'UPDATE khata_requests SET status = \'approved\', "resolvedAt" = %s, "updatedAt" = now() '
            "WHERE id = %s AND status = 'pending_approval' RETURNING *", (now_ms(), ref)).fetchone()
        if row:
            value = override or row["amount"]
            if not customer_id:
                customer_id = _insert_customer(
                    conn, row["customerName"] or f"Customer {request['phone'][-4:]}", request["phone"],
                    language_name(request["claimLanguage"]), True)
            elif own_number:
                conn.execute('UPDATE customers SET "consentGiven" = 1 WHERE id = %s', (customer_id,))
            conn.execute(
                'INSERT INTO udhaar_entries (id, "merchantId", "customerId", amount, at, items, "customerConfirmed", '
                '"confirmationRef") VALUES (%s, %s, %s, %s, %s, %s, 1, %s) ON CONFLICT (id) DO NOTHING',
                (f"E-{ref}", settings.merchant_id, customer_id, value, now_ms(), row["note"] or "Khata QR", ref))
            conn.execute(
                'UPDATE khata_requests SET "customerId" = %s, "resolvedAmount" = %s WHERE id = %s',
                (customer_id, value, ref))
            events.emit("khata_approved", f"{rupees(value)} added to khata", row["customerName"] or "", ref,
                        f"{rupees(value)} added to the khata of {row['customerName']}.", conn=conn)
    if row:
        refresh_state(customer_id)
        customer = get_customer(customer_id)
        window = shop.get()["toleranceDays"]
        messaging.send(
            request["phone"],
            f"Approved. {rupees(value)} is added to your khata at {shop.get()['name']}. "
            f"Total due: {rupees(customer['outstanding'])}. Please pay within {window} days.",
            request["claimLanguage"] or "en-IN", chat_id=request["chatId"])
    return get_request(ref)


def reject(ref: str) -> dict:
    ref = ref.upper()
    request = get_request(ref)
    if not request:
        raise KhataError("Request not found")
    changed = db.execute(
        'UPDATE khata_requests SET status = \'rejected\', "resolvedAt" = %s, "updatedAt" = now() '
        "WHERE id = %s AND status = 'pending_approval'", (now_ms(), ref))
    if changed:
        events.emit("khata_rejected", "Khata request rejected", request["customerName"] or "", ref)
        messaging.send(request["phone"], "The shopkeeper did not approve this khata entry. Please speak to them.",
                       request["claimLanguage"] or "en-IN", chat_id=request["chatId"])
    elif request["status"] != "rejected":
        raise KhataError(f"Request is {request['status']}, not waiting for approval")
    return get_request(ref)
