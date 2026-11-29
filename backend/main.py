"""Munim backend. Run: uvicorn main:app --port 8000"""
import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from munim import db
from munim.config import settings
from munim.services import inventory, scheduler, shop
from munim.web import admin, box, hooks, public

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
logging.getLogger("httpx").setLevel(logging.WARNING)  # request URLs may carry ids


@asynccontextmanager
async def lifespan(app: FastAPI):
    db.init(settings.database_url)
    db.migrate()
    shop.invalidate()
    shop.get()
    inventory.import_excel_if_empty()
    stop = scheduler.start() if settings.scheduler_enabled else None
    if not (settings.allow_all_numbers or settings.allowed_numbers):
        logging.getLogger("munim").warning("ALLOWED_NUMBERS is empty: no messages or calls will go out")
    yield
    if stop:
        stop.set()
    db.close()


app = FastAPI(title="Munim", lifespan=lifespan)
# No cookies are used; every private route needs an API key header.
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"])


@app.exception_handler(ValueError)
async def bad_request(request: Request, exc: ValueError):
    return JSONResponse({"detail": str(exc)}, status_code=400)


for module in (public, admin, box, hooks):
    app.include_router(module.router)
