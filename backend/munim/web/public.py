"""Pages anyone may open: health, the payment page and the Paytm return address."""
import hmac
import logging
from html import escape

import httpx
from fastapi import APIRouter, HTTPException, Request
from fastapi.responses import HTMLResponse, RedirectResponse, StreamingResponse
from pydantic import BaseModel

from ..config import settings
from ..providers import ProviderError, paytm
from ..services import calls, inventory, khata, payments, screen, shop
from ..util import rupees

router = APIRouter()
log = logging.getLogger("munim.pay")


@router.get("/api/recordings/{call_id}")
def recording(call_id: str, request: Request, t: str = ""):
    """Streams a call recording. The signed token in the address is what allows it."""
    source = calls.recording_source(call_id)
    if not hmac.compare_digest(t.encode(), calls.recording_token(call_id).encode()) or not source \
            or not source.startswith("https://"):
        raise HTTPException(404, "Recording not found")
    wanted = {"Range": request.headers["range"]} if "range" in request.headers else {}
    client = httpx.Client(timeout=30, follow_redirects=True)
    try:
        upstream = client.send(client.build_request("GET", source, headers=wanted), stream=True)
    except httpx.HTTPError as exc:
        client.close()
        raise HTTPException(502, "The recording could not be fetched") from exc
    if upstream.status_code >= 400:
        upstream.close()
        client.close()
        raise HTTPException(502, "The recording is no longer available")

    def stream():
        try:
            yield from upstream.iter_bytes(32_768)
        finally:
            upstream.close()
            client.close()

    headers = {k: upstream.headers[k] for k in ("content-length", "content-range", "accept-ranges")
               if k in upstream.headers}
    return StreamingResponse(stream(), status_code=upstream.status_code, headers=headers,
                             media_type=upstream.headers.get("content-type", "audio/mpeg"))


@router.get("/api/health")
def health():
    return {"status": "ok"}


def _page(body: str) -> HTMLResponse:
    return HTMLResponse(f"""<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><meta name="referrer" content="no-referrer">
<title>Pay</title><style>
body{{font-family:system-ui,sans-serif;background:#eef3fb;color:#06245c;margin:0;padding:24px;display:flex;justify-content:center}}
main{{background:#fff;border-radius:16px;padding:28px;max-width:360px;width:100%;text-align:center;box-shadow:0 6px 24px #0002}}
h1{{font-size:2.4rem;margin:.3em 0}}p{{margin:.5em 0}}img{{width:220px;max-width:100%}}
button,a.button{{display:block;width:100%;box-sizing:border-box;margin:10px 0;padding:14px;border:0;border-radius:10px;
background:#00baf2;color:#fff;font-size:1rem;text-decoration:none;cursor:pointer}}
a.button{{background:#06245c}}input{{width:100%;box-sizing:border-box;padding:13px;border:1px solid #bcc7dd;border-radius:10px;font-size:1rem;text-align:center}}button.demo{{background:#fff;color:#8a5a00;border:2px dashed #d99a00}}small{{color:#667}}
</style></head><body><main>{body}</main></body></html>""", headers={"Cache-Control": "no-store"})


def _payment(payment_id: str) -> dict:
    payment = payments.get(payment_id)
    if not payment:
        raise HTTPException(404, "Payment not found")
    return payment


@router.get("/pay/{payment_id}", response_class=HTMLResponse)
def pay_page(payment_id: str, error: str = ""):
    payment = _payment(payment_id)
    name = shop.get()["name"]
    head = f"<p>{escape(name)}</p><h1>{rupees(payment['amount'])}</h1>"
    if payment["status"] == "paid":
        via = " (demo confirmation, no money moved)" if payment["provider"] == "demo" else ""
        return _page(head + f"<p>✅ Paid{via}. Thank you!</p>")
    parts = [head, f"<p>Khata payment for {escape(payment['customerName'] or 'customer')}</p>"]
    if error == "ref":
        parts.append("<p>That reference number was not accepted. Check it and try again.</p>")
    elif error:
        parts.append("<p>Paytm could not start the payment. Please try another option.</p>")
    if paytm.configured():
        parts.append(f'<form method="post" action="/pay/{escape(payment_id)}/paytm">'
                     "<button>Pay with Paytm (test mode)</button></form>")
    uri = payments.upi_uri(name, payment["amount"], payment_id)
    if payment["status"] == "claimed":
        parts.append("<p>⏳ Thank you. The shop is checking your payment.</p>")
    if uri:
        parts.append(f'<a class="button" href="{escape(uri)}">Pay with any UPI app</a>'
                     f'<img alt="UPI QR" src="{screen.qr_image(uri)}">'
                     f'<form method="post" action="/pay/{escape(payment_id)}/claim">'
                     "<p><b>Paid already?</b> Enter the 12 digit UPI reference number.</p>"
                     '<input name="utr" inputmode="numeric" pattern="[0-9 ]{12,16}" required placeholder="UPI reference (UTR)">'
                     "<button>I have paid</button></form>"
                     "<small>The shopkeeper checks it and confirms.</small>")
    if settings.payment_demo_confirm:
        parts.append(f'<form method="post" action="/pay/{escape(payment_id)}/demo">'
                     '<button class="demo">DEMO: mark as paid (no real money)</button></form>')
    if len(parts) == 2:
        parts.append("<p>Please pay at the shop.</p>")
    return _page("".join(parts))


@router.post("/pay/{payment_id}/paytm", response_class=HTMLResponse)
def pay_with_paytm(payment_id: str):
    payment = _payment(payment_id)
    if payment["status"] == "paid" or not paytm.configured():
        return RedirectResponse(f"/pay/{payment_id}", 303)
    try:
        form = payments.start_paytm(payment)
    except ProviderError as exc:
        log.warning("could not start a Paytm payment: %s", exc)
        return RedirectResponse(f"/pay/{payment_id}?error=1", 303)
    fields = "".join(f'<input type="hidden" name="{k}" value="{escape(form[k])}">'
                     for k in ("mid", "orderId", "txnToken"))
    return _page(f'<p>Opening Paytm…</p><form name="paytm" method="post" action="{escape(form["url"])}">{fields}'
                 "<noscript><button>Continue</button></noscript></form><script>document.paytm.submit()</script>")


@router.post("/pay/{payment_id}/claim")
async def pay_claim(payment_id: str, request: Request):
    from starlette.concurrency import run_in_threadpool

    form = await request.form()
    await run_in_threadpool(_payment, payment_id)
    try:
        await run_in_threadpool(payments.claim, payment_id, str(form.get("utr") or ""))
    except khata.KhataError:
        return RedirectResponse(f"/pay/{payment_id}?error=ref", 303)
    return RedirectResponse(f"/pay/{payment_id}", 303)


@router.post("/pay/{payment_id}/demo")
def pay_demo(payment_id: str):
    if not settings.payment_demo_confirm:
        raise HTTPException(404, "Not found")
    _payment(payment_id)
    payments.mark_paid(payment_id, "demo")
    return RedirectResponse(f"/pay/{payment_id}", 303)


@router.post("/api/paytm/callback")
async def paytm_callback(request: Request):
    from starlette.concurrency import run_in_threadpool

    form = await request.form()
    order_id = str(form.get("ORDERID") or "")
    # The posted fields are not trusted: the order status is fetched from Paytm.
    payment_id = await run_in_threadpool(payments.verify_paytm_order, order_id) if paytm.configured() else None
    if not payment_id:
        return _page("<p>We could not find this payment.</p>")
    return RedirectResponse(f"/pay/{payment_id}", 303)


class ChatIn(BaseModel):
    query: str
    pending: str | None = None


@router.post("/api/chat")
def legacy_chat(body: ChatIn):
    """Read-only stock check for the original web page in frontend/."""
    query = body.query.strip()[:200]
    if not query:
        raise HTTPException(400, "Please enter a medicine name or question.")
    text = f"{body.pending} {query}" if body.pending else query
    matches = inventory.lookup(text) or inventory.lookup(query)
    base = {"needs_strength": False, "medicine": None, "availability": "UNKNOWN", "inquiry_id": None}
    if len(matches) > 1:
        return {**base, "needs_strength": True, "base_query": text,
                "reply": "What strength (mg) do you need? Available options: "
                         + ", ".join(m["name"] for m in matches)}
    if not matches:
        return {**base, "reply": "I couldn't verify this medicine in our stock. Please ask the shop staff."}
    item, available = matches[0], inventory.in_stock(matches[0])
    return {**base, "medicine": {"medicine_name": item["name"], "available": available},
            "availability": "AVAILABLE" if available else "UNAVAILABLE",
            "reply": f"{item['name']} is listed as {'available' if available else 'unavailable'}."}
