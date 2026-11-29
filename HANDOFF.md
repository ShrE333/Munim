# Munim: session handoff

Last updated: 2026-11-29. **Deadline: today, 2026-11-29.**

## Rules from the owner

1. **Never commit or push.** Give the owner the git commands; they run them.
2. **No AI assistant or model name anywhere in commits or code comments.** No co-author or "generated with" lines.
3. Ask when in doubt.
4. Keep this file up to date.
5. Core features first, then security hardening.

## Product (Paytm AI hackathon)

- Khata by QR: WhatsApp opens, shopkeeper approves, entry saved with date. Fixed or open amount.
- Overdue queue: Bolna calls, payment link on WhatsApp during the call, recording and promised date in the app. On command, or daily in automatic mode.
- WhatsApp availability: medical store answers from stock and asks the owner for lead time, then reminder message and call. Kirana asks the owner and relays the answer.
- Forecast and today's takings from the shared Neon database.
- Soundbox (Pi 5 4GB, screen about 5 inch, Bluetooth speaker, USB mic): conversational ("aaj ka dhanda kitna hua", what to order), expressive eyes, mouth moves while speaking. No live call audio.
- Languages: Hindi, English, Marathi and as many more as possible.

## Decisions

- One branch `main`: `backend/`, `app/`, `box/`, `frontend/`, `docs/`.
- Neon Postgres stays. The owner will rotate its password later and asked to keep the current one in `backend/.env` for now.
- Backend deploys to Easy Panel as a Docker app service beside the existing WAHA.
- The Flutter app is the admin panel; teammate Jujhaar changes it. Their commit `e97c1cc` on `App` (API integration, Neon and Paytm removed) is copied into `app/`.
- A second teammate owns Bolna, using `docs/BOLNA_SETUP.md`.
- The Raspberry Pi is set up with speaker and USB mic; the owner runs the commands on it.
- No direct Pi access from the laptop: the owner copies `box/` with scp and runs the scripts.
- The owner provides the remaining keys on 2026-11-29.

## State (2026-11-29, about 12:20 IST)

- `main` is pushed to GitHub. Backend is live: https://munim-munim-api.gxecwb.easypanel.host
- **Uncommitted:** speed fix (fewer database round trips, shop cache, shorter chat answers). 20 tests pass. Owner must commit, push and redeploy.
- Verified live: all read APIs, auth, webhooks, Bolna tool endpoints, language model, Sarvam translation, speech out and speech in, Neon.
- WhatsApp (WAHA Core, GOWS) is connected. The session is **not** named `default`; the owner must set `WAHA_SESSION` in Easy Panel to the real name (already in local `backend/.env`). Webhook was set from the laptop. One test message was sent successfully. No real inbound message seen yet.
- Easy Panel holds LLM and Sarvam keys that local `backend/.env` lacks. Never paste the local file over the Easy Panel environment.
- Not configured: Bolna (teammate working on it), ElevenLabs, Paytm, `UPI_VPA`; `PAYMENT_DEMO_CONFIRM` false.
- Call queue has nobody callable until `seed_demo.py --phone` is run for an allowed number.
- 2026-11-29 16:28: commit 0d955f5 deployed and checked live: payment safety, call summary, recording proxy, shared data endpoints, CORS, stock, mode switching, Marathi all pass. Fixed afterwards (**uncommitted**, 36 tests): Hindi dues questions misread as stock search or approvals. Pi mic silent and USB adapter re-enumerating (hardware). Paytm still System Error. Payment link during a call untested.
- 2026-11-29 about 16:00, **uncommitted, needs push, deploy and app rebuild**: payment records need a spoken yes (a Hindi question had recorded 1000 rupees; the live entry was reversed from the laptop), call summaries, transcript as turns, recording served by the backend, `/api/transactions`, `?detail=true` customers, app reads one shared book. 34 backend tests pass. `flutter analyze` is clean and all 76 app tests pass (run in `ghcr.io/cirruslabs/flutter:3.35.7` on a copy of app/). Video script: docs/VIDEO_SCRIPT.md.
- First call placed from Munim worked end to end on 2026-11-29 15:36 (live code 3545802): right name and amount, promise recorded, transcript and recording; no summary on that version.
- Pi USB mic reads pure silence again at 15:50 with mixer on at full: hardware.
- 2026-11-29 15:26: commit 3545802 is deployed. Diagnostics: model gpt-oss-120b; Bolna agent has all variables and both tools, webhook not found (optional, status is polled); Paytm returns System Error on all test hosts (check the keys are test keys). A ready-to-paste Bolna file with the secret is in backend/.cache/bolna_ready.txt (git-ignored). Real phrases not yet replayed, no call placed yet.
- 2026-11-29 about 14:20, **uncommitted, needs push and deploy**: `services/agent.py` (tool-calling assistant in the user's language, one model call per command, model fallback on rate limits, keyword fallback), direct calls by number with read-back confirmation, lenient name matching, Paytm staging host fallback, `GET /api/diagnostics` (Paytm and Bolna agent check), medicine catalogue (`munim_medicine_info`), box cues, tap to interrupt, faster end-of-speech, microphone recovery. 32 tests pass with a scripted model; not yet tried against the real model.
- Medicine catalogue and 90 days of demo medicine sales were loaded into the live database. The Pi has the new box code.
- After deploy: call `/api/diagnostics`, replay real phrases from the Pi logs, then one real call to the test customer. No call had been placed from Munim before this.
- 2026-11-29 13:30: commit 99bcc18 deployed and tested live (mode switch, person QR codes, WhatsApp, Pi screen). Uncommitted fixes: rupee sign translated as dollar, stock questions, Paytm error logging. Paytm keys are on the server but order creation fails: run doctor.py in the service console. Server lacks UPI_VPA and PAYMENT_DEMO_CONFIRM; demo data not seeded; Bolna not configured. The App branch now holds the same app moved into app/ (nothing to merge).
- UPI payment confirmation added (`payments.claim`, table `munim_payment_claims`). Whether Paytm staging keys are available without KYC is unconfirmed: the owner is checking the dashboard (API Keys section).
- Live WhatsApp availability and khata approval were seen working on 2026-11-29. 24 tests pass.
- Added 2026-11-29 after the first deploy (needs commit and redeploy): voice mode switching, `services/stock.py` festival-aware stock plan with `munim_item_sales`, khata and payment QR for a named person or number, voice payment confirmation, on-screen alert for missing items. 23 tests pass. Pi has the new `munim_box.py` and face. Paytm is dropped for the demo (KYC); use `UPI_VPA` and `PAYMENT_DEMO_CONFIRM`.
- Mic confirmed working on 2026-11-29 (the owner unplugs it at times). Pi disk very low.
- Pi: software installed, server link and face working, Bluetooth speaker connected (battery was 20%). USB audio adapter is detected but records pure silence: check the microphone plug, jack and switch. Disk 97% full (`sudo apt-get clean` helps). Box and face run as temporary user units `munim-box-live` and `munim-face-live`; autostart not enabled. SSH details come from the owner.
- Flutter app not tested from here.

## Next, in order

1. Commit and push the speed fix; set `WAHA_SESSION` (and `UPI_VPA` or demo confirm) in Easy Panel; Deploy.
2. Fix the microphone, then `systemctl --user restart munim-box-live`.
3. Real WhatsApp test from the allowed phone; `seed_demo.py`.
4. Bolna keys into Easy Panel; one real call (window ends 19:00).
5. App connect, rehearsal, `autostart.sh`, then security items in `docs/ARCHITECTURE.md`.

## Likely to need adjustment against real services

- Sarvam TTS field name (code tries both) and STT model id.
- Bolna prompt variable syntax and custom function format.
- Paytm staging hosts (`PAYTM_HOST`, `PAYTM_STATUS_HOST`) depend on the merchant account.
- WAHA `@lid` sender ids and sender names (engine dependent).
- Wake word accuracy: fall back to `WAKE_MODE=cloud`.

## Technical notes

- Backend entry `backend/main.py`; logic in `backend/munim/services/`; routes in `backend/munim/web/`.
- Single instance only (in-process scheduler). Do not run a local backend against Neon while the cloud one runs.
- Shared tables keep the app's shape; backend tables are prefixed `munim_`. Migration is additive only.
- Any install of the old app (built from `a4e0d93`) pushes full snapshots to Neon and would overwrite backend writes. Only the new build should be used.
- Open app item: the stock screen treats a missing quantity as out of stock (see `docs/APP_CHANGES.md`).
- Do not plain-merge `origin/App`: it deletes `backend/` and `frontend/`. To bring in newer app commits, run `git fetch`, compare, and re-extract with `git archive origin/App` into `app/`.
- The test copy of the original app tables is `backend/tests/app_tables.sql`.
- Tests: Docker Postgres on port 55432, see `README.md`.
- Local machine: Windows 11, Python 3.10, Node 24, Docker, ssh. No Flutter.
