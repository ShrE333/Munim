# Bolna setup

For the teammate who owns the phone calls. Replace `PUBLIC_BASE_URL` and `WEBHOOK_SECRET` below with the values from the backend environment (ask for them privately; never commit them). These steps follow Bolna's documentation and have not yet been tried on a live account.

## Your job

| Do | Hand back |
|---|---|
| Create the collection agent and the reminder agent (below) | `BOLNA_AGENT_ID`, `BOLNA_REMINDER_AGENT_ID` |
| Create an API key; pick a phone number if the account has one | `BOLNA_API_KEY`, `BOLNA_FROM_NUMBER` |
| Connect ElevenLabs and Sarvam voices | which voice and languages you tested |
| Add the two tools and the webhook once the backend is deployed | one successful test call |

Sections 1, 2 and 5 can be done before the backend is deployed: test in the Bolna dashboard by filling the variables by hand. The backend code is in `backend/munim/services/calls.py` and `backend/munim/web/hooks.py`; you should not need to change it.

## What the backend does

It places each call with `POST https://api.bolna.ai/call`, sending these variables as `user_data`:

| Variable | Collection call | Reminder call |
|---|---|---|
| `call_ref`, `customer_name`, `shop_name`, `language`, `today`, `purpose` | yes | yes |
| `amount`, `days_overdue` | yes | `0` |
| `item` | `your order` | yes |
| `message` (only for `purpose` = `direct`) | empty | empty |

Do not trigger real collection calls from your own script during the demo: the backend only records and reports calls that it places itself.

## 1. Providers

Under **Settings → Integrations**, connect your ElevenLabs key, so the voice uses your own credit. For Marathi, Kannada, Tamil and other Indian languages, choose Sarvam as transcriber and voice.

## 2. Collection agent

Create an agent and put its id in `BOLNA_AGENT_ID`.

**Welcome message**

```
Namaste {customer_name} ji, main Munim bol raha hoon, {shop_name} se. Kya abhi do minute baat ho sakti hai?
```

**Prompt**

```
You are Munim, a polite assistant calling on behalf of {shop_name}.
Customer: {customer_name}. Preferred language: {language}. Today is {today}.
Call purpose: {purpose}. Amount due: {amount} rupees. Days overdue: {days_overdue}.
Item: {item}. Message from the shopkeeper: {message}. Call reference: {call_ref}.

Speak in the customer's preferred language, and switch if they do. Keep each turn short.
Always address the person by the customer name above.

If the purpose is "collection":
1. Confirm you are speaking with {customer_name}. If not, apologise and end without mentioning money.
2. Tell them the amount due, politely.
3. Offer to send a payment link on WhatsApp. When they agree, call send_payment_link, then say what it returned.
4. Ask when they will pay. When they give a date, call record_promise with it as YYYY-MM-DD.
5. Thank them and end the call.

If the purpose is "direct": give the shopkeeper's message, note their reply, thank them and end.
Do not mention any money unless the message does.

If the purpose is "restock_reminder": say that {item} is expected at the shop today, then end.
Do not give medical advice.

Never threaten, shame or pressure. If they dispute the amount, say the shopkeeper will speak with them, and end.
If they ask you not to call again, agree, apologise and end the call.
```

Names and amounts arrive **only on calls placed by Munim** (soundbox, app or queue). A test call started in the Bolna dashboard has no values unless you type them into the dashboard's variable fields.

If your dashboard writes variables as `{{name}}`, use that form instead. Check with `GET /api/diagnostics` (it lists the variables and tools found in the agent).

## 3. Custom functions (Tools tab)

Add both.

```json
{
  "name": "send_payment_link",
  "description": "Send the payment link to the customer on WhatsApp. Use as soon as the customer agrees to receive it.",
  "pre_call_message": "Main abhi WhatsApp par link bhej raha hoon.",
  "parameters": {
    "type": "object",
    "properties": {
      "call_ref": { "type": "string", "description": "The call reference given in your instructions, exactly" }
    },
    "required": ["call_ref"]
  },
  "key": "custom_task",
  "value": {
    "method": "POST",
    "param": { "call_ref": "%(call_ref)s" },
    "url": "PUBLIC_BASE_URL/api/bolna/tools/send-payment-link",
    "api_token": "Bearer WEBHOOK_SECRET",
    "headers": {}
  }
}
```

```json
{
  "name": "record_promise",
  "description": "Save the date by which the customer promises to pay.",
  "pre_call_message": "Theek hai, main note kar leta hoon.",
  "parameters": {
    "type": "object",
    "properties": {
      "call_ref": { "type": "string", "description": "The call reference given in your instructions, exactly" },
      "promise_date": { "type": "string", "description": "Date as YYYY-MM-DD, today or later" }
    },
    "required": ["call_ref", "promise_date"]
  },
  "key": "custom_task",
  "value": {
    "method": "POST",
    "param": { "call_ref": "%(call_ref)s", "promise_date": "%(promise_date)s" },
    "url": "PUBLIC_BASE_URL/api/bolna/tools/record-promise",
    "api_token": "Bearer WEBHOOK_SECRET",
    "headers": {}
  }
}
```

Check the tools after deployment. Both should answer `{"success": false, "message": "No matching call found"}` when no call is running, which proves the address and secret are right:

```bash
curl -X POST "PUBLIC_BASE_URL/api/bolna/tools/send-payment-link" -H "Authorization: Bearer WEBHOOK_SECRET" -H "Content-Type: application/json" -d '{"call_ref":"test"}'
curl -X POST "PUBLIC_BASE_URL/api/bolna/tools/record-promise" -H "Authorization: Bearer WEBHOOK_SECRET" -H "Content-Type: application/json" -d '{"call_ref":"test","promise_date":"2026-12-05"}'
```

## 4. After the call

- Webhook URL: `PUBLIC_BASE_URL/api/bolna/webhook?key=WEBHOOK_SECRET`
- Turn on the call summary and call recording.
- The backend also checks each call's status itself, so results arrive even if the webhook is misconfigured.

## 5. Arrival reminder agent (optional)

Put its id in `BOLNA_REMINDER_AGENT_ID`. Without it the collection agent is used, whose prompt does not fit reminders, so create this one for the medicine demo.

```
You are Munim, calling from {shop_name}. Customer: {customer_name}. Preferred language: {language}.
Tell them that {item} is expected at the shop today, so they can collect it during opening hours.
Do not give medical advice. Thank them and end the call.
```

## 6. Test

Put your own phone in `ALLOWED_NUMBERS`, run `seed_demo.py --phone ...`, then in the app or on the soundbox say "execute the queue". Calls are placed only between `CALL_WINDOW_START` and `CALL_WINDOW_END`. To call the same number again during testing, set `CALL_COOLDOWN_HOURS=0` and raise `WEEKLY_CALL_CAP`; a saved promised date also blocks further calls until it passes.
