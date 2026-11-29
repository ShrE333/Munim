"""Live feed read by the app and spoken by the soundbox."""
from .. import db
from ..config import settings
from ..util import now_ms


def emit(type_: str, title: str, body: str = "", ref_id: str | None = None,
         speak: str | None = None, conn=None) -> None:
    """`speak` is English; it is translated when the soundbox fetches it."""
    sql = ('INSERT INTO munim_events ("merchantId", type, title, body, speak, "refId", "createdAt") '
           "VALUES (%s, %s, %s, %s, %s, %s, %s)")
    params = (settings.merchant_id, type_, title, body, speak, ref_id, now_ms())
    if conn is not None:
        conn.execute(sql, params)
    else:
        db.execute(sql, params)


def after(last_id: int, limit: int = 50) -> list[dict]:
    return db.query(
        'SELECT id, type, title, body, speak, "refId", "createdAt" FROM munim_events '
        'WHERE "merchantId" = %s AND id > %s ORDER BY id LIMIT %s',
        (settings.merchant_id, last_id, limit),
    )


def latest_id() -> int:
    row = db.one('SELECT COALESCE(MAX(id), 0) AS id FROM munim_events WHERE "merchantId" = %s',
                 (settings.merchant_id,))
    return row["id"]
