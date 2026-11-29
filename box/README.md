# Munim soundbox (Raspberry Pi 5)

A face on the screen, a voice you can talk to, and spoken announcements. Live call audio is never played.

## 1. Copy to the Pi

From the project folder on the laptop, replacing `USER` and `PI_IP`:

```powershell
scp -r box USER@PI_IP:~/munim-box
```

`box/.env` is copied too and already holds the box key.

## 2. Install (on the Pi)

```bash
cd ~/munim-box
bash install.sh
nano .env          # set BACKEND_URL to the deployed backend, e.g. https://munim-api.xxxx.easypanel.host
```

## 3. Bluetooth speaker

Use the Bluetooth icon on the desktop, or:

```bash
bluetoothctl
# scan on, then: pair XX:XX..., trust XX:XX..., connect XX:XX..., exit
wpctl status                 # find the speaker's number under Sinks
wpctl set-default NUMBER
```

## 4. Test and run

```bash
bash run.sh --list-devices      # find the USB microphone; put its name in MIC_DEVICE if needed
bash run.sh --test-audio        # you should hear yourself
bash run.sh --say "today sales" # checks the connection to the backend
bash run.sh                     # start listening
bash kiosk.sh                   # second terminal: show the face
bash autostart.sh               # optional: start on every boot
```

## Talking to Munim

Say **"Munim"** and your request, in one breath or after the reply. Tapping the screen also starts listening.
After an answer Munim keeps listening for a few seconds, so you can ask follow-up questions.

| Say | Munim does |
|---|---|
| "Munim, show 100 rupees khata QR" | Shows the QR |
| "Munim, aaj ka dhanda kitna hua?" | Today's collection |
| "What do we need to order for next month?" | Stock and demand advice |
| "Predict next month's sales" | Forecast |
| "Approve the khata" | Approves the waiting request |
| "Paracetamol will take 2 days" | Answers the customer |
| "Execute the queue" / "Call Ramesh" | Places calls one by one |
| "Turn on automatic mode" | Daily automatic queue |
| "Switch to medical mode" / "Switch to kirana mode" | Changes the shop type, also in the app |
| "What stock do we need for next month and the festivals?" | Order suggestions on screen |
| "Show 100 rupees khata QR for Ramesh" (or a phone number) | QR on screen, link sent on WhatsApp |
| "Show payment QR for Ramesh" | Payment QR for the amount due, link sent on WhatsApp |
| "Ramesh has paid" | Records the payment you received, also after the customer reports it |

When a customer asks for something not in stock, Munim says so, shows it on screen and listens for your answer.

Tap the screen while Munim is speaking to interrupt it. A short beep means it is listening, a lower one means it heard you.

You can also say "Call Vishal", "Call 98XXXXXXXX and say the order is ready" (a new number is read back and needs your "yes"), or "Which medicines are running low?".

## Settings in `.env`

| Name | Meaning |
|---|---|
| `WAKE_MODE` | `vosk` (offline), `cloud` (server checks for "Munim"; uses speech credit on every sentence), `keyboard` (tap or Enter only) |
| `WAKE_WORDS` | Spellings the offline model listens for |
| `MIC_DEVICE` | Part of the microphone name, or its number |
| `MOUTH_DELAY_MS` | Raise it if the mouth moves before the sound (Bluetooth delay). Default 200 |
| `MIN_SPEECH_LEVEL` | Raise it in a noisy room. Default 220 |
| `FOLLOW_UP` | `false` to require "Munim" every time |

## If something fails

| Problem | Try |
|---|---|
| Does not wake on "Munim" | Tap the screen to confirm the rest works, then set `WAKE_MODE=cloud` |
| No sound | `wpctl status`, choose the speaker, then `--test-audio` |
| "Offline" on screen | Check `BACKEND_URL`, `BOX_API_KEY` and the Pi's internet |
| Robotic voice | The backend has no working Sarvam or ElevenLabs key |
