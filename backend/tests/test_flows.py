"""End to end behaviour of the main flows."""
import hashlib
import hmac
import json
from datetime import date, timedelta
from itertools import count

from conftest import CUSTOMER, CUSTOMER_2, STRANGER

_ids = count(1)


def whatsapp(client, body, phone=CUSTOMER, message_id=None):
    event = {"event": "message", "payload": {"id": message_id or f"wa-{next(_ids)}", "from": f"{phone}@c.us",
                                             "fromMe": False, "body": body, "_data": {"notifyName": "Asha"}}}
    raw = json.dumps(event).encode()
    signature = hmac.new(b"hook-secret", raw, hashlib.sha512).hexdigest()
    response = client.post("/api/waha/webhook", content=raw, headers={"X-Webhook-Hmac": signature})
    assert response.status_code == 200, response.text


def add_debtor(client, admin, name="Ramesh Patil", phone=CUSTOMER, amount=500):
    customer = client.post("/api/customers", headers=admin,
                           json={"name": name, "phone": phone, "consentGiven": True}).json()
    client.post(f"/api/customers/{customer['id']}/entries", headers=admin,
                json={"amount": amount, "confirmed": True})
    client.patch("/api/shop", headers=admin, json={"toleranceDays": 0})
    return customer["id"]


def say(client, admin, text):
    response = client.post("/api/assistant", headers=admin, json={"text": text})
    assert response.status_code == 200, response.text
    return response.json()


def tick(client):
    from munim import db
    from munim.services import calls

    db.execute('UPDATE munim_calls SET "checkedAt" = 0')
    calls.worker_tick()


def test_private_routes_need_a_key(client, box):
    assert client.get("/api/health").json() == {"status": "ok"}
    assert client.get("/api/customers").status_code == 401
    assert client.get("/api/customers", headers=box).status_code == 401
    assert client.get("/api/box/screen").status_code == 401
    assert client.post("/api/waha/webhook", json={}).status_code == 401
    assert client.post("/api/bolna/webhook?key=wrong", json={}).status_code == 401


def test_khata_needs_approval_and_is_recorded_once(client, admin, fakes):
    qr = client.post("/api/khata/qr", headers=admin, json={"amount": 100}).json()
    assert qr["qrText"].startswith("https://wa.me/919111111111?text=KHATA%20K")

    whatsapp(client, f"KHATA {qr['ref']}", message_id="same")
    whatsapp(client, f"KHATA {qr['ref']}", message_id="same")  # WAHA retry
    assert len(fakes.sent) == 1 and "approval" in fakes.sent[0][1]
    assert client.get("/api/customers", headers=admin).json() == []  # nothing before approval

    pending = client.get("/api/khata/requests?status=pending_approval", headers=admin).json()
    assert [(p["ref"], p["amount"], p["phone"]) for p in pending] == [(qr["ref"], 100.0, CUSTOMER)]

    for _ in range(2):
        approved = client.post(f"/api/khata/requests/{qr['ref']}/approve", headers=admin)
        assert approved.json()["status"] == "approved"
    [customer] = client.get("/api/customers", headers=admin).json()
    assert customer["outstanding"] == 100 and customer["consentGiven"] is True
    assert sum("Approved" in text for _, text in fakes.sent) == 1
    assert client.post(f"/api/khata/requests/{qr['ref']}/reject", headers=admin).status_code == 400


def test_used_code_and_open_amount(client, admin, fakes):
    qr = client.post("/api/khata/qr", headers=admin, json={}).json()
    whatsapp(client, f"KHATA {qr['ref']}")
    assert "How much" in fakes.sent[-1][1]
    whatsapp(client, "250")
    assert "250" in fakes.sent[-1][1]
    whatsapp(client, f"KHATA {qr['ref']}", phone=CUSTOMER_2)
    assert "no longer valid" in fakes.sent[-1][1]
    whatsapp(client, "KHATA 80", phone=CUSTOMER_2)
    pending = client.get("/api/khata/requests?status=pending_approval", headers=admin).json()
    assert sorted(p["amount"] for p in pending) == [80, 250]
    whatsapp(client, "KHATA 999999999", phone=CUSTOMER_2)
    assert "between" in fakes.sent[-1][1]


def test_strangers_are_ignored_and_not_stored(client, admin, fakes):
    from munim import db

    whatsapp(client, "KHATA 100", phone=STRANGER)
    whatsapp(client, "do you have rice", phone=STRANGER)
    assert fakes.sent == []
    assert db.query("SELECT * FROM munim_messages") == []


def test_personal_chat_stays_silent(client, fakes):
    whatsapp(client, "see you at dinner tonight")
    assert fakes.sent == []


def test_medical_availability_then_arrival_reminder(client, admin, fakes):
    from munim import db
    from munim.services import availability

    client.patch("/api/shop", headers=admin, json={"type": "medical"})
    client.post("/api/inventory", headers=admin, json={"name": "Zyncet 10 mg Tablet", "quantity": 20})
    whatsapp(client, "Is Zyncet 10mg available?")
    assert "Yes, Zyncet 10 mg Tablet is available" in fakes.sent[-1][1] and "09:00" in fakes.sent[-1][1]

    whatsapp(client, "do you have Rarimed 5 mg?")
    assert "check" in fakes.sent[-1][1].lower()
    [request] = client.get("/api/requests?status=open", headers=admin).json()
    answered = client.post(f"/api/requests/{request['id']}/reply", headers=admin,
                           json={"available": True, "readyInDays": 2}).json()
    assert answered["status"] == "scheduled" and answered["customerInformed"]
    assert "ready for you on" in fakes.sent[-1][1]
    assert client.post(f"/api/requests/{request['id']}/reply", headers=admin,
                       json={"available": False}).status_code == 400

    assert availability.send_due_reminders() == 0
    db.execute('UPDATE munim_requests SET "readyDate" = 1')
    assert availability.send_due_reminders() == 1
    assert availability.send_due_reminders() == 0
    assert "Reminder" in fakes.sent[-1][1]
    tick(client)
    assert fakes.placed[-1][1]["purpose"] == "restock_reminder"


def test_kirana_asks_owner_and_reuses_todays_answer(client, admin, fakes):
    whatsapp(client, "is urad dal 100g available?")
    [request] = client.get("/api/requests?status=open", headers=admin).json()
    assert "urad dal" in request["item"]
    reply = say(client, admin, "yes urad dal is available")
    assert reply["action"] == "answer_request", reply
    assert "Yes," in fakes.sent[-1][1]
    whatsapp(client, "do you have urad dal 100 g", phone=CUSTOMER_2)
    assert fakes.sent[-1][0].startswith(CUSTOMER_2) and "Yes," in fakes.sent[-1][1]
    assert client.get("/api/requests?status=open", headers=admin).json() == []


def test_queue_call_link_promise_and_payment(client, admin, fakes):
    customer_id = add_debtor(client, admin)
    [item] = client.get("/api/queue", headers=admin).json()
    assert item["canContact"] and item["amount"] == 500

    assert len(client.post("/api/queue/run", headers=admin).json()["queued"]) == 1
    assert client.post("/api/queue/run", headers=admin).json()["queued"] == []  # no double dial
    tick(client)
    assert [p for p, _ in fakes.placed] == [CUSTOMER]
    call_ref = fakes.placed[0][1]["call_ref"]

    for _ in range(2):
        result = client.post("/api/bolna/tools/send-payment-link", headers={"Authorization": "Bearer hook-secret"},
                             json={"call_ref": call_ref}).json()
        assert result["success"], result
    assert sum("/pay/" in text for _, text in fakes.sent) == 1

    promise = (date.today() + timedelta(days=3)).isoformat()
    assert client.post("/api/bolna/tools/record-promise?key=hook-secret",
                       json={"call_ref": call_ref, "promise_date": promise}).json()["success"]
    assert not client.post("/api/bolna/tools/record-promise?key=hook-secret",
                           json={"call_ref": call_ref, "promise_date": "2020-01-01"}).json()["success"]

    done = {"id": "exec-1", "status": "completed", "conversation_duration": 42, "transcript": "assistant: hi",
            "summary": "Will pay soon", "telephony_data": {"recording_url": "https://rec/1.mp3"}}
    for _ in range(2):
        assert client.post("/api/bolna/webhook?key=hook-secret", json=done).json()["matched"]
    assert client.post("/api/bolna/webhook?key=hook-secret", json={**done, "id": "other"}).json()["matched"] is False
    call = client.get(f"/api/calls/{call_ref}", headers=admin).json()
    assert call["status"] == "completed" and call["recordingUrl"] and call["promiseDate"]
    events = client.get("/api/events", headers=admin).json()
    assert [e["type"] for e in events].count("call_completed") == 1
    assert "Promised" in client.get("/api/queue", headers=admin).json()[0]["reason"]

    payment_id = call["paymentLink"].rsplit("/", 1)[1]
    assert "500" in client.get(f"/pay/{payment_id}").text
    for _ in range(2):
        client.post(f"/pay/{payment_id}/demo")
    detail = client.get(f"/api/customers/{customer_id}", headers=admin).json()
    assert detail["outstanding"] == 0 and len(detail["repayments"]) == 1 and detail["state"] == "cleared"
    assert client.get("/api/dashboard", headers=admin).json()["todayCollected"] == 500


def test_calls_go_one_at_a_time(client, admin, fakes):
    add_debtor(client, admin)
    add_debtor(client, admin, "Sunita Deshmukh", CUSTOMER_2, 300)
    reply = say(client, admin, "Munim, please execute the queue")
    assert reply["action"] == "queue_run" and "2 customers" in reply["reply"]
    tick(client)
    tick(client)
    assert len(fakes.placed) == 1
    fakes.executions["exec-1"] = {"id": "exec-1", "status": "no-answer"}
    tick(client)
    assert len(fakes.placed) == 2


def test_calls_are_blocked_without_permission(client, admin, fakes):
    stranger = add_debtor(client, admin, "Unknown Person", STRANGER)
    [item] = client.get("/api/queue", headers=admin).json()
    assert not item["canContact"] and "ALLOWED" in item["reason"]
    assert client.post(f"/api/customers/{stranger}/call", headers=admin).status_code == 400
    assert fakes.placed == []


def test_failed_provider_marks_the_call_failed(client, admin, monkeypatch):
    from munim.providers import ProviderError, bolna

    add_debtor(client, admin)
    monkeypatch.setattr(bolna, "place_call", lambda *a: (_ for _ in ()).throw(ProviderError("Bolna HTTP 402")))
    client.post("/api/queue/run", headers=admin)
    tick(client)
    [call] = client.get("/api/calls", headers=admin).json()
    assert call["status"] == "failed" and "402" in call["error"]


def test_voice_commands(client, admin, box, fakes):
    reply = say(client, admin, "Munim show 100 rupees khata QR code")
    assert reply["action"] == "khata_qr"
    screen = client.get("/api/box/screen", headers=box).json()["screen"]
    assert screen["amount"] == "₹100" and screen["qrImage"].startswith("data:image/png")
    whatsapp(client, f"KHATA {screen['ref']}")
    assert say(client, admin, "approve the khata")["action"] == "approve_khata"
    assert client.get("/api/customers", headers=admin).json()[0]["outstanding"] == 100

    client.post("/api/sales", headers=admin, json={"amount": 240})
    sales = say(client, admin, "how much business today")
    assert sales["action"] == "sales_today" and "240" in sales["reply"]
    assert say(client, admin, "aaj ka dhanda kitna hua")["action"] == "sales_today"
    assert "240" in say(client, admin, "what was the last payment")["reply"]
    assert say(client, admin, "how much do customers owe")["action"] == "dues"
    assert say(client, admin, "predict next month")["action"] == "forecast"
    assert say(client, admin, "what do we need to restock")["action"] == "restock"
    assert say(client, admin, "turn on automatic mode")["action"] == "auto_on"
    assert client.get("/api/shop", headers=admin).json()["autoMode"] is True
    assert say(client, admin, "call Nobody")["action"] == "call_customer"
    assert say(client, admin, "clear the screen")["action"] == "clear_screen"
    assert say(client, admin, "Munim")["action"] == "wake"


def test_keyword_mode_never_acts_on_a_negation_or_question():
    from munim.services import assistant

    assert assistant.rules("do not run the queue")["intent"] == "chat"
    assert assistant.rules("don't call Ramesh")["intent"] != "call_customer"
    assert assistant.rules("do not approve it")["intent"] == "chat"
    assert assistant.rules("start calling Ramesh")["intent"] == "call_customer"
    assert assistant.rules("please execute the queue")["intent"] == "queue_run"
    assert assistant.rules("start calling")["intent"] == "queue_run"
    assert assistant.rules("call Ramesh Patil")["name"] == "ramesh patil"


def test_box_events_and_text_command(client, admin, box):
    start = client.get("/api/box/events", headers=box).json()["last"]
    client.post("/api/sales", headers={**admin, "Idempotency-Key": "k1"}, json={"amount": 60})
    client.post("/api/sales", headers={**admin, "Idempotency-Key": "k1"}, json={"amount": 60})
    found = client.get(f"/api/box/events?after={start}", headers=box).json()
    assert len(found["events"]) == 1 and "60" in found["events"][0]["speak"]
    reply = client.post("/api/box/command-text", headers=box, json={"text": "today sales"}).json()
    assert reply["action"] == "sales_today" and reply["audio"] is None


def test_repayment_idempotency_key(client, admin):
    customer_id = add_debtor(client, admin)
    for _ in range(3):
        client.post("/api/repayments", headers={**admin, "Idempotency-Key": "pay-1"},
                    json={"customerId": customer_id, "amount": 200})
    assert client.get(f"/api/customers/{customer_id}", headers=admin).json()["outstanding"] == 300


def test_automatic_mode_runs_once_a_day(client, admin, fakes):
    from munim.services import scheduler

    add_debtor(client, admin)
    assert scheduler.auto_run_if_due() is False
    client.patch("/api/shop", headers=admin, json={"autoMode": True, "autoTime": "00:00"})
    assert scheduler.auto_run_if_due() is True
    assert scheduler.auto_run_if_due() is False
    assert len(client.get("/api/calls", headers=admin).json()) == 1


def test_paytm_is_verified_with_paytm(client, admin, monkeypatch):
    from munim.config import settings
    from munim.providers import paytm

    monkeypatch.setattr(settings, "paytm_mid", "MID")
    monkeypatch.setattr(settings, "paytm_key", "0123456789abcdef")
    signature = paytm.sign('{"a":1}', settings.paytm_key)
    assert paytm.verify('{"a":1}', settings.paytm_key, signature)
    assert not paytm.verify('{"a":2}', settings.paytm_key, signature)

    customer_id = add_debtor(client, admin)
    payment = client.post("/api/payments", headers=admin,
                          json={"customerId": customer_id, "amount": 500, "send": False}).json()
    monkeypatch.setattr(paytm, "create_order", lambda *a: "token")
    page = client.post(f"/pay/{payment['id']}/paytm").text
    order_id = page.split('name="orderId" value="')[1].split('"')[0]
    result = {"orderId": order_id, "txnAmount": "1.00", "resultInfo": {"resultStatus": "TXN_SUCCESS"}}
    monkeypatch.setattr(paytm, "order_status", lambda _: result)
    # A forged "success" for the wrong amount changes nothing.
    client.post("/api/paytm/callback", data={"ORDERID": order_id, "STATUS": "TXN_SUCCESS"}, follow_redirects=False)
    assert client.get("/api/payments", headers=admin).json()[0]["status"] == "created"
    result["txnAmount"] = "500.00"
    for _ in range(2):
        client.post("/api/paytm/callback", data={"ORDERID": order_id}, follow_redirects=False)
    detail = client.get(f"/api/customers/{customer_id}", headers=admin).json()
    assert detail["outstanding"] == 0 and len(detail["repayments"]) == 1


def test_shapes_the_app_expects(client, admin, fakes):
    from munim.util import language_code

    assert [language_code(v) for v in ("hi", "mr", "Marathi", "ta-IN", "Hinglish", "")] == [
        "hi-IN", "mr-IN", "mr-IN", "ta-IN", "en-IN", "en-IN"]
    assert client.patch("/api/shop", headers=admin, json={"language": "mr"}).json()["language"] == "mr"
    assert client.post("/api/assistant", headers=admin,
                       json={"text": "today sales", "language": "Hinglish"}).json()["language"] == "en-IN"
    daily = client.get("/api/forecast", headers=admin).json()["daily"]
    assert all(isinstance(d["date"], int) for d in daily) and len({d["date"] for d in daily}) == len(daily)
    whatsapp(client, "is urad dal available?")
    [inquiry] = client.get("/api/inquiries", headers=admin).json()
    assert inquiry["status"] == "asked shop" and inquiry["customerName"].endswith(CUSTOMER[-4:])
    client.post("/api/inventory", headers=admin, json={"name": "Test 1 mg", "quantity": 2.0,
                                                       "expiryDate": "2027-01-15"})
    item = next(i for i in client.get("/api/inventory", headers=admin).json() if i["name"] == "Test 1 mg")
    assert item["quantity"] == 2 and item["expiry"] > 0

    customer_id = add_debtor(client, admin)
    before = len(fakes.sent)
    made = [client.post("/api/payments", headers={**admin, "Idempotency-Key": "form-1"},
                        json={"customerId": customer_id, "amount": 100, "send": True}).json() for _ in range(2)]
    assert made[0]["id"] == made[1]["id"] and len(client.get("/api/payments", headers=admin).json()) == 1
    assert len(fakes.sent) == before + 1


def test_mode_switch_and_festival_stock_plan(client, admin, box):
    from datetime import date as day_

    from munim.services import stock

    assert say(client, admin, "switch to medical mode")["action"] == "set_mode"
    assert client.get("/api/box/screen", headers=box).json()["shopType"] == "medical"
    assert "do not have" in say(client, admin, "predict stock for next month")["reply"]
    client.post("/api/inventory", headers=admin, json={"name": "Cetirizine 10 mg Tablet", "quantity": 4})
    client.post("/api/sales", headers=admin,
                json={"amount": 100, "items": [{"name": "Cetirizine 10 mg Tablet", "quantity": 4}]})
    plan = client.get("/api/stock-plan", headers=admin).json()
    [item] = [i for i in plan["items"] if i["name"] == "Cetirizine 10 mg Tablet"]
    assert item["inStock"] == 0 and item["order"] > 0 and plan["usesDemoData"] is False
    events = client.get("/api/events", headers=admin).json()
    assert "out_of_stock" in [e["type"] for e in events]
    reply = say(client, admin, "what stock do we need for the festivals")
    assert reply["action"] == "stock_plan" and "Cetirizine" in reply["reply"]
    assert say(client, admin, "switch to kirana mode")["action"] == "set_mode"
    assert client.get("/api/shop", headers=admin).json()["type"] == "kirana"
    names = [f["name"] for f in stock.upcoming(45, day_(2026, 11, 29))]
    assert names == ["Christmas", "New Year"]
    assert stock.category("ORS Sachet") == "hydration" and stock.category("Metformin 500 mg Tablet") == "long term"


def test_qr_for_a_person_and_voice_payment(client, admin, box, fakes):
    add_debtor(client, admin)
    reply = say(client, admin, "show 100 rupees khata QR for Ramesh")
    assert reply["action"] == "khata_qr" and "Ramesh Patil" in reply["reply"] and "WhatsApp" in reply["reply"]
    assert "wa.me" in fakes.sent[-1][1] and fakes.sent[-1][0].startswith(CUSTOMER)
    reply = say(client, admin, f"show 50 rupees khata QR for {CUSTOMER_2[2:]}")
    assert reply["action"] == "khata_qr" and fakes.sent[-1][0].startswith(CUSTOMER_2)
    assert client.get("/api/box/screen", headers=box).json()["screen"]["amount"] == "₹50"

    reply = say(client, admin, "show payment QR for Ramesh")
    assert reply["action"] == "payment_qr" and "500" in reply["reply"]
    assert client.get("/api/box/screen", headers=box).json()["screen"]["title"] == "Pay: Ramesh Patil"
    assert "/pay/" in fakes.sent[-1][1]
    assert say(client, admin, "has Ramesh paid")["action"] != "confirm_payment"
    assert say(client, admin, "Ramesh has paid")["action"] == "confirm_payment"
    assert client.get("/api/customers", headers=admin).json()[0]["outstanding"] == 0
    assert "could not find" in say(client, admin, "show khata QR for Suresh")["reply"]


def test_missing_medicine_alerts_the_soundbox(client, admin, box):
    client.patch("/api/shop", headers=admin, json={"type": "medical"})
    whatsapp(client, "do you have Rarimed 5 mg?")
    screen = client.get("/api/box/screen", headers=box).json()["screen"]
    assert screen["title"] == "Customer needs" and "rarimed" in screen["items"][0]["name"].lower()


def test_upi_claim_needs_the_shopkeeper(client, admin, fakes):
    customer_id = add_debtor(client, admin)
    payment = client.post("/api/payments", headers=admin, json={"customerId": customer_id, "amount": 200}).json()
    assert "I have paid" in client.get(f"/pay/{payment['id']}").text
    assert "error=ref" in str(client.post(f"/pay/{payment['id']}/claim", data={"utr": "123"},
                                          follow_redirects=False).headers["location"])
    whatsapp(client, "paid")
    assert "reference" in fakes.sent[-1][1]
    whatsapp(client, "PAID 4123 4567 8901")
    assert "checking" in fakes.sent[-1][1]
    for _ in range(2):
        client.post(f"/pay/{payment['id']}/claim", data={"utr": "412345678901"})
    assert client.get("/api/payments", headers=admin).json()[0]["status"] == "claimed"
    assert client.get(f"/api/customers/{customer_id}", headers=admin).json()["outstanding"] == 500
    events = client.get("/api/events", headers=admin).json()
    assert [e["type"] for e in events].count("payment_claimed") == 1

    other = client.post("/api/payments", headers=admin,
                        json={"customerId": customer_id, "amount": 100, "send": False}).json()
    reused = client.post(f"/pay/{other['id']}/claim", data={"utr": "412345678901"}, follow_redirects=False)
    assert "error=ref" in reused.headers["location"]

    client.post(f"/api/payments/{payment['id']}/mark-paid", headers=admin, json={"via": "upi"})
    paid = next(p for p in client.get("/api/payments", headers=admin).json() if p["id"] == payment["id"])
    assert paid["status"] == "paid" and paid["txnRef"] == "412345678901"
    assert client.get(f"/api/customers/{customer_id}", headers=admin).json()["outstanding"] == 300


def test_rupees_survive_translation_and_stock_questions(client, admin):
    from munim.providers import sarvam

    assert sarvam.spell_rupees("₹1,000 added, ₹5.50 left") == "1,000 rupees added, 5.50 rupees left"
    client.patch("/api/shop", headers=admin, json={"type": "medical"})
    client.post("/api/inventory", headers=admin, json={"name": "Testol 5 mg Tablet", "quantity": 7})
    reply = say(client, admin, "is Testol 5 mg in stock")
    assert reply["action"] == "check_stock" and "7" in reply["reply"]
    client.post("/api/inventory", headers=admin, json={"name": "Testol 5 mg Tablet", "quantity": 0})
    assert "out of stock" in say(client, admin, "is Testol 5 mg available")["reply"]


def test_forecast_uses_history():
    from munim.services.insights import predict

    today = date(2026, 11, 28)
    history = {today - timedelta(days=i): 1000.0 for i in range(1, 71)}
    values, confidence = predict(history, [today + timedelta(days=i) for i in range(1, 31)], today)
    assert confidence == "good" and all(abs(v - 1000) < 1 for v in values)
    assert predict({}, [today], today) == ([0.0], "none")


def test_original_web_chat_still_answers(client):
    answer = client.post("/api/chat", json={"query": "Is Paracetamol available?"}).json()
    assert "reply" in answer and "availability" in answer
