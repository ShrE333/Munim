# MediAssist: Medicine Availability Assistant

MediAssist answers one question: **"Is this medicine available at the dispensary?"**

A user types a medicine name in a chat window. The backend looks it up in an Excel inventory file, replies with the verified result, logs the inquiry, and raises an alert for the admin when a medicine is unavailable.

The project currently ships with a **web chat UI** (React + Vite) and a **REST API** (FastAPI). A planned next step is to connect it to **WhatsApp using WAHA**. That integration is described step by step in [Part 2](#part-2-whatsapp-integration-with-waha-planned).

> **Disclaimer:** Demo inventory only. MediAssist never gives dosage, treatment, or substitution advice. Availability must be confirmed by dispensary staff.

---

## Table of contents

1. [Part 1: The current project](#part-1-the-current-project)
   - [Features](#features)
   - [Architecture](#architecture)
   - [Project structure](#project-structure)
   - [Prerequisites](#prerequisites)
   - [Setup and run](#setup-and-run)
   - [Inventory file format](#inventory-file-format)
   - [How a chat request works](#how-a-chat-request-works)
   - [API reference](#api-reference)
   - [Database schema](#database-schema)
   - [Known issues and limitations](#known-issues-and-limitations)
2. [Part 2: WhatsApp integration with WAHA (planned)](#part-2-whatsapp-integration-with-waha-planned)
3. [Git workflow](#git-workflow)
4. [Troubleshooting](#troubleshooting)

---

# Part 1: The current project

## Features

- Chat-style interface for checking medicine availability
- Smart matching of medicine names (ignores filler words like "is", "available", "do you have")
- Handles formats like `500mg` and `500 mg` the same way
- Asks a follow-up question when several strengths match (for example, "What strength (mg) do you need?")
- Optional AI-written replies using Groq; works without it using built-in fallback replies
- Every inquiry is logged in SQLite
- Unavailable medicines automatically create an admin alert
- Admin dashboard with inquiry counts, stock alerts, and an inquiries table

## Architecture

```
┌──────────────────┐   HTTP/JSON    ┌────────────────────────┐
│  React frontend  │ ─────────────► │   FastAPI backend      │
│  (Vite, :5173)   │ ◄───────────── │   (Uvicorn, :8000)     │
└──────────────────┘                │                        │
                                    │  inventory_service.py  │──► medicine_inventory.xlsx
                                    │  groq_service.py       │──► Groq API (optional)
                                    │  SQLite (inquiries,    │
                                    │          notifications)│
                                    └────────────────────────┘
```

The key design rule: **the inventory file is the source of truth.** The AI model only phrases the reply. It is told to answer solely from the verified result the backend gives it, and never to add medical advice.

## Project structure

```
Munim/
├── backend/
│   ├── main.py                    # FastAPI app, routes, SQLite setup
│   ├── requirements.txt           # Python dependencies
│   ├── medicine_agent.db          # SQLite database (auto-created)
│   ├── data/
│   │   └── medicine_inventory.xlsx  # Inventory dataset
│   └── services/
│       ├── inventory_service.py   # Reads Excel, matches medicine names
│       └── groq_service.py        # Builds the reply (Groq or fallback)
└── frontend/
    ├── index.html
    ├── package.json
    └── src/
        ├── main.jsx               # React app (User Panel + Admin Panel)
        └── style.css
```

## Prerequisites

| Tool | Version | Used for |
|------|---------|----------|
| Python | 3.10 or newer (3.11 recommended) | Backend |
| Node.js | 18 or newer | Frontend |
| npm | Comes with Node | Frontend packages |
| Groq API key | Optional | AI-written replies. Get one at https://console.groq.com |

## Setup and run

### Step 1: Clone the repository

```bash
git clone https://github.com/ShrE333/Munim.git
cd Munim
git checkout feature-1
```

### Step 2: Set up the backend

```bash
cd backend

# Create and activate a virtual environment
python -m venv venv
# Windows:
venv\Scripts\activate
# macOS / Linux:
source venv/bin/activate

# Install dependencies
pip install -r requirements.txt
```

### Step 3: Create the `.env` file (optional)

Create a file named `.env` inside `backend/`:

```env
GROQ_API_KEY=your_groq_api_key_here
GROQ_MODEL=openai/gpt-oss-20b
```

- If `GROQ_API_KEY` is missing, the app still works and uses plain built-in replies.
- `GROQ_MODEL` is optional. The default is `openai/gpt-oss-20b`.
- **Never commit `.env`.** It must be listed in `.gitignore`.

### Step 4: Start the backend

From inside `backend/`:

```bash
uvicorn main:app --reload --port 8000
```

Check it works by opening http://localhost:8000/api/health. You should see `{"status":"ok"}`.
FastAPI also gives you interactive API docs at http://localhost:8000/docs.

### Step 5: Start the frontend

Open a **second terminal**:

```bash
cd frontend
npm install
npm run dev
```

Open http://localhost:5173 in your browser.

### Step 6: Try it

1. In the **User Panel**, type: `Is Paracetamol 500 mg available?`
2. If several strengths exist, the bot asks which one you need. Reply with a number like `500`.
3. Switch to the **Admin Panel** to see logged inquiries and any stock alerts.

> The frontend calls the backend at `http://localhost:8000/api` (set at the top of `frontend/src/main.jsx`), and the backend only allows requests from `http://localhost:5173` (CORS in `backend/main.py`). If you change a port, update both.

## Inventory file format

The inventory lives at `backend/data/medicine_inventory.xlsx`. The first row must contain these exact column headers:

| Column | Example | Meaning |
|--------|---------|---------|
| `Medicine Name` | `Paracetamol 500 mg Tablet` | Full name including strength |
| `Mfg Date` | `2025-01-15` | Manufacturing date |
| `Exp. Date` | `2027-01-14` | Expiry date |
| `Available` | `Yes` / `No` | Anything other than `Yes` counts as unavailable |

The file is re-read on every lookup, so you can edit it while the server is running and changes apply immediately.

### How medicine matching works (`inventory_service.py`)

1. The user's text is lowercased and normalized. `500mg` becomes `500 mg`, and punctuation is removed.
2. **Stop words** such as "is", "available", "do", "you", "have", "please" are removed.
3. **Dosage-form words** such as "tablet", "syrup", "capsule" are removed from both the query and the inventory names, so they never block a match.
4. A medicine matches when **all remaining query words appear in the medicine's name words**.
5. Outcomes:
   - **No match:** returns `None` (treated as "not found / unverified").
   - **One match:** returns that medicine.
   - **Several matches, one exact:** returns the exact one.
   - **Several matches, none exact:** returns `ambiguous: true` with a list of suggestions, and the user is asked for a strength.

## How a chat request works

The frontend sends each message to `POST /api/chat`. The flow in `main.py`:

1. Reject an empty query with `400`.
2. If the client sent a `pending` value (from an earlier "which strength?" question), combine it with the new text, for example `"Paracetamol"` + `"500"` becomes `"Paracetamol 500"`, and look that up. If nothing matches, try the new text on its own, in case the user changed the subject.
3. If the lookup is ambiguous, reply with the strength options and `needs_strength: true`. **Nothing is logged yet.**
4. Otherwise, build the reply (`make_reply`), decide the availability status, and save the inquiry.
5. If the medicine was found but is unavailable, also create an `UNREAD` admin notification.
6. Return the reply and metadata.

### Reply generation (`groq_service.py`)

- **With a Groq key:** the verified inventory result is sent to the model with a strict system prompt (polite, brief, no dosage or treatment or substitution advice, say so if unverified). Temperature is `0.2` for consistent answers.
- **Without a Groq key:** one of three fixed replies is used: available, unavailable (with a note that the inquiry was recorded), or not found.

## API reference

Base URL: `http://localhost:8000`

### `GET /api/health`

Health check. Use it to confirm the server is running.

**Response `200`**
```json
{ "status": "ok" }
```

---

### `POST /api/chat`

The main endpoint. Takes a user message, checks inventory, logs the inquiry, and returns a reply.

**Request body**
```json
{
  "query": "Is Paracetamol 500 mg available?",
  "pending": null
}
```

| Field | Type | Description |
|-------|------|-------------|
| `query` | string (required) | The user's message |
| `pending` | string or null | The `base_query` returned by a previous response that had `needs_strength: true`. Send it back with the user's follow-up answer. |

**Response `200`: medicine found**
```json
{
  "reply": "Yes, Paracetamol 500 mg Tablet is listed as available. Please confirm with dispensary staff before visiting.",
  "needs_strength": false,
  "medicine": {
    "found": true,
    "ambiguous": false,
    "medicine_name": "Paracetamol 500 mg Tablet",
    "mfg_date": "2025-01-15",
    "exp_date": "2027-01-14",
    "available": true
  },
  "availability": "AVAILABLE",
  "inquiry_id": 12
}
```

**Response `200`: several strengths match**
```json
{
  "reply": "What strength (mg) do you need? Available options: Paracetamol 500 mg Tablet, Paracetamol 650 mg Tablet",
  "needs_strength": true,
  "base_query": "Paracetamol",
  "medicine": null,
  "availability": "UNKNOWN",
  "inquiry_id": null
}
```

`availability` is one of `AVAILABLE`, `UNAVAILABLE` (found but out of stock), or `UNKNOWN` (not in the inventory).

**Errors:** `400` if `query` is empty.

---

### `GET /api/admin/notifications`

Returns all stock alerts, newest first. An alert is created every time someone asks about a medicine that is in the inventory but marked unavailable.

**Response `200`**
```json
[
  {
    "id": 3,
    "inquiry_id": 14,
    "medicine_name": "Amoxicillin 250 mg Capsule",
    "message": "Amoxicillin 250 mg Capsule is unavailable. Review stock and consider ordering.",
    "status": "UNREAD",
    "created_at": "2026-11-28T09:30:00+00:00"
  }
]
```

---

### `GET /api/admin/inquiries`

Returns every logged inquiry, newest first.

**Response `200`**
```json
[
  {
    "id": 14,
    "medicine_name": "Amoxicillin 250 mg Capsule",
    "user_query": "Is Amoxicillin 250 available?",
    "availability": "UNAVAILABLE",
    "created_at": "2026-11-28T09:30:00+00:00"
  }
]
```

---

### `PATCH /api/admin/notifications/{notification_id}`

Marks an alert as reviewed.

**Response `200`**
```json
{ "status": "REVIEWED" }
```

**Errors:** `404` if the notification ID does not exist.

## Database schema

SQLite file: `backend/medicine_agent.db`. Tables are created automatically on startup.

**`inquiries`**

| Column | Type | Notes |
|--------|------|-------|
| `id` | INTEGER, PK | Auto-increment |
| `medicine_name` | TEXT | Matched name, or the raw text if not found |
| `user_query` | TEXT | What the user asked |
| `availability` | TEXT | `AVAILABLE`, `UNAVAILABLE`, or `UNKNOWN` |
| `created_at` | TEXT | UTC ISO timestamp |

**`notifications`**

| Column | Type | Notes |
|--------|------|-------|
| `id` | INTEGER, PK | Auto-increment |
| `inquiry_id` | INTEGER | Links to `inquiries.id` |
| `medicine_name` | TEXT | |
| `message` | TEXT | Alert text shown to the admin |
| `status` | TEXT | `UNREAD` (default) or `REVIEWED` |
| `created_at` | TEXT | UTC ISO timestamp |

## Known issues and limitations

Fix these before going to production, and **especially before the WhatsApp integration**.

1. **`.env` loads too late.** In `backend/main.py`, `load_dotenv(...)` runs *after* `from services.groq_service import make_reply`. The Groq client is created when that module is imported, so it can miss the key from `.env` and silently fall back to plain replies. Fix: move the `load_dotenv(...)` line (and its imports) above the `services` imports.
2. **Conversation state lives in the browser.** The "which strength?" follow-up works because the frontend stores `pending`. WhatsApp has no such frontend, so the server must remember this per user (see Part 2).
3. **No authentication.** The admin endpoints are open to anyone who can reach the server.
4. **Duplicate alerts.** Every repeat question about the same unavailable medicine creates a new alert.
5. **CORS is hard-coded** to `http://localhost:5173`, and the frontend API URL is hard-coded to `http://localhost:8000`.
6. **Excel is re-read on every request.** Fine for a small dataset, slow for a large one.
7. **Only the "mg" flow is supported** for follow-ups. The prompt says "What strength (mg)", which is wrong for syrups or creams.

---

# Part 2: WhatsApp integration with WAHA (planned)

> **Status: not implemented yet.** This part is a step-by-step plan for connecting MediAssist to WhatsApp. Nothing in it exists in the code today.

## What is WAHA?

**WAHA (WhatsApp HTTP API)** is a self-hosted service that lets you send and receive WhatsApp messages through a simple HTTP API. It runs as a Docker container, you link it to a WhatsApp account by scanning a QR code, and then:

- **Incoming messages** are pushed to your backend via a **webhook** (an HTTP POST).
- **Outgoing messages** are sent by calling WAHA's HTTP API from your backend.

> **Warning:** WAHA's default engines use the unofficial WhatsApp Web protocol. Use a **dedicated or test number**, not your personal one. WhatsApp can restrict numbers that behave like bots. For a production deployment, consider the official WhatsApp Business Cloud API.

## Target architecture

```
 WhatsApp user
      │  1. sends "Paracetamol 500"
      ▼
 ┌───────────┐  2. webhook POST   ┌───────────────────────────┐
 │   WAHA    │ ─────────────────► │  FastAPI backend          │
 │ (Docker,  │                    │  POST /api/waha/webhook   │
 │  :3000)   │ ◄───────────────── │   • runs inventory lookup │
 └───────────┘  4. POST /api/     │   • logs inquiry          │
      │            sendText       │   • remembers chat state  │
      │ 5. reply                  └───────────────────────────┘
      ▼                                     │ 3. same logic as /api/chat
 WhatsApp user
```

The existing lookup, logging, and alert logic is reused. Only a new "front door" (the webhook) and a new "back door" (sending the reply through WAHA) are added.

## Step-by-step

### Step 1: Fix the prerequisites

Before starting, make sure these from [Known issues](#known-issues-and-limitations) are handled:

- Move `load_dotenv()` above the service imports.
- Decide where the per-user "pending strength" state will live (Step 5).

### Step 2: Run WAHA with Docker

Install [Docker](https://docs.docker.com/get-docker/), then run:

```bash
docker pull devlikeapro/waha
docker run -it --rm -p 3000:3000/tcp --name waha devlikeapro/waha
```

On first start, WAHA prints the dashboard login and an API key in the logs. Save them. Check the current WAHA docs at https://waha.devlike.pro for the latest image names and options, since they change between versions.

- Dashboard: http://localhost:3000/dashboard
- Swagger API docs: http://localhost:3000

### Step 3: Link a WhatsApp number

1. Open the WAHA dashboard.
2. Start the session named **`default`**.
3. A QR code appears. On the phone: **WhatsApp → Settings → Linked devices → Link a device**, then scan it.
4. The session status becomes `WORKING`.

### Step 4: Tell WAHA where to send incoming messages

Point WAHA's webhook at the backend. The easiest way is through environment variables when starting the container:

```bash
docker run -it --rm -p 3000:3000/tcp --name waha \
  -e WHATSAPP_HOOK_URL=http://host.docker.internal:8000/api/waha/webhook \
  -e WHATSAPP_HOOK_EVENTS=message \
  -e WAHA_API_KEY=choose_a_secret_key \
  devlikeapro/waha
```

Notes:

- `host.docker.internal` lets the container reach your machine's port 8000 on Windows and macOS. On Linux, add `--add-host=host.docker.internal:host-gateway`, or put both services in one Docker Compose network and use the service name instead.
- `WHATSAPP_HOOK_EVENTS=message` subscribes only to incoming messages.
- Variable names can differ between WAHA versions. Verify against the WAHA docs.

### Step 5: Add server-side conversation memory

On the web UI, the browser remembers `pending`. On WhatsApp, the **backend** must remember it per phone number. The simplest approach is an in-memory dictionary (it resets when the server restarts):

```python
# backend/main.py
pending_by_chat: dict[str, str] = {}   # chatId -> base_query awaiting a strength
```

For production, store this in a SQLite table or Redis with an expiry (for example 10 minutes).

### Step 6: Refactor the chat logic into a reusable function

Move the body of `chat()` into a function that takes `(query, pending)` and returns the response dict. Both the web endpoint and the WhatsApp webhook then call it, so behavior stays identical:

```python
def handle_chat(query: str, pending: str | None = None) -> dict:
    ...  # the existing logic from POST /api/chat, returning the same dict

@app.post("/api/chat")
def chat(req: ChatRequest):
    if not req.query.strip():
        raise HTTPException(400, "Please enter a medicine name or question.")
    return handle_chat(req.query, req.pending)
```

### Step 7: Add the webhook endpoint

Add the endpoint that WAHA calls for every incoming message:

```python
import os
import httpx
from fastapi import Request

WAHA_URL = os.getenv("WAHA_URL", "http://localhost:3000")
WAHA_API_KEY = os.getenv("WAHA_API_KEY", "")
WAHA_SESSION = os.getenv("WAHA_SESSION", "default")

@app.post("/api/waha/webhook")
async def waha_webhook(request: Request):
    body = await request.json()

    # Only handle incoming messages
    if body.get("event") != "message":
        return {"ok": True}

    msg = body.get("payload", {})
    chat_id = msg.get("from", "")          # e.g. "919876543210@c.us"
    text = (msg.get("body") or "").strip()

    # Ignore our own messages, group chats, and empty messages
    if msg.get("fromMe") or not text or chat_id.endswith("@g.us"):
        return {"ok": True}

    result = handle_chat(text, pending_by_chat.get(chat_id))

    # Remember or clear the follow-up state for this user
    if result.get("needs_strength"):
        pending_by_chat[chat_id] = result["base_query"]
    else:
        pending_by_chat.pop(chat_id, None)

    await send_whatsapp(chat_id, result["reply"])
    return {"ok": True}


async def send_whatsapp(chat_id: str, text: str):
    async with httpx.AsyncClient(timeout=15) as client:
        await client.post(
            f"{WAHA_URL}/api/sendText",
            headers={"X-Api-Key": WAHA_API_KEY},
            json={"session": WAHA_SESSION, "chatId": chat_id, "text": text},
        )
```

Add `httpx` to `requirements.txt` and run `pip install -r requirements.txt` again.

> The payload shape (`event`, `payload.from`, `payload.body`, `payload.fromMe`) matches WAHA's documented message event, but confirm it against your WAHA version by logging `body` once while testing.

### Step 8: Extend `.env`

```env
GROQ_API_KEY=your_groq_api_key_here
GROQ_MODEL=openai/gpt-oss-20b

WAHA_URL=http://localhost:3000
WAHA_API_KEY=choose_a_secret_key
WAHA_SESSION=default
```

### Step 9: Test end to end

1. Start the backend: `uvicorn main:app --reload --port 8000`
2. Start WAHA (Step 4) and confirm the session is `WORKING`.
3. From **another** phone, send a WhatsApp message to the linked number: `Is Paracetamol available?`
4. You should get a reply within a few seconds. If several strengths exist, reply with `500` and the bot completes the lookup.
5. Open the web Admin Panel. The WhatsApp inquiries appear alongside web ones.

To test the webhook without WhatsApp, simulate WAHA with curl:

```bash
curl -X POST http://localhost:8000/api/waha/webhook \
  -H "Content-Type: application/json" \
  -d '{"event":"message","session":"default","payload":{"from":"911234567890@c.us","fromMe":false,"body":"Paracetamol"}}'
```

### Step 10: Harden it before real use

- **Secure the webhook.** Have WAHA send a secret header (or HMAC) and reject requests that do not carry it.
- **Protect the admin endpoints** with a login or API key.
- **Never expose WAHA's port 3000 publicly.** Keep it on a private network and only expose the backend.
- **Store the phone number** (hashed, if privacy matters) in the `inquiries` table, so admins can see which WhatsApp user asked.
- **Rate limit** per phone number to avoid spam loops.
- **Expire `pending` state** so a stale "which strength?" does not hijack a later message.
- **Run both services with Docker Compose** so they start together and share a network.
- **Deploy with HTTPS** if the backend is hosted remotely (WAHA reaches it over the public URL, or over a private network).

### Optional Docker Compose example

```yaml
services:
  waha:
    image: devlikeapro/waha
    ports:
      - "3000:3000"
    environment:
      - WHATSAPP_HOOK_URL=http://backend:8000/api/waha/webhook
      - WHATSAPP_HOOK_EVENTS=message
      - WAHA_API_KEY=choose_a_secret_key
    volumes:
      - waha_sessions:/app/.sessions   # keeps the WhatsApp login across restarts

  backend:
    build: ./backend
    ports:
      - "8000:8000"
    env_file: ./backend/.env
    environment:
      - WAHA_URL=http://waha:3000

volumes:
  waha_sessions:
```

This needs a `backend/Dockerfile`, which is not part of the project yet.

## What changes and what stays the same

| Area | Change |
|------|--------|
| Inventory lookup (`inventory_service.py`) | **No change** |
| Reply generation (`groq_service.py`) | **No change** |
| `POST /api/chat` | Logic moved to `handle_chat()`, behavior identical |
| New: `POST /api/waha/webhook` | Receives WhatsApp messages from WAHA |
| New: `send_whatsapp()` | Sends the reply back through WAHA |
| New: `pending_by_chat` | Server-side memory for the strength follow-up |
| Admin panel | Works as is |

---

# Git workflow

This project is developed on the `feature-1` branch.

```bash
git checkout feature-1
git add .
git commit -m "Describe your change"
git push
```

Make sure `.gitignore` includes `.env`, `node_modules/`, `__pycache__/`, `venv/`, and (if you do not want to share local data) `backend/medicine_agent.db`.

---

# Troubleshooting

| Problem | Likely cause and fix |
|---------|----------------------|
| Frontend shows "Backend not reachable. Start FastAPI at localhost:8000." | Backend is not running, or is on a different port. Start it with `uvicorn main:app --reload --port 8000`. |
| Browser console shows a CORS error | The frontend is not running on `http://localhost:5173`. Update `allow_origins` in `backend/main.py`. |
| `ModuleNotFoundError` when starting the backend | Virtual environment not activated, or `pip install -r requirements.txt` was not run. |
| Replies are always the plain fallback text | `GROQ_API_KEY` is not loaded. See [Known issue 1](#known-issues-and-limitations). |
| Every medicine says "couldn't verify" | Column headers in the Excel file do not match exactly (`Medicine Name`, `Mfg Date`, `Exp. Date`, `Available`). |
| `FileNotFoundError` for the Excel file | Make sure `backend/data/medicine_inventory.xlsx` exists. |
| WhatsApp: no reply arrives | Check that the WAHA session is `WORKING`, the webhook URL is reachable from the container, and the backend logs show the incoming POST. |
| WhatsApp: bot replies to itself in a loop | The `fromMe` check is missing in the webhook. |
| WAHA session logs out after restart | Mount a volume for WAHA's sessions folder (see the Compose example). |

---

*Demo inventory only · Not medical advice*