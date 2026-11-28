-- Munim: Neon Postgres schema.
--
-- Mirrors lib/data/munim_db.dart so the same Dart row maps work against both
-- SQLite (on-device cache) and Neon (shared source of truth).
--
-- Two deliberate choices that look unidiomatic for Postgres:
--
-- 1. Column names are quoted camelCase ("customerId", not customer_id).
--    Unquoted identifiers fold to lowercase, which would turn every
--    row['customerId'] lookup in the Dart layer into a silent null. Quoting
--    keeps one set of keys across both stores.
--
-- 2. Timestamps are BIGINT epoch milliseconds, not timestamptz, matching
--    DateTime.millisecondsSinceEpoch as the app already stores them. One
--    representation, no timezone conversion bugs on the demo floor.
--
-- merchantId scopes every row, so several phones can share one book (the
-- default) or be kept apart by handing each device its own id.

BEGIN;

CREATE TABLE IF NOT EXISTS customers (
  id                      TEXT PRIMARY KEY,
  "merchantId"            TEXT NOT NULL DEFAULT 'demo-merchant',
  name                    TEXT NOT NULL,
  phone                   TEXT NOT NULL,
  language                TEXT NOT NULL,
  "riskBand"              INTEGER NOT NULL,
  "paydayDayOfMonth"      INTEGER NOT NULL,
  "avgDaysLate"           DOUBLE PRECISION NOT NULL,
  "dueDate"               BIGINT NOT NULL,
  state                   TEXT NOT NULL,
  "consentGiven"          INTEGER NOT NULL,
  "promiseDate"           BIGINT,
  "remindersSentThisWeek" INTEGER NOT NULL DEFAULT 0,
  "lastContactedAt"       BIGINT,
  "updatedAt"             TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS udhaar_entries (
  id                  TEXT PRIMARY KEY,
  "merchantId"        TEXT NOT NULL DEFAULT 'demo-merchant',
  "customerId"        TEXT NOT NULL REFERENCES customers (id) ON DELETE CASCADE,
  amount              DOUBLE PRECISION NOT NULL,
  at                  BIGINT NOT NULL,
  items               TEXT NOT NULL,
  "customerConfirmed" INTEGER NOT NULL DEFAULT 0,
  "confirmationRef"   TEXT,
  "updatedAt"         TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS repayments (
  id           TEXT PRIMARY KEY,
  "merchantId" TEXT NOT NULL DEFAULT 'demo-merchant',
  "customerId" TEXT NOT NULL REFERENCES customers (id) ON DELETE CASCADE,
  amount       DOUBLE PRECISION NOT NULL,
  at           BIGINT NOT NULL,
  via          TEXT NOT NULL,
  "updatedAt"  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS txns (
  id           TEXT PRIMARY KEY,
  "merchantId" TEXT NOT NULL DEFAULT 'demo-merchant',
  "payerName"  TEXT NOT NULL,
  "payerVpa"   TEXT NOT NULL,
  amount       DOUBLE PRECISION NOT NULL,
  at           BIGINT NOT NULL,
  method       TEXT NOT NULL,
  status       TEXT NOT NULL,
  rrn          TEXT NOT NULL,
  "mdrFee"     DOUBLE PRECISION NOT NULL DEFAULT 0,
  settled      INTEGER NOT NULL DEFAULT 1,
  note         TEXT,
  "orderId"    TEXT,
  source       TEXT NOT NULL DEFAULT 'seed',
  "updatedAt"  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS settlements (
  id            TEXT PRIMARY KEY,
  "merchantId"  TEXT NOT NULL DEFAULT 'demo-merchant',
  "cycleDate"   BIGINT NOT NULL,
  "creditedAt"  BIGINT,
  "grossSales"  DOUBLE PRECISION NOT NULL,
  utr           TEXT NOT NULL,
  "bankAccount" TEXT NOT NULL,
  credited      INTEGER NOT NULL,
  "updatedAt"   TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS settlement_lines (
  id              BIGSERIAL PRIMARY KEY,
  "merchantId"    TEXT NOT NULL DEFAULT 'demo-merchant',
  "settlementId"  TEXT NOT NULL REFERENCES settlements (id) ON DELETE CASCADE,
  label           TEXT NOT NULL,
  amount          DOUBLE PRECISION NOT NULL,
  "isDeduction"   INTEGER NOT NULL,
  explain         TEXT NOT NULL DEFAULT ''
);

CREATE TABLE IF NOT EXISTS agent_actions (
  id              TEXT PRIMARY KEY,
  "merchantId"    TEXT NOT NULL DEFAULT 'demo-merchant',
  "customerId"    TEXT NOT NULL,
  "customerName"  TEXT NOT NULL,
  channel         TEXT NOT NULL,
  status          TEXT NOT NULL,
  "scheduledFor"  BIGINT NOT NULL,
  "createdAt"     BIGINT NOT NULL,
  intent          TEXT NOT NULL,
  rationale       TEXT NOT NULL,
  outcome         TEXT,
  amount          DOUBLE PRECISION,
  guardrails      TEXT NOT NULL DEFAULT '',
  "updatedAt"     TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Khata QR codes the merchant has generated, so a scan on any device
-- resolves back to the customer and amount that created it. This is the
-- table that actually needs to be shared: the QR is shown on one phone and
-- scanned on another.
CREATE TABLE IF NOT EXISTS khata_requests (
  id               TEXT PRIMARY KEY,
  "merchantId"     TEXT NOT NULL DEFAULT 'demo-merchant',
  "customerId"     TEXT,
  "customerName"   TEXT,
  amount           DOUBLE PRECISION,
  mode             TEXT NOT NULL,
  purpose          TEXT NOT NULL,
  note             TEXT,
  "createdAt"      BIGINT NOT NULL,
  "resolvedAt"     BIGINT,
  "resolvedAmount" DOUBLE PRECISION,
  status           TEXT NOT NULL DEFAULT 'open',
  "updatedAt"      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_txns_at         ON txns (at DESC);
CREATE INDEX IF NOT EXISTS idx_txns_merchant   ON txns ("merchantId");
CREATE INDEX IF NOT EXISTS idx_entries_cust    ON udhaar_entries ("customerId");
CREATE INDEX IF NOT EXISTS idx_repay_cust      ON repayments ("customerId");
CREATE INDEX IF NOT EXISTS idx_cust_merchant   ON customers ("merchantId");
CREATE INDEX IF NOT EXISTS idx_khata_status    ON khata_requests (status);

COMMIT;
