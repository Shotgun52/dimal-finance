# Security policy

## Scope

Dimal Finance is a local, single-user prototype. It is designed to run on `127.0.0.1` on a
trusted machine. It is **not** ready for public, LAN or multi-user deployment.

Do not use it with real banking credentials, and do not connect real bank accounts before the
security gate described in [docs/ROADMAP.md](docs/ROADMAP.md) is complete.

## Data handling

- The SQLite ledger, JSON exports and `.env` files are git-ignored and must never be committed.
- Tests and the demo launcher use synthetic data in temporary databases.
- Do not paste real financial records, exports or credentials into issues, pull requests, logs
  or AI prompts.

## Reporting a vulnerability

Please use GitHub's private vulnerability reporting ("Security" → "Report a vulnerability") for
this repository instead of opening a public issue. Include reproduction steps with synthetic
data only.

Before any networked deployment, the project still needs authentication, per-query ownership
checks, TLS, CSRF review, secret management, encrypted backups and a threat review.
