# Munim architecture

## The picture

```
 Customer phone                                   Shopkeeper
  WhatsApp      phone call                 Flutter app      Soundbox (Raspberry Pi 5)
     │               │                          │            screen + mic + speaker
     ▼               ▼                          │                     │
   WAHA            Bolna                        │                     │
     │  webhook      │  tools + webhook         │ HTTPS               │ HTTPS
     └───────────────┴──────────────┬───────────┴─────────────────────┘
                                    ▼
                     FastAPI backend (Easy Panel, GCP)
                     │        │        │         │
                     ▼        ▼        ▼         ▼
              Neon Postgres  Groq/Grok  Sarvam   Paytm (staging)
                                        ElevenLabs
```

One rule: only the backend holds keys and talks to the database. The app, the box, WAHA and Bolna all go through it.

## Which service does what

| Service | Job |
|---|---|
| **WAHA** | All WhatsApp in and out: khata requests, availability questions, payment links, reminders. |
| **Bolna** | All phone calls: reminder calls, collection calls, medicine arrival calls. Calls our backend during the call to send the payment link and save the promised date. Sends transcript, summary and recording afterwards. |
| **Sarvam** | Indian languages: speech-to-text for soundbox commands and WhatsApp voice notes, language detection, translation, soundbox voice, and the call voice for Indian languages other than Hindi and English. |
| **ElevenLabs** | The premium voice: Hindi and English phone calls (key connected inside Bolna) and fixed soundbox lines, generated once and cached to save credit. |
| **Groq / Grok** | Understands what was said and turns it into an action. It never invents figures: amounts, dues and forecasts come from database queries. |
| **Paytm** | Payment order and checkout on staging, with a UPI payment page as fallback. |
| **Neon Postgres** | The single shared book. |

## Languages

| Channel | Languages |
|---|---|
| WhatsApp text | 22 Indian languages + English (Sarvam translation) |
| Soundbox and calls | English, Hindi, Marathi, Bengali, Tamil, Telugu, Gujarati, Kannada, Malayalam, Punjabi, Odia |

Counts come from provider documentation and must be tested with real keys. Hindi, English and Marathi are tested first.

## Flows

### 1. Khata with shopkeeper approval
1. Shopkeeper says "Munim, ₹100 khata QR" or taps it in the app.
2. Backend creates a request and a QR holding `https://wa.me/<shop number>?text=KHATA <ref>`.
3. Customer scans with any camera and sends the pre-typed message. An open-amount QR asks for the amount in chat.
4. Request becomes **pending approval**. The app and the box notify the shopkeeper.
5. Shopkeeper approves or rejects (app button or voice).
6. On approval the entry is saved with its date, and the customer gets a WhatsApp receipt.

### 2. Overdue queue and calls
1. Unpaid credit older than the tolerance window enters the priority queue. Repayments clear the oldest credit first.
2. The queue runs on command, or on a schedule when automatic mode is on.
3. Before each contact: consent, calling hours, weekly limit and promised date are checked.
4. Bolna calls one customer at a time. During the call the backend sends the payment link on WhatsApp.
5. After the call the app shows recording, transcript, summary and promised date. The box announces the result. No live call audio is played.

### 3. Availability on WhatsApp
- **Medical store:** answered from the inventory table, with opening hours. If the medicine is missing or out of stock, the shopkeeper is asked for a lead time. The customer then gets the date on WhatsApp, plus a reminder message and call on that day.
- **Kirana / general store:** inventory is not tracked, so the shopkeeper is asked. The reply (yes, no, or a date) is sent to the customer. The same answer is reused for the rest of the day.

### 4. Sales and forecast
Today's takings and next month's prediction are calculated from the `txns` table (trend plus weekday pattern). The model only words the answer.

### Payments without a gateway
Paytm needs account approval, so the demo uses direct UPI:
1. The customer gets a payment link or sees a QR with the shop's UPI id and the exact amount.
2. After paying, they enter the 12 digit UPI reference on the page, or send `PAID <reference>` on WhatsApp.
3. The shopkeeper checks their own payment app and confirms (voice or app). Only then is it recorded.

A reference number can be used once. Nothing verifies the bank transfer automatically; that needs a gateway, and the Paytm checkout code turns on when `PAYTM_MID` and `PAYTM_KEY` are set.

### Medical mode
One app and one backend: the shop type switches between `kirana` and `medical`, by voice or in Shop settings. Stock prediction uses units sold per medicine over 90 days, then applies season and festival boosts. Those boosts are planning assumptions, and demo sales are labelled as sample data.

### 5. Soundbox
- Wake word "Munim" is detected on the Pi (Vosk, offline). Tapping the screen also works.
- The recording goes to the backend: Sarvam transcribes, the model picks the action or answers from live shop data, and the reply returns as audio.
- It holds a conversation: today's business, dues, stock to order, forecast, and follow-up questions.
- The face (eyes, blinking, expressions, moving mouth, QR panel) is served on the Pi itself, so the mouth stays in time with the voice. The Pi polls the backend over HTTPS for the screen and announcements.
- Speaker (Bluetooth) and microphone (USB) are local to the Pi. Only the box API key is stored on it.

## Safety already built in

| Risk | Protection |
|---|---|
| Payment recorded twice | One payment per call, atomic paid state, fixed record ids, `Idempotency-Key` on app writes |
| Forged payment success | Paytm results are checked with Paytm's order status API, amount included. Checksums use SHA-256 and AES |
| Forged webhooks | HMAC-SHA512 from WAHA, shared secret from Bolna; WAHA retries are ignored |
| Messaging or calling strangers | `ALLOWED_NUMBERS` gate; other senders are not answered or stored |
| Harassing customers | Consent, calling hours, weekly cap, cool-off, promised date, unconfirmed entries never chased |
| Double dialling | Database allows one open call per number; calls run one at a time |

## Security work for later
- Rotate the database password (it was published on the `App` branch) and give the backend its own limited database user.
- Per-user logins for the app instead of one shared API key.
- Rate limits on public routes and a restricted CORS list.
- Retention rules for messages, transcripts and recordings.
- Remove the old open `/api/chat` route once the web page is retired.
