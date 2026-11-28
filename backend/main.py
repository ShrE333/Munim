from pathlib import Path
import sqlite3
from datetime import datetime, timezone
from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
from services.inventory_service import lookup_medicine
from services.groq_service import make_reply

load_dotenv(Path(__file__).parent / ".env")
DB_PATH = Path(__file__).parent / "medicine_agent.db"
app = FastAPI(title="Medicine Availability Agent")
app.add_middleware(CORSMiddleware, allow_origins=["http://localhost:5173"], allow_credentials=True, allow_methods=["*"], allow_headers=["*"])

def db():
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    return conn

with db() as conn:
    conn.execute("CREATE TABLE IF NOT EXISTS inquiries (id INTEGER PRIMARY KEY AUTOINCREMENT, medicine_name TEXT, user_query TEXT, availability TEXT, created_at TEXT)")
    conn.execute("CREATE TABLE IF NOT EXISTS notifications (id INTEGER PRIMARY KEY AUTOINCREMENT, inquiry_id INTEGER, medicine_name TEXT, message TEXT, status TEXT DEFAULT 'UNREAD', created_at TEXT)")

class ChatRequest(BaseModel):
    query: str
    pending: str | None = None

@app.get("/api/health")
def health():
    return {"status": "ok"}


@app.post("/api/chat")
def chat(req: ChatRequest):
    if not req.query.strip():
        raise HTTPException(400, "Please enter a medicine name or question.")

    # If we previously asked "what mg?", combine the earlier medicine with this answer
    lookup_text = req.query
    result = None
    if req.pending:
        combined = f"{req.pending} {req.query}"
        result = lookup_medicine(combined)
        lookup_text = combined
        if result is None:
            # maybe the user started a brand-new question instead
            result = lookup_medicine(req.query)
            if result is not None:
                lookup_text = req.query
    else:
        result = lookup_medicine(req.query)

    # Several strengths/variants -> ask the user, don't log an inquiry yet
    if result and result.get("ambiguous"):
        return {
            "reply": "What strength (mg) do you need? Available options: "
                     + ", ".join(result["suggestions"]),
            "needs_strength": True,
            "base_query": lookup_text,
            "medicine": None,
            "availability": "UNKNOWN",
            "inquiry_id": None,
        }

    reply = make_reply(lookup_text, result)
    medicine = result["medicine_name"] if result else lookup_text.strip()
    availability = (
        "AVAILABLE" if result and result["available"]
        else "UNAVAILABLE" if result
        else "UNKNOWN"
    )
    now = datetime.now(timezone.utc).isoformat()

    with db() as conn:
        cur = conn.execute(
            "INSERT INTO inquiries (medicine_name, user_query, availability, created_at) VALUES (?, ?, ?, ?)",
            (medicine, lookup_text, availability, now),
        )
        inquiry_id = cur.lastrowid

        if result and not result["available"]:
            conn.execute(
                "INSERT INTO notifications (inquiry_id, medicine_name, message, status, created_at) VALUES (?, ?, ?, ?, ?)",
                (inquiry_id, medicine,
                 f"{medicine} is unavailable. Review stock and consider ordering.",
                 "UNREAD", now),
            )

    return {
        "reply": reply,
        "needs_strength": False,
        "medicine": result,
        "availability": availability,
        "inquiry_id": inquiry_id,
    }


@app.get("/api/admin/notifications")
def notifications():
    with db() as conn:
        rows = conn.execute("SELECT * FROM notifications ORDER BY id DESC").fetchall()
    return [dict(r) for r in rows]

@app.get("/api/admin/inquiries")
def inquiries():
    with db() as conn:
        rows = conn.execute("SELECT * FROM inquiries ORDER BY id DESC").fetchall()
    return [dict(r) for r in rows]

@app.patch("/api/admin/notifications/{notification_id}")
def update_notification(notification_id: int):
    with db() as conn:
        cur = conn.execute("UPDATE notifications SET status='REVIEWED' WHERE id=?", (notification_id,))
        if cur.rowcount == 0:
            raise HTTPException(404, "Notification not found")
    return {"status": "REVIEWED"}
