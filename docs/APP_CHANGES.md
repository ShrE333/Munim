# Flutter app changes

## One shared book (29 November, afternoon)

Changed in `app/lib/state/app_state.dart` and `app/lib/services/api_client.dart`: when a backend is configured, customers, ledger entries, payments and the activity feed all come from the server (`GET /api/customers?detail=true`, `GET /api/transactions`, `GET /api/calls`). Built-in sample data shows only offline. Settlements and loans are still sample data.

`GET /api/calls/{id}` now returns `transcript` as a list of `{speaker, text}`, a `summary`, and a `recordingUrl` served by the backend. Rebuild the app to pick up the changes.

## Status on 29 November

The integration commit `e97c1cc` is now in `app/`. Please pull the `main` branch and work inside `app/` from now on, not on the `App` branch.

Matched on the backend, no app change needed: short language codes (`hi`, `mr`, `en`), forecast dates as epoch milliseconds, `Idempotency-Key` on payment links, `customerName` and `status` on inquiries, `expiry` on inventory.

Still open in the app:

1. **Stock screen:** `InventoryItem` ignores `available`. An item with `available: true` and no `quantity` shows as out of stock. Treat a missing quantity as in stock. The backend also sends `id`, needed if items become editable.
2. **Check:** run `flutter analyze` and `flutter test`; they have not been run on the backend side.
3. **Connect:** Developer settings, Backend URL = the deployed domain, API key = `ADMIN_API_KEY`.

The rest of this page is the contract.

The app now lives in `app/`. The backend in `backend/` is built to this contract. Tell the backend side before changing a field name. A running backend lists every request and field at `/docs`.

## Must do first

**Stop writing to Neon from the app.** `AppState._scheduleCloudPush` uploads a full local snapshot after every change. It would overwrite rows the backend writes (approved khata, payments, call results) with stale copies. Remove the `neon_sync.dart` usage and read and write through the backend API.

The database password has been removed from the source (`defaultNeonConnUri` is now empty). The app must not carry it again.

## Connection

- Developer settings: add **Backend URL** and **API key**.
- Every request sends the header `X-API-Key`.
- Poll `GET /api/events?after=<last id>` every 3 seconds for live updates.
- Field names are camelCase. Timestamps are epoch milliseconds. Amounts are rupees.
- Errors return `{"detail": "message"}` with status 400, 401 or 404. Show the message.
- When adding money (entries, repayments, sales), send an `Idempotency-Key` header with a new UUID per form submission and reuse it on retries, so nothing is recorded twice.
- `GET /api/events?after=-1` returns only the newest event; start polling from its id.
- Never call the Bolna, WAHA, Sarvam or Paytm APIs from the app.

## API

| Method and path | Body | Returns |
|---|---|---|
| `GET /api/health` | | `{status}` |
| `GET /api/shop` | | `{name, type, toleranceDays, autoMode, openTime, closeTime, language, phone}` (`type`: `kirana` or `medical`) |
| `PATCH /api/shop` | any of the above | shop |
| `GET /api/dashboard` | | `{todayCollected, yesterdayCollected, totalOutstanding, overdueAmount, overdueCount, pendingApprovals, pendingRequests}` |
| `GET /api/customers` | | list of `{id, name, phone, language, outstanding, daysOverdue, consentGiven, promiseDate}` |
| `GET /api/customers/{id}` | | customer plus `entries`, `repayments` |
| `POST /api/customers` | `{name, phone, language}` | customer |
| `POST /api/repayments` | `{customerId, amount, via}` | repayment |
| `POST /api/khata/qr` | `{amount?, customerId?, purpose}` (`credit` or `repay`) | `{ref, amount, qrText, status}`; draw `qrText` as the QR |
| `GET /api/khata/requests?status=pending_approval` | | list of `{ref, customerId, customerName, phone, amount, purpose, status, createdAt}` |
| `POST /api/khata/requests/{ref}/approve` | `{amount?}` | request |
| `POST /api/khata/requests/{ref}/reject` | | request |
| `GET /api/queue` | | list of `{customerId, name, phone, amount, daysOverdue, language, canContact, reason}` |
| `POST /api/queue/run` | | `{runId, queued: [{customerId, name, amount, callId}], skipped: [{customerId, name, reason}]}` |
| `POST /api/customers/{id}/call` | | call |
| `GET /api/calls` | | list of `{id, customerId, customerName, status, createdAt, summary, promiseDate}` |
| `GET /api/calls/{id}` | | call plus `transcript`, `recordingUrl`, `paymentLink`, `paymentStatus`, `error` |
| `GET /api/requests?status=open` | | availability questions: `{id, customerName, phone, item, status, createdAt}` |
| `POST /api/requests/{id}/reply` | `{available, readyDate? (YYYY-MM-DD), readyInDays?, readyInMinutes?, note?}` | request plus `customerInformed` |
| `GET /api/inquiries` | | past availability questions |
| `GET /api/inventory` | | medical shop stock |
| `GET /api/forecast` | | `{todaySales, monthSales, nextMonthSales, daily: [{date, amount, predicted}]}` |
| `POST /api/assistant` | `{text, language?}` | `{reply, action?}` |
| `GET /api/events?after={id}` | | list of `{id, type, title, body, refId, createdAt}` |
| `PATCH /api/customers/{id}` | `{name?, phone?, language?, consentGiven?}` | customer |
| `POST /api/customers/{id}/entries` | `{amount, items, confirmed}` | entry |
| `POST /api/entries/{id}/confirm` | | `{ok}` |
| `GET /api/payments` | | list of `{id, customerName, amount, status, link, paidAt}` |
| `POST /api/payments` | `{customerId, amount, send}` | payment; sends the link on WhatsApp when `send` |
| `POST /api/payments/{id}/mark-paid` | `{via: "upi" or "cash"}` | payment |
| `POST /api/sales` | `{amount, payerName?, method?}` | counter sale, announced by the soundbox |
| `POST /api/inventory`, `PATCH /api/inventory/{id}` | `{name, available, quantity?, price?, expiryDate?}` | item |
| `GET /api/status` | | which services are configured |
| `GET /api/stock-plan?days=30` | | `{hasSalesData, usesDemoData, season, festivals: [{name, date, daysAway}], items: [{name, expected, inStock, order, reason}]}` |
| `POST /api/sales` with `items: [{name, quantity}]` | | also records what was sold and lowers stock |

## Screens

| Screen | Change |
|---|---|
| Home | Numbers from `/api/dashboard`. Badges for pending approvals and availability questions. |
| QR | Khata QR from `/api/khata/qr`. |
| New: Approvals | Pending khata requests with Approve and Reject. |
| Khata, Customer | Data from the API. |
| Munim queue | `/api/queue`, **Run queue** button, per-customer **Call**, **Automatic mode** switch (`autoMode`). |
| Munim feed | Calls with summary, promised date and recording playback (add an audio player package). Remove `simulateOutcome`. |
| New: Requests (replaces the web admin panel) | Availability questions with Yes / No / date reply, inquiry history, inventory (medical). |
| New: Forecast | Chart from `/api/forecast` (`fl_chart` is already included). |
| Munim chat | Use `/api/assistant`; remove the on-device Grok key. |
| Settings | Shop type, tolerance window, opening hours, automatic mode time (`autoTime`), language. |
| Add udhaar | `POST /api/customers/{id}/entries`. An unconfirmed overdue entry is never called. |
| Payments | Pending links with a **Mark as received** button (`mark-paid`) for UPI and cash. |

## After the change

`app/README.md` still describes the old direct database connection and simulated calls; update it with the change.

Run `flutter pub get`, `flutter analyze` and `flutter test` from `app/`. Tests for cloud sync need updating or removing along with `neon_sync.dart`.
