# MediAssist — Medicine Availability Agent (starter)

A starter app with a React User/Admin panel, FastAPI backend, Excel inventory lookup, Groq-powered conversational replies, SQLite inquiry history and notifications for unavailable medicines.

## Prerequisites
- Python 3.10+
- Node.js 18+
- A Groq API key (optional for local fallback responses; AI replies require it)

## Backend setup (Windows PowerShell)
```powershell
cd backend
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
Copy-Item .env.example .env
# Edit .env and paste your Groq key
uvicorn main:app --reload
```
Backend runs at http://localhost:8000; Swagger at http://localhost:8000/docs.

## Frontend setup (new terminal)
```powershell
cd frontend
npm install
npm run dev
```
Open the Vite URL (normally http://localhost:5173). Switch between User Panel and Admin Panel using the navigation buttons.

## Behavior
- User asks about a medicine; backend searches Excel data.
- Groq generates a response using verified inventory facts (if key configured).
- Every inquiry is recorded in SQLite.
- If a matched medicine is marked unavailable, an admin notification is created.
- Admin can view alerts and mark them reviewed.

## Important limitations before deployment
- This is a demo, not a production system. Admin panel is not protected by authentication yet; add authentication and authorization before exposing it publicly.
- Dataset contains synthetic records; do not treat it as actual pharmacy inventory.
- Matching is simple name/substring matching. Ambiguous matches need a disambiguation workflow.
- Expiry dates are included in lookup data but this starter does not yet automatically block expired stock; implement stock/expiry-aware logic and confirm data before operational use.
- Notifications are stored and appear when admin refreshes the panel; live push notifications can be added with WebSockets.
- Avoid collecting unnecessary personal information. No user identity is collected in this starter.
