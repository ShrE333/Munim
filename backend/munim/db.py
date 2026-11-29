"""Postgres access. Column names are quoted camelCase and timestamps are epoch milliseconds."""
from contextlib import contextmanager
from pathlib import Path

from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool

SCHEMA_FILE = Path(__file__).with_name("schema.sql")
_pool: ConnectionPool | None = None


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
        check=ConnectionPool.check_connection,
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
def tx():
    """A connection inside one transaction."""
    if _pool is None:
        raise RuntimeError("Database is not initialised")
    with _pool.connection() as conn:
        with conn.transaction():
            yield conn


def query(sql: str, params: tuple = ()) -> list[dict]:
    with tx() as conn:
        return conn.execute(sql, params).fetchall()


def one(sql: str, params: tuple = ()) -> dict | None:
    with tx() as conn:
        return conn.execute(sql, params).fetchone()


def execute(sql: str, params: tuple = ()) -> int:
    with tx() as conn:
        return conn.execute(sql, params).rowcount
