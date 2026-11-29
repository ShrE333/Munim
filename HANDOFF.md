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

## State

Built and passing 20 tests against a local Postgres with fake providers: backend API, WhatsApp flows, call queue and Bolna tools, payments, availability, forecast, assistant, soundbox API, scripts, Dockerfile. The image builds and runs. The face was checked visually at 800x480. The Hindi Vosk model contains "मुनीम".

Read-only check on 2026-11-29: the live Neon database connects and its existing tables match; `munim_` tables are not created yet.

**Not yet verified with real services:** WAHA, Bolna, Sarvam, ElevenLabs, Groq/Grok, Paytm, anything on the Pi (mic, speaker, wake word, kiosk), Flutter build and tests, Easy Panel. On 2026-11-29 all those keys, `PUBLIC_BASE_URL` and `ALLOWED_NUMBERS` were still empty.

Commit commands for `main` were given to the owner. Check `git log`.

## Next, in order

1. Owner fills `backend/.env` (`ALLOWED_NUMBERS`, WAHA, LLM, Sarvam, ElevenLabs, Bolna, Paytm, `SHOP_WHATSAPP_NUMBER`, `UPI_VPA`; set `PAYMENT_DEMO_CONFIRM=true` if demoing without real payment).
2. `python scripts/doctor.py`, fix whatever fails.
3. Deploy (`docs/DEPLOY.md`), `setup_waha.py`, `seed_demo.py`.
4. Bolna agents (`docs/BOLNA_SETUP.md`), one real test call.
5. Pi (`box/README.md`).
6. Flutter wiring, rehearsal, then security items in `docs/ARCHITECTURE.md`.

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
