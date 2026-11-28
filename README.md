# Munim — the AI agent that collects, explains and guides

A working Flutter prototype built for the **Paytm AI Hackathon**. It is a faithful
rebuild of the Paytm for Business merchant app, with **Munim**, an agentic AI layer,
sitting on top of it.

The premise from the pitch deck: Paytm already **records and answers**.
Munim **takes action**.

---

## The problem it solves

Small merchants lose money three ways:

| Problem | What Munim does |
|---|---|
| **Stuck udhaar** — credit given, payment delayed, merchant chases manually | Calls and messages customers in their own language, on the day they actually have money, until it is paid |
| **Confusing payments** — refunds, fees and settlements with no explanation | Explains every rupee of the gap between what was sold and what reached the bank |
| **Unexplained loans** — offers and rejections with no reason given | Reads the offer out plainly, checks the EMI against real collections, and says exactly why something was declined |

---

## Backend integration

The app reads and writes everything through the Munim backend in `../backend`.
Point it at a server in **Profile -> Developer settings** and it goes live with
no rebuild; without one it runs on the on-device demo book and says so on
screen. A running backend lists every route and field at `/docs`.

| Integration | Without a backend | With one |
|---|---|---|
| Khata, approvals, calls, queue, payments, forecast, assistant | On-device demo book and the deterministic `MunimBrain` | The real thing, with live updates |

**The contract.** Requests carry the API key as `X-API-Key`. Field names are
camelCase, timestamps are epoch milliseconds, amounts are rupees. The one
exception is `readyDate` on a request reply, which is a calendar date
(`YYYY-MM-DD`) because "back on Thursday" is a day, not an instant.

**Errors** come back as `{"detail": "..."}` with 400, 401 or 404. That message
is written for the merchant, so it is shown as-is rather than replaced with
something this app made up about the status code.

**Live updates.** The app polls `GET /api/events?after=<id>` every three
seconds, which is how it learns about work it did not start itself — an
approved khata entry, a finished call, an incoming payment. On a fresh start it
asks for `after=-1`, which returns only the newest event, so a session begins
from now instead of replaying the whole history as though it had just happened.

**Nothing is recorded twice.** Anything that adds money — entries, repayments,
sales, payment links — sends an `Idempotency-Key` minted once per form
submission and reused on retries. A timeout followed by a retry is the ordinary
case on a shop's connection, and without this it books the udhaar twice.

**No third-party credential ships in the app.** It holds only the backend URL,
its API key, and the merchant's UPI handle. The database password, and the keys
for Paytm, Bolna, WAHA and Sarvam, belong to the backend; the app never calls
those services. A key inside an APK is a key anyone who receives the file can
extract and spend.

**Developer settings probes the contract.** *Save & test* calls each endpoint
the app depends on and lists which answered, so both sides can see how much of
the backend is built. A 404 there is information, not a crash.

---

## Where data lives

The backend is the source of truth. SQLite on the device is a cache, not a
mirror to upload — the app never pushes a snapshot, because that would
overwrite rows the backend wrote (an approved khata entry, a payment, a call
result) with stale copies.

```
   phone  ──reads/writes──▶  backend  ──▶  Postgres
     │                          │
   SQLite cache            agent, WhatsApp,
   (opens instantly,       calls, payments
    survives no network)
```

What that buys: the app opens on the last known book with no network, and a
dead venue wifi costs you live updates rather than the demo.

---

## The two QR codes

This is the piece Paytm does not have today. Both live under **QR codes**, and
both support two amount modes.

**Payment QR** — an ordinary UPI collection code.
- *Any amount* — static code for the counter; the customer types what they pay.
- *Fixed amount* — the figure is encoded, so it appears pre-filled on scan.

**Khata QR** — carries *credit book* intent rather than a payment. The backend
issues the code and records the request, so a scan comes back to the merchant
for approval instead of writing straight into the ledger. The QR screen says
plainly whether the code on screen is one the backend will recognise — a
printed code that resolves nowhere is the kind of failure that only surfaces in
front of a customer.
- *Repay udhaar* — records money coming back. Leave the amount blank with a
  customer selected and the QR carries their exact balance.
- *New udhaar* — records goods taken on credit, **confirmed by the customer's
  own scan**. A two-side-confirmed entry cannot become a dispute three weeks
  later, which is the single most common way a small merchant loses money.

Amount modes work the same on both: **fixed** bakes the figure into the code so
nothing is typed and nothing is mistyped; **open** leaves it out so one printed
code can sit on the counter forever.

Scanning happens in-app (**QR codes → Scan**, or Profile → Scan a QR). A Khata
QR with a fixed amount lands on a confirm screen with the figure already there;
without one it opens the keypad. Any third-party UPI QR is parsed and shown as
a payment.

---

## Running it

```bash
cd app
flutter pub get
flutter run                 # pick a device when prompted
flutter run -d chrome       # fastest for a quick look
flutter run -d emulator-5554
```

Pre-built artifacts (already generated):

- **Android APK** — `build/app/outputs/flutter-apk/app-release.apk` (install on any phone)
- **Web build** — `build/web/` (serve it: `cd build/web && python -m http.server 8000`)

**Login:** the demo number is pre-filled; tap *Send OTP*, the OTP auto-fills, tap
*Verify*. No backend, no network needed — the app opens on its local book.

```bash
flutter test        # 76 tests: guardrails, scheduling, agent routing, state,
                    # QR encode/decode, scan-to-ledger, and the API contract
flutter analyze     # clean
```

The backend can be baked in at build time instead of typed:

```bash
flutter run --dart-define=API_URL=https://munim-api.example.com             --dart-define=API_KEY=xxx
```

---

## The five-minute demo script

1. **Home.** The Munim briefing card is the first thing on screen: *₹14,030 stuck
   across 7 customers, 4 overdue*, the next scheduled action, and expected recovery.
   Tap the speaker icon in the header to fire a live Soundbox announcement.
2. **Munim → Chat.** Tap *"Who owes me money?"*. Munim answers with a ranked plan,
   attaches a collection-plan card, and — tap **"3 tool calls"** — shows the exact
   tool calls it made. Ask it `mera paisa kab aayega` (Hinglish works) and it
   switches to the settlement explainer.
3. **Home → Khata approvals.** A customer scanned your Khata QR and stated an
   amount. It is *not* in your book yet. Correct the figure if they got it wrong,
   then approve — an entry both sides agreed to cannot become a dispute later.
4. **Munim → Queue.** This is the differentiator. Every customer shows *why this
   timing* — payday-aware, not a fixed date. **Automatic mode** decides whether
   Munim works the queue unattended. Hit **Run the whole queue**, or **Call now**
   on one customer.
5. **Munim → Live feed.** Open a call: the summary, the promised date, and the
   **recording** of what Munim actually said in your name. Then open the
   **Farhan Qureshi** card, where Munim *refused* to make contact and says why:
   no DPDP consent, weekly cap reached, entry never confirmed. This is the thing
   most agent demos skip.
6. **Customer requests.** A customer asked over WhatsApp whether you have
   something. Answer **Yes**, **No**, or pick the date it is back in — the reply
   goes out without you leaving the app.
7. **Settlements.** *"You sold ₹2,870 but ₹1,663.70 reached the bank"* — then every
   deduction, each with a **?** that explains it in plain language.
8. **Forecast.** This month against next, with measured days drawn solid and
   predicted days dashed, so it is obvious where the record stops.
9. **Loans.** An approved offer, one needing documents, and one **declined with the
   actual reason** and what to do about it.

---

## What makes this more than a chatbot

**It acts, and it refuses to act.** Every outbound action clears
`lib/services/guardrails.dart` first:

- RBI Fair Practices calling window (08:00–19:00) — outside it, calls defer rather than cancel
- Weekly frequency cap (3) and a 20-hour cool-off between contacts
- DPDP consent required before any automated contact
- Promise-to-pay honoured — Munim goes silent until the promised date lapses
- **Never chases a disputed amount** — an entry the customer never confirmed gets
  escalated to the merchant instead of pressed

**It knows when money arrives.** `lib/services/scheduler.dart` picks the contact
moment from each customer's payday, their historical lateness, and their risk band,
then ranks the queue by expected recovery rather than by who owes most.

**It shows its working.** Every reply carries the tool calls behind it, and every
action in the feed expands to the reasoning and the guardrails applied.

---

## Architecture

```
lib/
  config/app_config.dart       API credentials — runtime, --dart-define, or none
  theme/app_theme.dart         Paytm palette and component theming
  models/models.dart           Domain types — merchant, txn, udhaar, settlement, loan, agent action
  data/
    mock_data.dart             Deterministic seed set, so every demo run is identical
    munim_db.dart              Local SQLite cache of the book
  state/app_state.dart         ChangeNotifier holding all state and orchestrating the agent
  services/
    munim_brain.dart           Intent routing, reasoning, vernacular script generation
    paytm_gateway.dart         Checksum signing, initiateTransaction, order status
    api_client.dart            The backend contract: DTOs, events, graceful failure
    qr_payloads.dart           Encode/decode for both QR kinds and both amount modes
    scheduler.dart             Payday-aware timing, recovery probability, queue ranking
    guardrails.dart            The compliance layer every action must clear
    voice_service.dart         Speech-to-text and text-to-speech, degrading safely
  screens/                     Splash, login, shell, home, payments, khata, customer,
                               munim (chat/feed/queue), approvals, requests, forecast,
                               call detail, settlements, loans, QR, scan, shop settings,
                               developer settings, profile
  widgets/common.dart          Shared UI — Munim avatar, Paytm wordmark, cards, tiles
```

**The agent lives on the server.** Chat goes to `POST /api/assistant`, so the
model and its key sit on the backend rather than in the app — an LLM key in a
shipped binary is a key anyone holding the APK can extract and spend. If the
backend is unreachable the deterministic `MunimBrain` answers instead, and the
reply says which one produced it.

**It does not invent outcomes.** The app no longer fabricates what a customer
said on a call; real transcripts, summaries, promised dates and recordings come
from `/api/calls`. On an offline build an action shows the plan and the
guardrails applied, and stops there.

**On the agent brain.** In production this is an LLM doing tool-calling against
Paytm's merchant APIs. Here the same tool surface is implemented deterministically,
so the demo is offline, instant and repeatable — while still reporting every tool
call it makes. Swapping `MunimBrain.respond()` for a real model call is the only
change needed; the guardrail and scheduling layers are already production-shaped
and are what actually matter.

**Voice.** Real speech-to-text and text-to-speech in Hindi, Marathi and English via
`speech_to_text` and `flutter_tts`. On a physical Android device the mic works; on
web and desktop the plugins are partial, so it falls back to typing without
crashing. Tapping **Play** on any call script speaks it aloud.

---

## Honest notes

- With no backend configured everything is simulated: no real money moves and no
  real calls are placed. The app no longer invents what a customer said on a call
  — real transcripts, summaries, promised dates and recordings come from
  `/api/calls`, and an offline build shows the plan and the guardrails and stops
  there.
- The app does not call Paytm, Bolna, WAHA or Sarvam. Those integrations live on
  the backend, which is also the only thing holding their keys.
- The Paytm branding here recreates the merchant app for a Paytm-run hackathon.
  It is a prototype, not an official Paytm build — the login screen says so.
- Loan EMI figures are seeded, not computed from an amortisation formula.
- Flutter 3.35.7 / Dart 3.9.2.
