# Setup guide, start to finish

Do the steps in order. Steps 6, 7 and 8 can be done in parallel by different people.

```
1 Commit → 2 Keys → 3 Test keys → 4 Deploy → 5 Connect WhatsApp → 6 Calls → 7 Soundbox → 8 App → 9 Rehearse
```

## 1. Commit and push

```powershell
cd C:\Munim
git switch -c main
git add -A
git status
git commit -m "Add backend, soundbox and latest app"
git push -u origin main
```

`git status` must not list a `.env` file. If the push is refused, the repository owner has to give your GitHub account write access.

## 2. Fill in the keys

```powershell
notepad C:\Munim\backend\.env
```

No quotes and no spaces around `=`. Already filled: database, the three internal keys, defaults.

| Setting | What to put | Where to get it |
|---|---|---|
| `ALLOWED_NUMBERS` | Test phones, comma separated: `9198XXXXXXXX,9197XXXXXXXX` | Your team's phones |
| `SHOP_WHATSAPP_NUMBER` | The number linked on WAHA, with 91 | |
| `OWNER_PHONE` | Optional: a second shopkeeper phone for alerts | |
| `WAHA_URL`, `WAHA_API_KEY` | WAHA address and its API key | Easy Panel, WAHA service, Domains and Environment |
| `LLM_API_KEY` | `gsk_...` or `xai-...` | console.groq.com or console.x.ai |
| `SARVAM_API_KEY` | Required for spoken commands | dashboard.sarvam.ai |
| `ELEVENLABS_API_KEY`, `ELEVENLABS_VOICE_ID` | Key and one voice id | elevenlabs.io, API keys and Voices |
| `BOLNA_API_KEY`, `BOLNA_AGENT_ID`, `BOLNA_REMINDER_AGENT_ID` | From step 6 | Your Bolna teammate |
| `BOLNA_FROM_NUMBER` | Only if the Bolna account owns a number | |
| `PAYTM_MID`, `PAYTM_KEY` | Test keys | Paytm business dashboard, developer settings |
| `UPI_VPA` | Shop UPI id, such as `name@paytm` | |
| `PAYMENT_DEMO_CONFIRM` | `true` to show the demo "mark as paid" button | |

For rehearsals only: `CALL_COOLDOWN_HOURS=0` and `WEEKLY_CALL_CAP=20`. Calls go out only from `CALL_WINDOW_START` to `CALL_WINDOW_END` (8 to 19, India time); widen it if you test or present in the evening, and only with your own phones allowed.

You can deploy before every key is ready. Missing services stay off; add them later and redeploy.

## 3. Test the keys on the laptop

```powershell
cd C:\Munim\backend
python -m venv .venv
.\.venv\Scripts\pip install -r requirements.txt
.\.venv\Scripts\python scripts\doctor.py
```

Each line shows `[ ok ]`, `[skip]` or `[FAIL]`. Fix failures before going on. A webhook warning is expected until step 5. Do **not** start the backend locally once the cloud one runs.

## 4. Deploy on Easy Panel

1. Open the project that holds WAHA. **+ Service → App**, name `munim-api`.
2. **Source:** Git, `https://github.com/ShrE333/Munim.git`, branch `main`, build path `/backend`.
3. **Build:** Dockerfile.
4. **Domains:** add one with HTTPS, port **8000**. Copy the address.
5. In `backend\.env` set `PUBLIC_BASE_URL=https://that-address` (no slash at the end).
6. **Environment:** paste the whole file. **Deploy.** Keep one replica.
7. Open `https://that-address/api/health`. Expect `{"status":"ok"}`.

After any change to Environment, press **Deploy** again.

## 5. Connect WhatsApp and add demo data

In the `munim-api` service **Console**:

```bash
python scripts/doctor.py
python scripts/setup_waha.py
python scripts/seed_demo.py --phone 98XXXXXXXX --name "Test Customer"
```

- `setup_waha.py` restarts the WhatsApp session for a few seconds and replaces its webhook.
- `seed_demo.py` adds 90 days of sample sales, sample stock quantities and one overdue customer. The phone must be in `ALLOWED_NUMBERS`.

Set the shop (or use the app later). In PowerShell, with your address and `ADMIN_API_KEY`:

```powershell
$h = @{ "X-API-Key" = "PASTE_ADMIN_API_KEY" }
Invoke-RestMethod -Method Patch -Uri "https://YOUR-ADDRESS/api/shop" -Headers $h -ContentType "application/json" -Body '{"name":"Sharma General Store","type":"kirana","toleranceDays":30,"language":"Hindi","openTime":"09:00","closeTime":"21:00"}'
```

**Check:** from a test phone, send `KHATA 50` to the shop number. You should get a reply about approval.

## 6. Calls (Bolna teammate)

Follow [BOLNA_SETUP.md](BOLNA_SETUP.md):

1. Create both agents and test them in the Bolna dashboard.
2. Add both tools, using the deployed address and `WEBHOOK_SECRET`.
3. Set the webhook address.
4. Send back the API key and agent ids. Add them to Environment and **Deploy**.

## 7. Soundbox (Raspberry Pi)

On the Pi, note `whoami` and `hostname -I`. On the laptop:

```powershell
cd C:\Munim
scp -r box USER@PI_IP:~/munim-box
```

On the Pi:

```bash
cd ~/munim-box
bash install.sh                 # needs internet, takes a few minutes
```

Bluetooth speaker: pair it from the desktop Bluetooth icon, then make it the output:

```bash
wpctl status                    # find the speaker's number under Sinks
wpctl set-default NUMBER
bash run.sh --list-devices      # note the USB microphone name
nano .env                       # BACKEND_URL=https://YOUR-ADDRESS   (MIC_DEVICE=part of the name, if needed)
bash run.sh --test-audio        # speak, then hear yourself
bash run.sh --say "today sales" # proves the server connection
bash run.sh                     # leave running
```

Second terminal: `bash kiosk.sh` shows the face. When both work, stop them (Ctrl+C) and run `bash autostart.sh` to start on every boot.

`BOX_API_KEY` in the Pi's `.env` must equal the one on the server. It already does if you pasted `backend\.env` into Easy Panel.

To copy later code changes without overwriting the Pi's settings:

```powershell
scp -r box/boxlib box/face box/munim_box.py box/run.sh box/kiosk.sh USER@PI_IP:~/munim-box/
```

## 8. Flutter app (Jujhar)

```bash
git fetch && git switch main
cd app
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

Install the APK, then **Profile → Developer settings**: Backend URL = the deployed address, API key = `ADMIN_API_KEY`. Uninstall any older build first, because it writes straight into the database. See [APP_CHANGES.md](APP_CHANGES.md) for the open item.

## 9. Rehearse

Use a phone that is **not** the shop's WhatsApp number.

| # | Do | Expect |
|---|---|---|
| 1 | "Munim, show 100 rupees khata QR" | QR on the box |
| 2 | Scan it and send the message | Box and app ask for approval |
| 3 | "Approve the khata" or tap Approve | Customer gets a receipt |
| 4 | WhatsApp: "Is urad dal 100 g available?" | You are asked |
| 5 | "Yes, urad dal is available" | Customer gets the answer |
| 6 | Change shop type to `medical`; ask for a medicine you do not stock; answer "it will take 2 days" | Customer gets the date |
| 7 | "Aaj ka dhanda kitna hua?" | Today's collection |
| 8 | "What should we order next month?" then "Predict next month's sales" | Advice and forecast |
| 9 | "Execute the queue" | Test phone rings, link arrives during the call |
| 10 | Pay, or tap the demo button | Box announces the payment; app shows the call |

After a customer promises a date, they are not called again until it passes. Keep a second test number for another call rehearsal.

## If something fails

| Problem | Check |
|---|---|
| No WhatsApp reply | Number in `ALLOWED_NUMBERS`; `setup_waha.py` run; WAHA session `WORKING`; service logs |
| Queue says it cannot call | Read the reason shown: hours, consent, allowed list, promise or limit |
| Call fails | The error on the call in the app; Bolna balance, agent id, number |
| Link does not open | `PUBLIC_BASE_URL` is the public https address |
| Box shows "Offline" | `BACKEND_URL`, `BOX_API_KEY`, Pi internet |
| Box does not wake | Tap the screen; if that works, set `WAKE_MODE=cloud` |
| Mouth moves before the voice | Raise `MOUTH_DELAY_MS` |
| Only simple commands understood | `LLM_API_KEY` missing or failing |
