# Deploying on Easy Panel

WAHA is already running there. The backend is added as one more service in the same project. The soundbox is not deployed: it runs on the Pi and talks to this backend.

## 1. Fill in `backend/.env` on the laptop

Add every key you have. Then test them from the laptop:

```powershell
cd C:\Munim\backend
python -m venv .venv
.\.venv\Scripts\pip install -r requirements.txt
.\.venv\Scripts\python scripts\doctor.py
```

`doctor.py` only reads: it sends no messages and places no calls.

## 2. Create the service

1. Push the `main` branch to GitHub.
2. In your Easy Panel project: **+ Service → App**, name `munim-api`.
3. **Source:** Git repository `https://github.com/ShrE333/Munim.git`, branch `main`, build path `/backend`.
4. **Build:** Dockerfile, file `Dockerfile`.
5. **Environment:** paste the contents of `backend/.env`.
6. **Domains:** add a domain with HTTPS pointing to port **8000**.
7. Set `PUBLIC_BASE_URL` to that `https://` address, then **Deploy**.
8. Keep **one replica**. The call queue runs inside the process.

Optional: mount a volume at `/app/.cache` to keep generated voice files across deploys.

## 3. Check it

Open `https://YOUR-DOMAIN/api/health`. It shows `{"status":"ok"}`. API docs are at `/docs`.

In the service **Console**:

```bash
python scripts/doctor.py
python scripts/setup_waha.py        # points WAHA at this backend (restarts the WhatsApp session)
python scripts/seed_demo.py --phone 98XXXXXXXX --name "Test Customer"
```

- `WAHA_URL` can be WAHA's public address, or the internal one Easy Panel shows for the WAHA service (usually `http://PROJECT_SERVICE:3000`).
- If WAHA already has a global `WHATSAPP_HOOK_URL` variable, remove it so messages arrive once.
- `seed_demo.py` writes sample sales (marked `demo`) into the database. Remove them with `--remove`.

## 4. Who the bot may contact

Set `ALLOWED_NUMBERS` to your test phones. While `ALLOW_ALL_NUMBERS=false`, nobody else gets a reply, message or call. This matters because the bot runs on a personal WhatsApp number, and the database holds sample customers whose numbers may belong to real people.

## 5. Connect the rest

- Calls: [BOLNA_SETUP.md](BOLNA_SETUP.md)
- Soundbox: [../box/README.md](../box/README.md), with `BACKEND_URL` set to your domain
- App: Backend URL = your domain, API key = `ADMIN_API_KEY`

## Redeploying

Push to `main`, then press **Deploy**. Database tables are only ever added, never altered or dropped.
