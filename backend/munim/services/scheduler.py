"""Background work: placing calls, reminders, automatic mode and payment checks.

Run a single backend instance.
"""
import logging
import threading
import time

from .. import db
from ..config import settings
from ..providers import paytm
from ..util import now_ist
from . import availability, calls, payments, shop

log = logging.getLogger("munim.scheduler")
TICK_SECONDS = 4


def auto_run_if_due() -> bool:
    """Runs the queue once a day, after autoTime, when automatic mode is on."""
    info = shop.get()
    now = now_ist()
    if not info["autoMode"] or now.strftime("%H:%M") < info["autoTime"] or not calls.in_call_window():
        return False
    today = now.date().isoformat()
    claimed = db.execute(
        'UPDATE munim_shop SET "lastAutoRunDay" = %s WHERE "merchantId" = %s '
        'AND "lastAutoRunDay" IS DISTINCT FROM %s', (today, settings.merchant_id, today))
    if claimed:
        calls.run_queue("auto")
    return bool(claimed)


def _check_paytm() -> None:
    if paytm.configured():
        for order_id in payments.pending_orders():
            payments.verify_paytm_order(order_id)


_JOBS = (  # (seconds between runs, job)
    (TICK_SECONDS, calls.worker_tick),
    (30, availability.send_due_reminders),
    (30, auto_run_if_due),
    (25, _check_paytm),
)


def start() -> threading.Event:
    stop = threading.Event()

    def loop() -> None:
        last = [0.0] * len(_JOBS)
        while not stop.wait(TICK_SECONDS):
            for index, (every, job) in enumerate(_JOBS):
                if time.monotonic() - last[index] >= every:
                    last[index] = time.monotonic()
                    try:
                        job()
                    except Exception:  # one failed job must not stop the others
                        log.exception("scheduled job %s failed", job.__name__)

    threading.Thread(target=loop, name="munim-scheduler", daemon=True).start()
    return stop
