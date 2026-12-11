# Dimal Finance — Flutter client

Native client for the local Dimal Finance API. It reads and writes the same ledger as the web
dashboard over `http://127.0.0.1:8000`; all monetary values remain integer EUR cents.

## Run

Start the API first (see the root [README](../README.md)), then, from this directory:

```powershell
flutter pub get
flutter run -d windows
```

If the API is unavailable, the client shows an error state with a retry action.

`GET /api/state` supplies current balances and reporting-month analytics; writes go through the
validated API routes with optimistic `revision` checks. The reporting month is determined by the
server using the Europe/Vilnius calendar. To target a different local port, build or run with
`--dart-define=DIMAL_PORT=8001`.

## Build

```powershell
flutter build windows
```

If the toolchain mishandles a non-ASCII project path, run the staging script from the repository
root instead:

```powershell
powershell -ExecutionPolicy Bypass -File client/build-windows.ps1
```

The release package is `build/windows/x64/runner/Release/`; distribute the whole folder.

## Demo mode

From the repository root, `python -m backend.demo` starts a disposable synthetic ledger and
launches the release client with `--demo-port`. Demo and normal databases are separated by an
`X-Dimal-Mode` guard, which is a configuration safeguard rather than authentication.

## Checks

```powershell
flutter analyze
flutter test
```

The `ios/` directory contains the scaffolded iOS project; building and verifying it requires
macOS/Xcode and has not been performed yet.
