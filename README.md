# Dimal Finance

[![Local prototype checks](https://github.com/Shotgun52/dimal-finance/actions/workflows/checks.yml/badge.svg)](https://github.com/Shotgun52/dimal-finance/actions/workflows/checks.yml)

A privacy-first personal finance prototype built around a deterministic, auditable ledger.
FastAPI and SQLite provide a local API; the same API serves a responsive web dashboard and a
native Flutter Windows client. Stable version: **v0.4**. This branch previews **v0.5** reporting.

> **Status:** local, single-user prototype for a trusted machine. This is not a production
> banking application: there is no authentication, no encryption at rest, no cloud
> synchronisation and no bank connectivity. Bind the server to `127.0.0.1` only.

## Highlights

- **Exact money arithmetic.** All amounts are integer EUR cents with an explicit currency.
  No binary floating point is used for ledger values, and no implicit currency conversion exists.
- **Auditable corrections.** Editing or voiding a transaction updates balances and appends
  before/after snapshots in one SQLite transaction. Optimistic `revision` checks turn competing
  edits into a `409 Conflict` instead of lost updates.
- **Balanced transfers.** A transfer is a single ledger row applied to both accounts atomically.
  Opening balances and internal transfers are excluded from income and expense analytics.
- **Local analytics.** Current balances, monthly income/expense, category breakdown and a
  deterministic 20% reserve suggestion, using the Europe/Vilnius calendar.
- **Backup and restore.** Versioned JSON export with validated preview and transactional restore
  into an empty ledger, including correction history (schema v1 and v2, up to 16 MiB).
- **Native Windows client.** Account creation and renaming, income/expense/transfer entry,
  correction and voiding with confirmation, month-scoped search and type filters, automatic
  refresh after writes, persistent light/dark theme and Russian/English language.
- **Isolated demo mode.** `backend/demo.py` seeds a disposable synthetic database and launches
  the release client against it, so demonstrations never touch the real ledger.

![Dimal Finance Windows dashboard with synthetic demonstration data](docs/screenshots/v03-windows-demo.png)

*Windows dashboard showing synthetic demonstration data only.*

## Technology stack

| Layer | Technology |
| --- | --- |
| API | Python 3.11+, FastAPI, Pydantic v2, Uvicorn |
| Storage | SQLite (local prototype), transactional migrations via `PRAGMA user_version` |
| Web client | HTML, CSS, vanilla JavaScript (same-origin static files) |
| Native client | Flutter / Dart, Windows runner, iOS project scaffolded |
| Testing | pytest, Flutter widget tests, Playwright (Chromium) |
| CI | GitHub Actions on Ubuntu and Windows |

Python and Node dependencies are pinned in `requirements.txt` and `package-lock.json`;
Flutter dependencies are locked in `client/pubspec.lock`.

## Architecture

```mermaid
graph LR
    subgraph Clients
        W[Web dashboard<br/>HTML/CSS/JS]
        F[Flutter client<br/>Windows, iOS later]
    end
    subgraph Local machine
        A[FastAPI<br/>validation, ledger rules, guards]
        S[(SQLite<br/>accounts, entries, goals, history)]
    end
    W -->|HTTP 127.0.0.1| A
    F -->|HTTP 127.0.0.1| A
    A --> S
```

- `backend/main.py` — ledger domain rules, API routes, migration, local security middleware.
- `backend/backup.py` — versioned export, strict validation and transactional restore.
- `backend/demo.py` — disposable synthetic ledger and demo launcher.
- `client/lib/` — Flutter models, API client, dashboard, editors and design system.
- `web/` — same-origin web dashboard.
- `tests/`, `client/test/`, `tests/browser/` — API, widget and browser regression suites.

Key invariants and the target production design (PostgreSQL, authentication, user isolation,
TLS, reviewed bank access) are documented in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).
Product scope is in [docs/PRODUCT.md](docs/PRODUCT.md).

### Security model

The prototype assumes a single owner on a trusted machine and deliberately keeps the attack
surface small:

- loopback-only binding, `TrustedHostMiddleware` allowlist, and rejection of cross-origin writes;
- `Cache-Control: no-store`, `X-Content-Type-Options`, `Referrer-Policy` and a restrictive CSP;
- parameterised SQL, strict Pydantic validation, bounded input sizes and canonical date checks;
- validation errors that do not echo user-supplied financial text back into responses;
- synthetic test and demo data; `data/`, `.env`, exports and credentials are git-ignored.

Out of scope until a dedicated security gate: authentication and per-user ownership checks,
TLS, CSRF hardening for a networked deployment, encryption of the database and exports,
secret management, backups policy and a threat review. See [SECURITY.md](SECURITY.md).

## Getting started

### Prerequisites

- Python 3.11 or newer
- Flutter stable with the Windows desktop toolchain (for the native client)
- Node.js 24 (only for the optional browser tests)

### 1. Run the local API and web dashboard

Windows (PowerShell), from the repository root:

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe -m uvicorn backend.main:get_app --factory --host 127.0.0.1 --port 8000 --no-access-log
```

Linux or macOS: create the environment with `python3 -m venv .venv` and use
`.venv/bin/python` in the commands above.

Open <http://127.0.0.1:8000>. Stop with `Ctrl+C`. Keep the host set to `127.0.0.1`.
Interactive API documentation is available at <http://127.0.0.1:8000/api/docs>.

`start-windows.bat` automates environment creation, dependency installation and startup on Windows.

### 2. Run the Flutter Windows client

With the API running:

```powershell
Set-Location client
flutter pub get
flutter run -d windows
```

For a release build, run `flutter build windows` in `client`. If the build tool mishandles a
non-ASCII path, use the staging script from the repository root:

```powershell
powershell -ExecutionPolicy Bypass -File client/build-windows.ps1
```

The portable package is `client/build/windows/x64/runner/Release/` — copy the whole folder,
including DLLs and `data`. To use a different local API port, build with
`--dart-define=DIMAL_PORT=8001`.

### 3. Explore with synthetic data (recommended for demonstrations)

After a release build, from the repository root:

```powershell
.\.venv\Scripts\python.exe -m backend.demo
```

This starts a separate loopback server with a temporary synthetic database and opens the
native client. Use `--empty` for a blank demo ledger. The demo never writes to
`data/finance.sqlite3`; an `X-Dimal-Mode` header guard prevents a demo client from writing to
the normal API (a configuration guard, not authentication).

### Configuration

Copy [.env.example](.env.example) to `.env`, or export the variables yourself:

| Variable | Default | Purpose |
| --- | --- | --- |
| `DIMAL_DB` | `data/finance.sqlite3` | SQLite ledger path (created automatically) |
| `DIMAL_BROWSER_CHANNEL` | `chromium` | Browser channel for Playwright checks (`chrome` is supported) |

`.env` is optional and git-ignored. Existing environment variables take precedence over file
values. No API keys or credentials are needed for the local prototype.

### Backups

The web UI exports a versioned JSON backup containing accounts, transactions, goals and
correction history. Restore validates the file, previews record counts, and writes only into an
empty database in a single transaction. For a file-level copy, stop the server and copy the
SQLite file. Store backups privately, outside Git and outside AI prompts. Migration and rollback
steps are described in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Verification

From the repository root:

```powershell
.\.venv\Scripts\python.exe -m pytest -q
node --check web/app.js
```

Flutter checks, from `client`:

```powershell
flutter analyze
flutter test
```

Optional browser end-to-end tests, from the repository root:

```powershell
npm ci
npx playwright install chromium
npm run test:browser
```

All test suites use temporary databases and synthetic records. GitHub Actions runs the API,
JavaScript and browser suites on Ubuntu and Windows for every push and pull request.
A Windows release build can be reproduced with `client/build-windows.ps1`.

## Roadmap

The full milestone plan with acceptance criteria lives in [docs/ROADMAP.md](docs/ROADMAP.md).

1. **Local foundation and ledger hardening — implemented.** Accounts, cash flow, transfers,
   goals, analytics, dated openings, audited corrections, search and validated backups.
2. **Native client — in progress.** Windows dashboard and editing are implemented in v0.4.
   Next: native goals, voided-entry browsing, cross-month search, and a verified GUI smoke test.
3. **Secure cloud foundation.** PostgreSQL with migrations, authentication, user isolation tests,
   TLS, secret handling and a backup/recovery drill before any deployment.
4. **Planning and AI.** Budgets, subscriptions and scenarios with deterministic calculators;
   read-only, narrowly scoped AI tools and explicit confirmation for proposed writes.
5. **Bank connections.** Approved read-only aggregation providers, sandbox first, explicit
   consent, idempotent import and reconciliation. No payment initiation.
6. **Apple platforms and integrations.** iOS verification on macOS, then a watchOS companion.

Known limitations of v0.4: no authentication or at-rest encryption, present balances rather than
a full historical ledger, native search limited to the reporting month, no account deletion or
opening-balance editing in the native UI, no native goals view, and no iOS/macOS verification yet.

## Repository hygiene and contributing

- Never commit real financial data, exports, credentials or `.env` files; use synthetic fixtures.
- Keep the server on loopback and do not connect real bank accounts before the security gate.
- Engineering rules for contributors and coding agents are in [AGENTS.md](AGENTS.md);
  development status and verification notes are in [DEV_STATUS.md](DEV_STATUS.md).

## License

No license has been selected yet. All rights remain with the author; please ask before reusing
the code outside review of this portfolio.

## v0.5 preview — cash flow reports

In the Windows overview, open Reports and choose Week, Month or Year. Navigate
with Previous, Next and Today. On the Russian web dashboard open Отчёты and
choose a date within the desired period. The report date is independent of the
transaction list. Start the updated backend before using either client.

`GET /api/report?period=week&day=2025-01-01` accepts week, month or year
and an optional ISO ledger day (defaults to today in Europe/Vilnius). Weeks
start on Monday. It compares all recorded activity in the selected calendar
period against the full preceding period, even when the current period is
incomplete. Totals exclude transfers, opening balances and voided entries.
The reserve is a suggestion only. No schema or backup changes are needed.
