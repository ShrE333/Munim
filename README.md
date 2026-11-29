# Munim

An assistant for small shops, built for the Paytm AI hackathon.

- **Khata:** the customer scans a QR, sends a WhatsApp message, and the shopkeeper approves the entry.
- **Collections:** overdue credit is called one customer at a time, with a payment link sent on WhatsApp during the call.
- **Availability:** WhatsApp questions answered from medical shop stock, or by asking the shopkeeper, with arrival reminders.
- **Soundbox:** a Raspberry Pi with an animated face that you can talk to.

## Folders

| Folder | What it is |
|---|---|
| `backend/` | FastAPI service: API, WhatsApp, calls, payments, assistant |
| `app/` | Flutter merchant app (the admin panel) |
| `box/` | Raspberry Pi soundbox |
| `frontend/` | The first web page; only its stock check still works |
| `docs/` | [Setup guide](docs/SETUP_GUIDE.md), [Architecture](docs/ARCHITECTURE.md), [Deploy](docs/DEPLOY.md), [Bolna](docs/BOLNA_SETUP.md), [App changes](docs/APP_CHANGES.md) |

## Run the backend locally

```powershell
cd backend
python -m venv .venv
.\.venv\Scripts\pip install -r requirements.txt
Copy-Item .env.example .env      # skip if .env already exists; then fill it in
.\.venv\Scripts\python scripts\doctor.py
.\.venv\Scripts\uvicorn main:app --port 8000
```

Starting it adds any missing tables to the database in `DATABASE_URL`. Run only **one** backend against a database at a time, or two schedulers will compete for the same call queue.

## Tests

They use a throwaway local database, never the real one.

```powershell
docker run -d --rm --name munim-test-pg -e POSTGRES_PASSWORD=test -e POSTGRES_DB=munim -p 55432:5432 postgres:16-alpine
cd backend
.\.venv\Scripts\pip install -r requirements-dev.txt
.\.venv\Scripts\python -m pytest
docker stop munim-test-pg
```

## Secrets

Keys live in `backend/.env` and `box/.env`, which git ignores. Never commit them.
