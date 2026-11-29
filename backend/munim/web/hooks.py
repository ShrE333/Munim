"""Webhooks from WAHA and Bolna, and the tools Bolna uses during a call."""
import json
import logging

from fastapi import APIRouter, BackgroundTasks, Depends, Header, HTTPException, Query, Request
from starlette.concurrency import run_in_threadpool

from ..services import calls, inbound
from ..util import pretty_date
from .auth import require_webhook, valid_hmac

router = APIRouter(prefix="/api")
log = logging.getLogger("munim.hooks")


def _safe_process(event: dict) -> None:
    try:
        log.info("whatsapp message: %s", inbound.process(event))
    except Exception:
        log.exception("could not handle a WhatsApp message")


@router.post("/waha/webhook")
async def waha_webhook(request: Request, background: BackgroundTasks,
                       x_webhook_hmac: str | None = Header(None), x_webhook_secret: str | None = Header(None),
                       key: str | None = Query(None)):
    body = await request.body()
    if not valid_hmac(body, x_webhook_hmac):
        require_webhook(request, x_webhook_secret, None, key)
    try:
        event = json.loads(body)
    except json.JSONDecodeError as exc:
        raise HTTPException(400, "Not JSON") from exc
    # Answer WAHA at once; translation and the model can take a few seconds.
    background.add_task(_safe_process, event)
    return {"ok": True}


async def _params(request: Request) -> dict:
    values = dict(request.query_params)
    try:
        body = await request.json()
        if isinstance(body, dict):
            values.update(body)
    except (json.JSONDecodeError, UnicodeDecodeError):
        pass
    values.pop("key", None)
    return values


@router.post("/bolna/webhook", dependencies=[Depends(require_webhook)])
async def bolna_webhook(request: Request):
    data = await _params(request)
    # Matched strictly by execution id, so one call's result can never land on another.
    call = await run_in_threadpool(calls.by_execution, str(data.get("id") or ""))
    if not call:
        return {"ok": True, "matched": False}
    await run_in_threadpool(calls.apply_execution, call["id"], data)
    return {"ok": True, "matched": True}


def _tool_call(values: dict) -> dict:
    ref = str(values.get("call_ref") or "")
    call = calls.resolve(ref if "{" not in ref and "%" not in ref else None,
                         values.get("execution_id"), values.get("phone"))
    if not call:
        raise calls.CallError("No matching call found")
    return call


@router.api_route("/bolna/tools/send-payment-link", methods=["GET", "POST"], dependencies=[Depends(require_webhook)])
async def tool_payment_link(request: Request):
    values = await _params(request)

    def work():
        return calls.send_payment_link_during_call(_tool_call(values))

    # Errors go back as text, so the agent can tell the customer instead of going silent.
    try:
        return {"success": True, "message": await run_in_threadpool(work)}
    except ValueError as exc:
        return {"success": False, "message": str(exc)}


@router.api_route("/bolna/tools/record-promise", methods=["GET", "POST"], dependencies=[Depends(require_webhook)])
async def tool_record_promise(request: Request):
    values = await _params(request)

    def work():
        return calls.record_promise(_tool_call(values)["id"], values.get("promise_date"))

    try:
        promise = await run_in_threadpool(work)
        return {"success": True, "message": f"Noted. Payment expected on {pretty_date(promise)}."}
    except ValueError as exc:
        return {"success": False, "message": str(exc)}
