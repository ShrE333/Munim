"""Payment links and money received. Every path records a payment at most once."""
import base64
import hashlib
import hmac
import logging
import secrets
from urllib.parse import quote

from psycopg.errors import UniqueViolation

from .. import db
from ..config import settings
from ..providers import ProviderError, paytm
from ..util import language_code, now_ms, rupees
from . import events, khata, messaging, shop

log = logging.getLogger("munim.payments")


def link(payment_id: str) -> str:
    return f"{settings.public_base_url}/pay/{payment_id}"


def get(payment_id: str) -> dict | None:
    row = db.one('SELECT * FROM munim_payments WHERE id = %s AND "merchantId" = %s',
                 (payment_id, settings.merchant_id))
    if row:
        row.pop("merchantId")
        row["link"] = link(row["id"])
    return row


def recent() -> list[dict]:
    rows = db.query('SELECT id FROM munim_payments WHERE "merchantId" = %s ORDER BY "createdAt" DESC LIMIT 100',
                    (settings.merchant_id,))
    return [get(r["id"]) for r in rows]


def id_for(idempotency_key: str) -> str:
    """The same key always gives the same id, which stays unguessable without the server secret."""
    digest = hmac.new((settings.webhook_secret or settings.admin_api_key).encode(), idempotency_key.encode(),
                      hashlib.sha256).digest()
    return base64.urlsafe_b64encode(digest[:16]).decode().rstrip("=")


def create(customer_id: str, amount, call_id: str | None = None, khata_ref: str | None = None,
           idempotency_key: str | None = None) -> dict:
    """One payment per call, per repay QR or per idempotency key, however often it is requested."""
    customer = khata.get_customer(customer_id)
    if not customer:
        raise khata.KhataError("Customer not found")
    value = khata.check_amount(amount)
    if khata_ref:
        existing = db.one('SELECT id FROM munim_payments WHERE "khataRef" = %s', (khata_ref,))
        if existing:
            return get(existing["id"])
    # Long random id: the pay page is public, so the id is what protects it.
    payment_id = id_for(idempotency_key) if idempotency_key else secrets.token_urlsafe(16)
    db.execute(
        'INSERT INTO munim_payments (id, "merchantId", "customerId", "customerName", amount, "callId", "khataRef", '
        '"createdAt") VALUES (%s, %s, %s, %s, %s, %s, %s, %s) '
        'ON CONFLICT DO NOTHING',
        (payment_id, settings.merchant_id, customer_id, customer["name"], value, call_id, khata_ref, now_ms()))
    if call_id:
        payment_id = db.one('SELECT id FROM munim_payments WHERE "callId" = %s', (call_id,))["id"]
    return get(payment_id)


def send_link(payment_id: str, chat_id: str | None = None) -> bool:
    """Sends the link once. A failed send can be retried."""
    payment = get(payment_id)
    if not payment or payment["status"] == "paid":
        return False
    claimed = db.execute('UPDATE munim_payments SET "linkSentAt" = %s WHERE id = %s AND "linkSentAt" IS NULL',
                         (now_ms(), payment_id))
    if not claimed:
        return True
    customer = khata.get_customer(payment["customerId"])
    sent = messaging.send(
        customer["phone"],
        f"{shop.get()['name']}: please pay {rupees(payment['amount'])} for your khata using this link.",
        language_code(customer["language"]), link=link(payment_id), chat_id=chat_id)
    if sent:
        events.emit("link_sent", f"Payment link sent to {customer['name']}", rupees(payment["amount"]), payment_id)
    else:
        db.execute('UPDATE munim_payments SET "linkSentAt" = NULL WHERE id = %s', (payment_id,))
        events.emit("link_failed", f"Could not send the payment link to {customer['name']}",
                    "Check WAHA and ALLOWED_NUMBERS", payment_id,
                    f"I could not send the payment link to {customer['name']}.")
    return sent


def claim(payment_id: str, utr: str) -> str:
    """The customer says they paid. Nothing is recorded as received until the shopkeeper confirms.

    Returns 'claimed', 'repeat' or 'paid'.
    """
    utr = "".join(str(utr).split())
    if not (len(utr) == 12 and utr.isdigit()):
        raise khata.KhataError("Enter the 12 digit UPI reference number from your payment app")
    payment = get(payment_id)
    if not payment:
        raise khata.KhataError("Payment not found")
    if payment["status"] == "paid":
        return "paid"
    earlier = db.one('SELECT utr FROM munim_payment_claims WHERE "paymentId" = %s', (payment_id,))
    if earlier and earlier["utr"] == utr:
        return "repeat"
    try:
        db.execute(
            'INSERT INTO munim_payment_claims ("paymentId", "merchantId", utr, "claimedAt") VALUES (%s, %s, %s, %s) '
            'ON CONFLICT ("paymentId") DO UPDATE SET utr = excluded.utr, "claimedAt" = excluded."claimedAt"',
            (payment_id, settings.merchant_id, utr, now_ms()))
    except UniqueViolation as exc:
        raise khata.KhataError("This reference number was already used") from exc
    db.execute("UPDATE munim_payments SET status = 'claimed' WHERE id = %s AND status = 'created'", (payment_id,))
    name, amount = payment["customerName"] or "A customer", rupees(payment["amount"])
    events.emit(
        "payment_claimed", f"{name} says they paid {amount}", f"UPI reference ending {utr[-4:]}. Check and confirm.",
        payment_id, f"{name} says they paid {amount}. Please check your payment app, then say "
        f"{name.split()[0]} has paid.")
    messaging.notify_owner(f"{name} says they paid {amount}, UPI reference {utr}. Check and mark it received.")
    return "claimed"


def open_for_customer(customer_id: str) -> dict | None:
    row = db.one(
        'SELECT id FROM munim_payments WHERE "merchantId" = %s AND "customerId" = %s AND status <> \'paid\' '
        'ORDER BY "createdAt" DESC LIMIT 1', (settings.merchant_id, customer_id))
    return get(row["id"]) if row else None


def mark_paid(payment_id: str, provider: str, txn_ref: str = "") -> bool:
    """Returns True only the first time, so repeated callbacks change nothing."""
    if not txn_ref:
        claimed = db.one('SELECT utr FROM munim_payment_claims WHERE "paymentId" = %s', (payment_id,))
        txn_ref = claimed["utr"] if claimed else ""
    with db.tx() as conn:
        payment = conn.execute(
            'UPDATE munim_payments SET status = \'paid\', provider = %s, "txnRef" = %s, "paidAt" = %s '
            'WHERE id = %s AND "merchantId" = %s AND status <> \'paid\' RETURNING *',
            (provider, txn_ref, now_ms(), payment_id, settings.merchant_id)).fetchone()
        if not payment:
            return False
        amount, name = payment["amount"], payment["customerName"] or "Customer"
        khata.insert_repayment(conn, f"R-{payment_id}", payment["customerId"], amount, provider)
        conn.execute(
            'INSERT INTO txns (id, "merchantId", "payerName", "payerVpa", amount, at, method, status, rrn, settled, '
            'note, "orderId", source) VALUES (%s, %s, %s, %s, %s, %s, %s, \'success\', %s, 0, %s, %s, \'khata\') '
            "ON CONFLICT (id) DO NOTHING",
            (f"T-{payment_id}", settings.merchant_id, name, "", amount, now_ms(),
             "cash" if provider == "cash" else "upi", txn_ref or payment_id, "Khata repayment", payment_id))
        if payment["khataRef"]:
            conn.execute(
                'UPDATE khata_requests SET status = \'paid\', "resolvedAt" = %s, "resolvedAmount" = %s WHERE id = %s',
                (now_ms(), amount, payment["khataRef"]))
        label = " (demo)" if provider == "demo" else ""
        events.emit("payment_received", f"{rupees(amount)} received from {name}{label}", f"Via {provider}",
                    payment_id, f"Payment received. {rupees(amount)} from {name}.", conn=conn)
    khata.refresh_state(payment["customerId"])
    customer = khata.get_customer(payment["customerId"])
    messaging.send(customer["phone"],
                   f"Payment of {rupees(amount)} received. Remaining due: {rupees(customer['outstanding'])}. Thank you.",
                   language_code(customer["language"]))
    return True


def upi_uri(payee_name: str, amount: float | None = None, ref: str = "") -> str | None:
    if not settings.upi_vpa:
        return None
    uri = f"upi://pay?pa={quote(settings.upi_vpa)}&pn={quote(payee_name)}&cu=INR"
    if amount:
        uri += f"&am={amount:.2f}"
    if ref:
        uri += f"&tr={quote(ref[:35])}"
    return uri


def start_paytm(payment: dict) -> dict:
    """Creates a fresh Paytm order for this payment and returns the checkout form values."""
    order_id = f"MUNIM{now_ms()}{secrets.randbelow(1000):03d}"
    token = paytm.create_order(order_id, payment["amount"], payment["customerId"],
                               f"{settings.public_base_url}/api/paytm/callback")
    db.execute('INSERT INTO munim_orders ("orderId", "paymentId", "createdAt") VALUES (%s, %s, %s)',
               (order_id, payment["id"], now_ms()))
    return {"url": paytm.checkout_url(order_id), "mid": settings.paytm_mid, "orderId": order_id, "txnToken": token}


def verify_paytm_order(order_id: str) -> str | None:
    """Asks Paytm directly; the browser callback is never trusted. Returns the payment id."""
    order = db.one('SELECT "paymentId" FROM munim_orders WHERE "orderId" = %s', (order_id,))
    if not order:
        return None
    payment = get(order["paymentId"])
    try:
        status = paytm.order_status(order_id)
    except ProviderError as exc:
        log.warning("Paytm status check failed: %s", exc)
        return payment["id"] if payment else None
    result = (status.get("resultInfo") or {}).get("resultStatus")
    try:
        amount = float(status.get("txnAmount") or 0)
    except ValueError:
        amount = 0
    if payment and result == "TXN_SUCCESS" and abs(amount - payment["amount"]) < 0.01 \
            and status.get("orderId") == order_id:
        mark_paid(payment["id"], "paytm", status.get("txnId") or order_id)
    return payment["id"] if payment else None


def pending_orders() -> list[str]:
    """Paytm orders from the last 30 minutes whose payment is still open."""
    rows = db.query(
        'SELECT o."orderId" FROM munim_orders o JOIN munim_payments p ON p.id = o."paymentId" '
        'WHERE p."merchantId" = %s AND p.status <> \'paid\' AND o."createdAt" > %s ORDER BY o."createdAt" DESC LIMIT 5',
        (settings.merchant_id, now_ms() - 30 * 60_000))
    return [r["orderId"] for r in rows]
