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

## Live integrations

The app runs fully offline out of the box. Paste credentials in
**Profile → Developer settings** and it switches to live APIs with no rebuild —
keys are stored on the device, never in the repo.

| Integration | Without a key | With a key |
|---|---|---|
| **Paytm Payment Gateway** | Local sandbox creates orders with the same response shape | Signs a real checksum and creates orders on Paytm staging, visible under Test Data on your dashboard |
| **Grok (xAI)** | Deterministic `MunimBrain` answers | Grok answers over your real rows via tool calls, shown in the tool trace |
| **Neon Postgres** | On-device SQLite only — the book lives on that phone | Every phone shares one book; edits on one appear on the others |

The status is always on screen, so a demo can never imply a live call it did
not make. Both degrade back to the offline path on a network failure, and say
so in the reply.

**Paytm notes.** Your staging MID and key differ from production and come from
the Paytm Business dashboard. Newer MIDs sit on `paytmpayments.com`, older ones
on `paytm.in`; they are not interchangeable, so pick the host your dashboard
shows. Paytm's Dynamic QR API is gated to enterprise merchants, so the payment
QR here is generated as a standards-compliant NPCI UPI string instead — which
is what a Paytm merchant QR actually encodes, and scans in any UPI app.

**Grok notes.** Leave the model field blank. xAI has shipped grok-4, 4.3, 4.5,
4.6 and 4.7 under shifting names, so Munim queries `/v1/models` and picks the
strongest available rather than hardcoding a name that will 404 later.

---

## The shared book

The ledger lives in two places at once, and that is deliberate.

**SQLite on the device is authoritative for what is on screen.** It is what
the UI reads, so the app opens instantly and works with the network off —
which on a conference floor is the difference between a demo and an apology.

**Neon Postgres is the shared mirror.** A couple of seconds after any change,
the book uploads; on launch, each device reconciles with it. The first device
to arrive seeds the shared book, and every device after that adopts it. So
two phones scanning each other's Khata QR codes are writing into one ledger,
which is what makes the two-sided confirmation story real rather than staged.

```
                 ┌──────────────┐
   your phone ──▶│              │◀── teammate's phone
                 │  Neon        │
   SQLite        │  Postgres    │        SQLite
   (instant,     │  (shared,    │        (instant,
    offline)     │   durable)   │         offline)
                 └──────────────┘
```

Phones sharing a **Book ID** share a ledger (`demo-merchant` by default).
Change it in Developer settings to work in isolation.

Reached over Neon's SQL-over-HTTPS endpoint rather than a Postgres driver, so
the same code runs on Android and on the web build, where raw TCP does not
exist. Neon's Data API was the first choice and is the better one — but it
requires a JWT from a configured auth provider, and this prototype's login is
a demo OTP with no identity behind it.

**Honest note on the credential.** The connection string ships inside the APK,
so anyone who receives the file can extract it and reach the database. That is
a prototype trade made on purpose: the data is entirely simulated, there is no
real money or personal information in it, and the worst case is a spoiled demo
that `Reset the shared book` undoes. Production puts this behind a backend the
app never talks to directly. `db/neon_grants.sql` spells out the reasoning.

Schema and permissions are checked in as SQL, so the database can be rebuilt
from scratch:

```bash
# db/neon_schema.sql   8 tables, mirroring the SQLite layout
# db/neon_grants.sql   permissions, with the security trade written down
```

---

## The two QR codes

This is the piece Paytm does not have today. Both live under **QR codes**, and
both support two amount modes.

**Payment QR** — an ordinary UPI collection code.
- *Any amount* — static code for the counter; the customer types what they pay.
- *Fixed amount* — the figure is encoded, so it appears pre-filled on scan.

**Khata QR** — carries *credit book* intent rather than a payment, and writes
straight into the ledger when scanned.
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
cd munim_app
flutter run                 # pick a device when prompted
flutter run -d chrome       # fastest for a quick look
flutter run -d emulator-5554
```

Pre-built artifacts (already generated):

- **Android APK** — `build/app/outputs/flutter-apk/app-release.apk` (install on any phone)
- **Web build** — `build/web/` (serve it: `cd build/web && python -m http.server 8000`)

**Login:** the demo number is pre-filled; tap *Send OTP*, the OTP auto-fills, tap
*Verify*. No backend, no network needed — everything runs offline from seeded data.

```bash
flutter test        # 62 tests: guardrails, scheduling, agent routing, state,
                    # QR encode/decode, scan-to-ledger and cloud sync
flutter analyze     # clean

# 7 more hit the real Neon database. Kept out of the default run so the suite
# stays offline, and scoped to their own book so they cannot touch demo data.
NEON_LIVE=1 flutter test test/neon_live_test.dart
```

Credentials can also be baked in at build time instead of typed:

```bash
flutter run --dart-define=PAYTM_MID=xxx --dart-define=PAYTM_KEY=xxx \
            --dart-define=GROK_KEY=xai-xxx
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
3. **Munim → Queue.** This is the differentiator. Every customer shows *why this
   timing* — payday-aware, not a fixed date. Hit **Run the whole queue** and watch
   the Live feed resolve calls in real time.
4. **Munim → Live feed.** Open the **Farhan Qureshi** card. Munim *refused* to
   contact him and says why: no DPDP consent, weekly cap reached, entry never
   confirmed. This is the thing most agent demos skip.
5. **Khata → any customer.** Shows the script Munim will speak, in that customer's
   language, with **Play** to hear it, plus every compliance check that passed or failed.
6. **Settlements.** *"You sold ₹2,870 but ₹1,663.70 reached the bank"* — then every
   deduction, each with a **?** that explains it in plain language.
7. **Loans.** An approved offer, one needing documents, and one **declined with the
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
    munim_db.dart              SQLite store + the aggregate queries Grok calls as tools
  state/app_state.dart         ChangeNotifier holding all state and orchestrating the agent
  services/
    munim_brain.dart           Intent routing, reasoning, vernacular script generation
    grok_service.dart          Grok chat with tool calling, grounded in the database
    paytm_gateway.dart         Checksum signing, initiateTransaction, order status
    neon_sync.dart             Shared Postgres mirror, degrading to local-only
    qr_payloads.dart           Encode/decode for both QR kinds and both amount modes
    scheduler.dart             Payday-aware timing, recovery probability, queue ranking
    guardrails.dart            The compliance layer every action must clear
    voice_service.dart         Speech-to-text and text-to-speech, degrading safely
  screens/                     Splash, login, shell, home, payments, khata, customer,
                               munim (chat/feed/queue), settlements, loans, QR, scan,
                               developer settings, profile
  widgets/common.dart          Shared UI — Munim avatar, Paytm wordmark, cards, tiles
db/
  neon_schema.sql              The 8 shared tables, mirroring the SQLite layout
  neon_grants.sql              Permissions, and the security trade written down
```

**Grounding.** Grok never sees the database. It sees eight tools —
`get_khata_summary`, `list_customer_balances`, `get_customer_detail`,
`get_sales_summary`, `list_recent_transactions`, `get_latest_settlement`,
`get_collection_plan`, `check_guardrails` — and every figure it quotes comes
back from one of them. The system prompt forbids stating a number it has not
fetched. The tool trace under each reply shows exactly which were called, so a
judge can check the answer against the ledger.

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

- The Neon connection string is baked into the build, which is fine for simulated
  data and wrong for anything else — see "The shared book" above.
- All data is simulated. No Paytm API is called, no real money moves, no real calls
  are placed. Customer responses to agent actions are generated from each customer's
  risk profile so the feed behaves plausibly.
- The Paytm branding here recreates the merchant app for a Paytm-run hackathon.
  It is a prototype, not an official Paytm build — the login screen says so.
- Loan EMI figures are seeded, not computed from an amortisation formula.
- Flutter 3.35.7 / Dart 3.9.2.
