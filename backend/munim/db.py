"""Postgres access. Column names are quoted camelCase and timestamps are epoch milliseconds."""
import time
from contextlib import contextmanager
from pathlib import Path

from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool

SCHEMA_FILE = Path(__file__).with_name("schema.sql")
_pool: ConnectionPool | None = None
IDLE_SECONDS = 20


def _check_if_idle(conn) -> None:
    """Pings only connections that sat unused, so busy ones cost no extra round trip."""
    if time.monotonic() - getattr(conn, "_munim_used", 0.0) > IDLE_SECONDS:
        ConnectionPool.check_connection(conn)
    conn._munim_used = time.monotonic()


def init(url: str) -> None:
    global _pool
    if not url:
        raise RuntimeError("DATABASE_URL is not set. Fill it in backend/.env or in Easy Panel.")
    close()
    _pool = ConnectionPool(
        url,
        min_size=1,
        max_size=8,
        # prepare_threshold=None keeps this safe behind Neon's connection pooler.
        kwargs={"row_factory": dict_row, "autocommit": True, "prepare_threshold": None},
        check=_check_if_idle,
        open=True,
    )
    _pool.wait(timeout=30)


def close() -> None:
    global _pool
    if _pool is not None:
        _pool.close()
        _pool = None


def migrate() -> None:
    """Additive only: creates missing tables and indexes, never alters or drops existing ones."""
    with tx() as conn:
        # Stops two instances starting together from racing on CREATE TABLE.
        conn.execute("SELECT pg_advisory_xact_lock(727274)")
        conn.execute(SCHEMA_FILE.read_text(encoding="utf-8"))


@contextmanager
def _connection():
    if _pool is None:
        raise RuntimeError("Database is not initialised")
    with _pool.connection() as conn:
        yield conn


@contextmanager
def tx():
    """A connection inside one transaction, for changes that must succeed together."""
    with _connection() as conn:
        with conn.transaction():
            yield conn


# Single statements are atomic on their own; skipping BEGIN and COMMIT saves two round trips.
def query(sql: str, params: tuple = ()) -> list[dict]:
    with _connection() as conn:
        return conn.execute(sql, params).fetchall()


def one(sql: str, params: tuple = ()) -> dict | None:
    with _connection() as conn:
        return conn.execute(sql, params).fetchone()


def execute(sql: str, params: tuple = ()) -> int:
    with _connection() as conn:
        return conn.execute(sql, params).rowcount
