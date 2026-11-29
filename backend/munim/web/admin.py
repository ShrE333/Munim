"""API used by the Flutter app. Contract: docs/APP_CHANGES.md."""
import hashlib
import json

from fastapi import APIRouter, Depends, Header, HTTPException
from pydantic import BaseModel

from .. import db
from ..config import settings
from ..providers import ProviderError, bolna, elevenlabs, llm, paytm, sarvam, waha
from ..services import assistant, availability, calls, events, insights, inventory, khata, payments, shop, stock
from ..util import new_id, now_ms, rupees
from .auth import require_admin

router = APIRouter(prefix="/api", dependencies=[Depends(require_admin)])


def _id_from(prefix: str, idempotency_key: str | None) -> str:
    """The same Idempotency-Key header always produces the same record id."""
    if not idempotency_key:
        return new_id(prefix)
    return f"{prefix}-{hashlib.sha256(idempotency_key.encode()).hexdigest()[:24]}"


def _found(value, what: str):
    if not value:
        raise HTTPException(404, f"{what} not found")
    return value


class ShopPatch(BaseModel):
    name: str | None = None
    type: str | None = None
    toleranceDays: int | None = None
    autoMode: bool | None = None
    autoTime: str | None = None
    openTime: str | None = None
    closeTime: str | None = None
    language: str | None = None
    phone: str | None = None


class CustomerIn(BaseModel):
    name: str
    phone: str
    language: str = "Hindi"
    consentGiven: bool = False


class CustomerPatch(BaseModel):
    name: str | None = None
    phone: str | None = None
    language: str | None = None
    consentGiven: bool | None = None


class EntryIn(BaseModel):
    amount: float
    items: str = ""
    confirmed: bool = False


class RepaymentIn(BaseModel):
    customerId: str
    amount: float
    via: str = "Cash"


class QrIn(BaseModel):
    amount: float | None = None
    customerId: str | None = None
    purpose: str = "credit"
    note: str = ""


class ApproveIn(BaseModel):
    amount: float | None = None


class ReplyIn(BaseModel):
    available: bool
    readyDate: str | int | None = None
    readyInDays: int | None = None
    readyInMinutes: int | None = None
    note: str = ""


class PaymentIn(BaseModel):
    customerId: str
    amount: float
    send: bool = True


class PaidIn(BaseModel):
    via: str = "upi"


class SoldItem(BaseModel):
    name: str
    quantity: int


class SaleIn(BaseModel):
    items: list[SoldItem] = []
    amount: float
    payerName: str = "Walk-in Customer"
    method: str = "upi"


class ItemIn(BaseModel):
    name: str
    available: bool = True
    quantity: int | None = None
    price: float | None = None
    expiryDate: str | None = None


class ItemPatch(BaseModel):
    name: str | None = None
    available: bool | None = None
    quantity: int | None = None
    price: float | None = None
    expiryDate: str | None = None


class AssistantIn(BaseModel):
    text: str
    language: str | None = None


@router.get("/status")
def status():
    """Which services have keys. Run scripts/doctor.py to test them for real."""
    return {
        "waha": waha.configured(), "bolna": bolna.configured(), "llm": llm.configured(),
        "sarvam": sarvam.configured(), "elevenlabs": elevenlabs.configured(), "paytm": paytm.configured(),
        "upi": bool(settings.upi_vpa), "allowAllNumbers": settings.allow_all_numbers,
        "allowedNumbers": len([n for n in settings.allowed_numbers.split(",") if n.strip()]),
        "publicBaseUrl": settings.public_base_url,
    }


@router.get("/diagnostics")
def diagnostics():
    """Tests the services whose keys live only on the server. Returns no secrets."""
    report: dict = {}
    if llm.configured():
        try:
            report["llm"] = {"model": llm.model_name()}
        except ProviderError as exc:
            report["llm"] = {"error": str(exc)[:300]}
    if bolna.configured():
        try:
            agent = bolna.get_agent(settings.bolna_agent_id)
            text = json.dumps(agent, ensure_ascii=False)
            report["bolna"] = {
                "agent": agent.get("agent_name"),
                "variablesInPrompt": [v for v in ("customer_name", "shop_name", "amount", "call_ref", "language",
                                                  "purpose", "message") if "{" + v + "}" in text],
                "tools": [t for t in ("send_payment_link", "record_promise") if t in text],
                "webhookSet": "/api/bolna/webhook" in text,
            }
        except ProviderError as exc:
            report["bolna"] = {"error": str(exc)[:300]}
    if paytm.configured():
        try:
            paytm.create_order(f"MUNIMCHECK{now_ms()}", 1.0, "diagnostics",
                               f"{settings.public_base_url}/api/paytm/callback")
            report["paytm"] = {"ok": True, "checkout": paytm.checkout_url("x").split("/theia")[0]}
        except ProviderError as exc:
            report["paytm"] = {"error": str(exc)[:600], "midLength": len(settings.paytm_mid),
                               "keyLength": len(settings.paytm_key), "website": settings.paytm_website}
    return report


@router.get("/shop")
def get_shop():
    return shop.get()


@router.patch("/shop")
def patch_shop(body: ShopPatch):
    return shop.update(body.model_dump(exclude_none=True))


@router.get("/dashboard")
def dashboard():
    return insights.dashboard()


@router.get("/customers")
def customers(detail: bool = False):
    return khata.ledger_book() if detail else khata.customers()


@router.get("/transactions")
def transactions(limit: int = 500):
    """Payments and sales from the shared database, newest first."""
    rows = db.query(
        'SELECT id, "payerName", "payerVpa", amount, at, method, status, rrn, "mdrFee", settled, note, source '
        'FROM txns WHERE "merchantId" = %s ORDER BY at DESC LIMIT %s',
        (settings.merchant_id, max(1, min(limit, 2000))))
    for row in rows:
        row["settled"] = bool(row["settled"])
    return rows


@router.get("/customers/{customer_id}")
def customer(customer_id: str):
    return _found(khata.get_customer(customer_id, detail=True), "Customer")


@router.post("/customers")
def create_customer(body: CustomerIn):
    return khata.create_customer(body.name, body.phone, body.language, body.consentGiven)


@router.patch("/customers/{customer_id}")
def patch_customer(customer_id: str, body: CustomerPatch):
    return khata.update_customer(customer_id, body.model_dump(exclude_none=True))


@router.post("/customers/{customer_id}/entries")
def add_entry(customer_id: str, body: EntryIn, idempotency_key: str | None = Header(None)):
    return khata.add_entry(customer_id, body.amount, body.items, body.confirmed, _id_from("E", idempotency_key))


@router.post("/entries/{entry_id}/confirm")
def confirm_entry(entry_id: str):
    khata.confirm_entry(entry_id)
    return {"ok": True}


@router.post("/repayments")
def repayment(body: RepaymentIn, idempotency_key: str | None = Header(None)):
    return khata.add_repayment(body.customerId, body.amount, body.via, _id_from("R", idempotency_key))


@router.post("/khata/qr")
def khata_qr(body: QrIn):
    return khata.create_qr(body.amount, body.customerId, body.purpose, body.note)


@router.get("/khata/requests")
def khata_requests(status: str | None = None):
    return khata.requests(status)


@router.post("/khata/requests/{ref}/approve")
def approve(ref: str, body: ApproveIn | None = None):
    return khata.approve(ref, body.amount if body else None)


@router.post("/khata/requests/{ref}/reject")
def reject(ref: str):
    return khata.reject(ref)


@router.get("/queue")
def queue():
    return calls.queue_list()


@router.post("/queue/run")
def run_queue():
    return calls.run_queue("manual")


@router.post("/customers/{customer_id}/call")
def call_customer(customer_id: str):
    return calls.call_customer(customer_id)


@router.get("/calls")
def call_list():
    return calls.recent()


@router.get("/calls/{call_id}")
def call_detail(call_id: str):
    return _found(calls.get(call_id), "Call")


@router.get("/requests")
def requests(status: str | None = None):
    return availability.requests(status)


@router.post("/requests/{request_id}/reply")
def reply(request_id: str, body: ReplyIn):
    return availability.answer(request_id, body.available, body.readyDate, body.readyInDays,
                               body.readyInMinutes, body.note)


@router.get("/inquiries")
def inquiries():
    return availability.inquiries()


@router.get("/inventory")
def inventory_list():
    return inventory.items()


@router.post("/inventory")
def inventory_save(body: ItemIn):
    return inventory.save(body.name, body.available, body.quantity, body.price, body.expiryDate)


@router.patch("/inventory/{item_id}")
def inventory_patch(item_id: str, body: ItemPatch):
    return _found(inventory.update(item_id, body.model_dump(exclude_none=True)), "Item")


@router.get("/stock-plan")
def stock_plan(days: int = 30):
    return stock.plan(max(7, min(days, 90)))


@router.get("/forecast")
def forecast():
    return insights.forecast()


@router.get("/payments")
def payment_list():
    return payments.recent()


@router.post("/payments")
def payment_create(body: PaymentIn, idempotency_key: str | None = Header(None)):
    payment = payments.create(body.customerId, body.amount, idempotency_key=idempotency_key)
    sent = payments.send_link(payment["id"]) if body.send else False
    return {**payments.get(payment["id"]), "sent": sent}


@router.post("/payments/{payment_id}/mark-paid")
def payment_paid(payment_id: str, body: PaidIn | None = None):
    """The shopkeeper confirms money received outside Paytm (UPI or cash)."""
    _found(payments.get(payment_id), "Payment")
    via = body.via if body and body.via in ("upi", "cash") else "upi"
    payments.mark_paid(payment_id, via)
    return payments.get(payment_id)


@router.post("/sales")
def sale(body: SaleIn, idempotency_key: str | None = Header(None)):
    """A counter sale. The soundbox announces it."""
    amount = khata.check_amount(body.amount)
    method = body.method if body.method in ("upi", "card", "wallet", "netbanking", "cash") else "upi"
    txn_id = _id_from("T", idempotency_key)
    with db.tx() as conn:
        created = conn.execute(
            'INSERT INTO txns (id, "merchantId", "payerName", "payerVpa", amount, at, method, status, rrn, settled, '
            'source) VALUES (%s, %s, %s, %s, %s, %s, %s, \'success\', %s, 0, \'counter\') ON CONFLICT (id) DO NOTHING',
            (txn_id, settings.merchant_id, body.payerName[:80], "", amount, now_ms(), method, txn_id)).rowcount
        if created:
            events.emit("payment_received", f"{rupees(amount)} received", body.payerName[:80], txn_id,
                        f"Payment received. {rupees(amount)}.", conn=conn)
    if created and body.items:
        stock.record_sale([(i.name, i.quantity) for i in body.items], txn_id)
    return {"id": txn_id, "amount": amount, "created": bool(created)}


@router.post("/assistant")
def chat(body: AssistantIn):
    result = assistant.handle(body.text, body.language, session="app")
    reply = result["reply"] or "I did not catch a request there. Ask me about sales, khata, stock or calls."
    return {"reply": reply, "action": result["action"], "language": result["language"]}


@router.get("/events")
def event_list(after: int = 0):
    """after=-1 returns only the newest event, to start following from now."""
    if after < 0:
        after = max(0, events.latest_id() - 1)
    return events.after(after)
