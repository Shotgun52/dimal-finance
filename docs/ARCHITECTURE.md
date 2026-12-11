# Architecture and security decisions

## Current runnable baseline
FastAPI serves the same-origin HTML/CSS/JavaScript and JSON API. SQLite stores accounts, transactions, goals and correction history. Foreign keys protect active transactions, and parameters bind all SQL writes. The ledger calculates balances on read. Loopback binding, a host allowlist, an origin check, cache controls and a content security policy protect the local preview. The app trusts the local machine and stores the database and exports without application-level encryption. Keep the port private and bound to loopback.

All amounts use integer EUR cents. Local transaction and opening dates use Europe/Vilnius. Audit timestamps use UTC. Opening balances contribute to current account balances and are excluded from monthly activity. Transfers remain one ledger row and apply to both accounts within the same transaction. An account opening date, when known, applies to both sides of any transfer touching that account. The prototype calculates present balances.

### Corrections and search

Each active transaction has a revision. A correction updates the row and appends its before and after snapshots in one SQLite write transaction. Voiding removes the active row and records its final snapshot. Entry IDs remain reserved after a void. The web client sends the revision on edits and voids so competing changes surface as a conflict. Correction history is available through `GET /api/entries/{id}/history`.

The web dashboard loads analytics separately from the transaction page. `GET /api/entries` supports month, active or voided status, limit and offset. `POST /api/entries/search` adds a literal case-insensitive search across account names, categories and notes, with the search text in the request body. The API returns EUR cents as JSON integers within the JavaScript safe integer range and as decimal strings for larger aggregates so the client can display every cent exactly.

### SQLite migration and recovery

On startup, a single migration advances SQLite `PRAGMA user_version` from 0 to 1. It adds a nullable `accounts.opening_day`, sets existing entries to revision 1, and creates the history table and query indexes. Dates and history absent from the source remain unknown. Roll back with a stopped server, the pre-migration SQLite copy, and v0.1 code. Take a separate copy of the newer file first if it contains subsequent changes.

`GET /api/export` reads a consistent snapshot in one transaction. JSON schema 2 declares EUR and includes active rows and correction history, with before and after snapshots. Restore accepts versions 1 and 2, validates account references, amount types, dates, and audit continuity, and is limited to 16 MiB. `POST /api/restore/preview` validates without writing. `POST /api/restore` revalidates and checks for an empty database inside the same transaction that inserts the backup. For larger backups, stop the app and copy the SQLite file.

### Native Windows client

The Flutter client uses the same loopback API and integer-cent models. It writes accounts and entries only through validated API routes, sends the current revision for corrections and voids, and reloads `/api/state` after a successful write. Search and type filtering operate on the reporting-month entries returned by that endpoint. Theme and language are stored in `%LOCALAPPDATA%\DimalFinance\preferences.json`; financial records remain in SQLite.

`PUT /api/accounts/{id}/name` changes only the account name. Opening balance/date editing and account deletion are intentionally absent from the native UI. `backend/demo.py` starts a separate temporary synthetic database and passes an `X-Dimal-Mode` value so a native client configured for demo mode cannot accidentally write to the normal API. This mode header is a safety guard, not authentication.

## Target production layout
Flutter Windows/iOS client -> HTTPS FastAPI -> PostgreSQL with Alembic migrations. Authentication (OIDC/PKCE or a reviewed session design), user-scoped access controls at every query, secure storage on device, encrypted transport, restricted network, secret manager, audit trail, recovery and restore tests. Separate background worker for bank sync/scheduled events; n8n may handle non-sensitive notifications but never bypass backend authorization. Azure deployment after owner approves costs, region and security review. Build iOS/watchOS on macOS/Xcode or approved CI with signing; no assumption that Windows can build IPA.

## Financial model
Account has currency, owner, opening balance and opening date in future schema. Transactions distinguish external income/expense and balanced internal transfer. Future migration should use immutable journal/ledger postings with reversible corrections, unique import IDs, transaction boundaries and reconciliation. Distinguish available vs booked balances, pending vs settled, date vs timestamp. All analytics operate on chosen currency and period. Goal amounts are allocations, not additional assets. Add historical balance only after opening dates and ledger semantics are designed.

## AI boundaries
Separate query service with allowlisted read-only functions: summary, category breakdown, goal projection, affordability scenario. Return minimal data; never send raw bank credentials or entire transaction history by default. Require confirmation for any proposed write, with idempotency key and explicit displayed amount/category/account. AI text is untrusted output. No automatic money movement. Protect against prompt injection in bank descriptions. Do not deploy AI API keys to clients.
