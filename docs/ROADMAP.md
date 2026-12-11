# Milestones and acceptance criteria

0 — Local foundation (implemented): server and UI, blank database, account creation, income/expense/transfer, monthly analytics, goals, and JSON export.

1 — Harden local ledger (v0.2): dated account openings, atomic corrections and voids, audit history, paginated operation search, localized accessible forms, and validated restore to an empty ledger. Regression tests cover transfer balances, concurrent changes and backup recovery. The dependency pins and Windows/Linux CI workflow are in the repository. The app binds to loopback.

2 — Flutter client: use official Flutter tooling to scaffold Windows and iOS, API client, navigation, responsive dashboard, operations, accounts and goals with same API semantics. Analyze/tests, Windows build, iOS simulator/real device test on macOS. No claim of successful build without logs.

The v0.3 Windows dashboard reads the local ledger, account balances, monthly activity and category totals. The desktop release was built and opened against a synthetic FastAPI database.

The v0.4 Windows client adds account creation/renaming, native income/expense/transfer entry, audited corrections and voids, reporting-month search/type filters, automatic refresh after writes, and persistent theme/language settings. Flutter analyze/tests and a staged Windows Release build are required verification. Native goals, voided-entry browsing, cross-month search and device verification on macOS remain later milestones.

3 — Secure cloud foundation: PostgreSQL + migrations, authentication, user isolation tests, TLS and secure secret handling, backup/recovery drill, threat model. Owner reviews and authorizes Azure deployment and cost. No real bank data before this gate.

4 — Planning and AI: subscriptions, budgets, scenarios, deterministic calculations, read-only AI tools and confirmation for proposed writes. Add opt-in API provider, limits and redaction. Tests against false arithmetic and injected instructions.

5 — Bank connections: investigate approved read-only provider and account support, sandbox first, explicit owner consent, sync idempotency, reconciliation, revoke access. No payment initiation.

6 — Apple Watch and integrations: native watchOS companion with secure sync and minimal displayed information; Telegram/n8n alerts as optional integrations; device tests.
