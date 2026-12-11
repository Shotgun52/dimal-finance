# Product brief

Dimal Finance is a personal, single-owner financial operating system, not a trading app. Primary language Russian, base currency EUR, timezone Europe/Vilnius. Initial owner uses Windows and iPhone; Apple Watch is a later companion. The app should feel like a serious private finance product, not an accounting spreadsheet.

## v0.1 scope (implemented)
- Account balances for cash and manually tracked bank accounts; opening balance, income, expense, internal transfer; delete mistaken operation.
- Monthly income/expense, net cash flow, category breakdown, deterministic 20% reserve suggestion (not a transfer).
- Goals with manually recorded progress; JSON export; persistent local database; responsive browser interface.
- No fabricated balances or demo financial data by default. Names and categories for English tuition and IT work are supported.

## v0.2 scope

- Dated account openings, audited transaction corrections and voids, and month-scoped search with pagination.
- Local JSON backup preview and restore to an empty ledger, with support for v0.1 exports.
- Russian validation messages, keyboard-friendly dialogs, and responsive transaction details that keep both transfer accounts visible.

## v0.4 scope (native Windows client)

- Native account creation and renaming; income, expense and balanced transfer forms with exact EUR-cent validation, categories and local calendar dates.
- Audited transaction corrections and voids with revision checks and confirmation; dashboard refresh after every successful write.
- Case-insensitive search across account names, categories and notes within the reporting month, plus transaction-type filters.
- Persistent Russian/English language and light/dark theme choices. A separately launched demo uses only a disposable synthetic ledger.
- Account opening balances and opening dates remain immutable in the native client. Account deletion, voided-entry browsing and cross-month search are not included.

## Target scope
- Search/filter, editing with audit trail, recurring transactions and subscriptions, budget limits, CSV import/export, reconciliation, financial calendar, cashflow forecasts with assumptions, accessible multilingual interface.
- AI chat: ask about balances, expenses, affordability, savings goals; calculations via narrowly scoped validated tools; draft proposed transactions for explicit confirmation. Read-only default; no bank credentials in LLM context; explain provenance and uncertainty. AI provider API costs separately from ChatGPT subscription, optional.
- Swedbank LT via approved read-only AIS provider such as Enable Banking after checking eligibility and consent; Monobank and Revolut only where user/API access permits. Idempotent import, duplicate detection, reconciliation, consent expiry, revocation. No payment initiation.
- Separate personal/family scopes; not shared by default. Account ownership and data isolation enforced by server. No investment recommendations, credit products, or automated payments in MVP.
- Goals: emergency fund initially €500, then €2,000, configurable reserve percentage, no hardcoded personal balances.

## Design system
Dark ink #0B1019, panel #131C2A, border #253246, mint #65E4B2, text #EEF3FB, muted #9BAAC0, error #FF9C9C. Responsive desktop sidebar and mobile navigation, clear hierarchy, 8/12/16/24px spacing, rounded 12–18px surfaces, tabular figures, accessible contrast, clear labels and focus. Color is supplementary, never the only indication. Avoid fake glass effects, excess gradients and unexplained metrics.
