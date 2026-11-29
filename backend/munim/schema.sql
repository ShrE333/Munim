-- Tables the first app version created in this database. Do not change their shape.
CREATE TABLE IF NOT EXISTS customers (
  id TEXT PRIMARY KEY,
  "merchantId" TEXT NOT NULL DEFAULT 'demo-merchant',
  name TEXT NOT NULL,
  phone TEXT NOT NULL,
  language TEXT NOT NULL,
  "riskBand" INTEGER NOT NULL,
  "paydayDayOfMonth" INTEGER NOT NULL,
  "avgDaysLate" DOUBLE PRECISION NOT NULL,
  "dueDate" BIGINT NOT NULL,
  state TEXT NOT NULL,
  "consentGiven" INTEGER NOT NULL,
  "promiseDate" BIGINT,
  "remindersSentThisWeek" INTEGER NOT NULL DEFAULT 0,
  "lastContactedAt" BIGINT,
  "updatedAt" TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS udhaar_entries (
  id TEXT PRIMARY KEY,
  "merchantId" TEXT NOT NULL DEFAULT 'demo-merchant',
  "customerId" TEXT NOT NULL REFERENCES customers (id) ON DELETE CASCADE,
  amount DOUBLE PRECISION NOT NULL,
  at BIGINT NOT NULL,
  items TEXT NOT NULL,
  "customerConfirmed" INTEGER NOT NULL DEFAULT 0,
  "confirmationRef" TEXT,
  "updatedAt" TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS repayments (
  id TEXT PRIMARY KEY,
  "merchantId" TEXT NOT NULL DEFAULT 'demo-merchant',
  "customerId" TEXT NOT NULL REFERENCES customers (id) ON DELETE CASCADE,
  amount DOUBLE PRECISION NOT NULL,
  at BIGINT NOT NULL,
  via TEXT NOT NULL,
  "updatedAt" TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS txns (
  id TEXT PRIMARY KEY,
  "merchantId" TEXT NOT NULL DEFAULT 'demo-merchant',
  "payerName" TEXT NOT NULL,
  "payerVpa" TEXT NOT NULL,
  amount DOUBLE PRECISION NOT NULL,
  at BIGINT NOT NULL,
  method TEXT NOT NULL,
  status TEXT NOT NULL,
  rrn TEXT NOT NULL,
  "mdrFee" DOUBLE PRECISION NOT NULL DEFAULT 0,
  settled INTEGER NOT NULL DEFAULT 1,
  note TEXT,
  "orderId" TEXT,
  source TEXT NOT NULL DEFAULT 'seed',
  "updatedAt" TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS khata_requests (
  id TEXT PRIMARY KEY,
  "merchantId" TEXT NOT NULL DEFAULT 'demo-merchant',
  "customerId" TEXT,
  "customerName" TEXT,
  amount DOUBLE PRECISION,
  mode TEXT NOT NULL,
  purpose TEXT NOT NULL,
  note TEXT,
  "createdAt" BIGINT NOT NULL,
  "resolvedAt" BIGINT,
  "resolvedAmount" DOUBLE PRECISION,
  status TEXT NOT NULL DEFAULT 'open',
  "updatedAt" TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_txns_at ON txns (at DESC);
CREATE INDEX IF NOT EXISTS idx_entries_cust ON udhaar_entries ("customerId");
CREATE INDEX IF NOT EXISTS idx_repay_cust ON repayments ("customerId");

-- Backend-owned tables.
CREATE TABLE IF NOT EXISTS munim_shop (
  "merchantId" TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  type TEXT NOT NULL DEFAULT 'kirana',
  "toleranceDays" INTEGER NOT NULL DEFAULT 30,
  "autoMode" BOOLEAN NOT NULL DEFAULT FALSE,
  "autoTime" TEXT NOT NULL DEFAULT '10:00',
  "openTime" TEXT NOT NULL DEFAULT '09:00',
  "closeTime" TEXT NOT NULL DEFAULT '21:00',
  language TEXT NOT NULL DEFAULT 'Hindi',
  phone TEXT NOT NULL DEFAULT '',
  "lastAutoRunDay" TEXT
);

CREATE TABLE IF NOT EXISTS munim_khata_claims (
  ref TEXT PRIMARY KEY,
  "merchantId" TEXT NOT NULL,
  phone TEXT NOT NULL,
  "chatId" TEXT NOT NULL,
  name TEXT,
  language TEXT,
  "claimedAt" BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS munim_calls (
  id TEXT PRIMARY KEY,
  "merchantId" TEXT NOT NULL,
  "customerId" TEXT,
  "customerName" TEXT NOT NULL,
  phone TEXT NOT NULL,
  language TEXT NOT NULL,
  purpose TEXT NOT NULL,
  status TEXT NOT NULL,
  amount DOUBLE PRECISION,
  "daysOverdue" INTEGER,
  "runId" TEXT,
  "requestId" TEXT,
  "executionId" TEXT,
  "createdAt" BIGINT NOT NULL,
  "startedAt" BIGINT,
  "updatedAt" BIGINT NOT NULL,
  "checkedAt" BIGINT,
  "finalizedAt" BIGINT,
  summary TEXT,
  transcript TEXT,
  "recordingUrl" TEXT,
  "promiseDate" BIGINT,
  error TEXT
);
-- One waiting or live call per number and purpose, so repeated commands cannot double dial.
CREATE UNIQUE INDEX IF NOT EXISTS munim_calls_one_open ON munim_calls ("merchantId", phone, purpose)
  WHERE status IN ('queued', 'placing', 'initiated', 'ringing', 'in-progress');
CREATE INDEX IF NOT EXISTS munim_calls_status ON munim_calls ("merchantId", status);
-- What to say on a call the shopkeeper asked for.
ALTER TABLE munim_calls ADD COLUMN IF NOT EXISTS note TEXT;

CREATE TABLE IF NOT EXISTS munim_medicine_info (
  "merchantId" TEXT NOT NULL,
  name TEXT NOT NULL,
  category TEXT NOT NULL,
  rack TEXT,
  "reorderLevel" INTEGER,
  PRIMARY KEY ("merchantId", name)
);

CREATE TABLE IF NOT EXISTS munim_payments (
  id TEXT PRIMARY KEY,
  "merchantId" TEXT NOT NULL,
  "customerId" TEXT,
  "customerName" TEXT,
  amount DOUBLE PRECISION NOT NULL,
  status TEXT NOT NULL DEFAULT 'created',
  provider TEXT,
  "callId" TEXT,
  "khataRef" TEXT,
  "txnRef" TEXT,
  "createdAt" BIGINT NOT NULL,
  "linkSentAt" BIGINT,
  "paidAt" BIGINT
);
CREATE UNIQUE INDEX IF NOT EXISTS munim_payments_call ON munim_payments ("callId") WHERE "callId" IS NOT NULL;

-- Every Paytm order created for a payment, so any of them can be verified later.
CREATE TABLE IF NOT EXISTS munim_orders (
  "orderId" TEXT PRIMARY KEY,
  "paymentId" TEXT NOT NULL,
  "createdAt" BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS munim_requests (
  id TEXT PRIMARY KEY,
  "merchantId" TEXT NOT NULL,
  "chatId" TEXT NOT NULL,
  phone TEXT NOT NULL,
  "customerName" TEXT,
  item TEXT NOT NULL,
  "itemKey" TEXT NOT NULL,
  language TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'open',
  "createdAt" BIGINT NOT NULL,
  "answeredAt" BIGINT,
  "readyDate" BIGINT,
  "remindedAt" BIGINT,
  note TEXT
);
CREATE UNIQUE INDEX IF NOT EXISTS munim_requests_one_open ON munim_requests ("merchantId", "chatId", "itemKey")
  WHERE status = 'open';

CREATE TABLE IF NOT EXISTS munim_inquiries (
  id BIGSERIAL PRIMARY KEY,
  "merchantId" TEXT NOT NULL,
  phone TEXT,
  item TEXT NOT NULL,
  query TEXT NOT NULL,
  availability TEXT NOT NULL,
  "createdAt" BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS munim_inventory (
  id TEXT PRIMARY KEY,
  "merchantId" TEXT NOT NULL,
  name TEXT NOT NULL,
  available BOOLEAN NOT NULL DEFAULT TRUE,
  quantity INTEGER,
  price DOUBLE PRECISION,
  "expiryDate" TEXT,
  "updatedAt" BIGINT NOT NULL,
  UNIQUE ("merchantId", name)
);

CREATE TABLE IF NOT EXISTS munim_item_sales (
  id TEXT PRIMARY KEY,
  "merchantId" TEXT NOT NULL,
  item TEXT NOT NULL,
  quantity INTEGER NOT NULL,
  at BIGINT NOT NULL,
  source TEXT NOT NULL DEFAULT 'sale'
);
CREATE INDEX IF NOT EXISTS munim_item_sales_at ON munim_item_sales ("merchantId", at);

-- A customer's statement that they paid by UPI. One reference can be used only once.
CREATE TABLE IF NOT EXISTS munim_payment_claims (
  "paymentId" TEXT PRIMARY KEY,
  "merchantId" TEXT NOT NULL,
  utr TEXT NOT NULL,
  "claimedAt" BIGINT NOT NULL,
  UNIQUE ("merchantId", utr)
);

CREATE TABLE IF NOT EXISTS munim_chat_state (
  "merchantId" TEXT NOT NULL,
  "chatId" TEXT NOT NULL,
  kind TEXT NOT NULL,
  data TEXT NOT NULL,
  "expiresAt" BIGINT NOT NULL,
  PRIMARY KEY ("merchantId", "chatId")
);

CREATE TABLE IF NOT EXISTS munim_messages (
  id BIGSERIAL PRIMARY KEY,
  "merchantId" TEXT NOT NULL,
  "chatId" TEXT NOT NULL,
  direction TEXT NOT NULL,
  body TEXT NOT NULL,
  "waId" TEXT,
  delivered BOOLEAN NOT NULL DEFAULT TRUE,
  "createdAt" BIGINT NOT NULL,
  UNIQUE ("merchantId", "waId")
);

CREATE TABLE IF NOT EXISTS munim_events (
  id BIGSERIAL PRIMARY KEY,
  "merchantId" TEXT NOT NULL,
  type TEXT NOT NULL,
  title TEXT NOT NULL,
  body TEXT NOT NULL DEFAULT '',
  speak TEXT,
  "refId" TEXT,
  "createdAt" BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS munim_screen (
  "merchantId" TEXT PRIMARY KEY,
  data TEXT NOT NULL,
  "expiresAt" BIGINT NOT NULL
);
