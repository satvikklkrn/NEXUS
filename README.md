# Vya.pora — *Sync it, Trust it....*

Cross-platform offline-first merchant management application for **Android** and **Web** (HackIgnite 1.0 PS05).

## Current Phase: Phase 07 — Final Testing, Security, Performance & Hackathon Readiness

- **Complete Offline-First Stack**: Flutter (Android APK + Web), SQLite (`sqflite` v5 with performance indexes), IndexedDB (`idb_shim` v3), Python FastAPI, and Supabase PostgreSQL with Row Level Security (`USING` + `WITH CHECK`).
- **Security Hardening**: Backend enforces `X-API-Key` (when configured) and strict `X-Merchant-Id` ownership checks (`401`/`403`), zero secrets in client source/Git, and decimal-safe `MoneyMath`.
- **Performance**: SQLite indexes on foreign keys, timestamps, `submission_id`, and `sync_outbox(status, local_sequence)`, plus paginated Transaction History.
- **Hackathon Demo Mode**: Isolated demo store (`vyapora_demo.db` / `vyapora_demo_idb`) toggled in **Settings**, never mixing with real merchant data. See [DEMO_GUIDE.md](file:///D:/Vya.pora/DEMO_GUIDE.md).

## Run & Build Commands

### Run Web Locally (fixed port preserves IndexedDB origin across refreshes)
```powershell
cd D:\Vya.pora\frontend
D:\flutter\bin\flutter.bat run -d chrome --web-port=8080
```

### Build Web Release
```powershell
cd D:\Vya.pora\frontend
D:\flutter\bin\flutter.bat build web --release
```

### Run Android (requires Java JDK + Android SDK)
```powershell
cd D:\Vya.pora\frontend
D:\flutter\bin\flutter.bat run -d android
```

### Build Android APK (requires Java JDK + Android SDK)
```powershell
cd D:\Vya.pora\frontend
D:\flutter\bin\flutter.bat build apk --release
```

### Run Automated Tests
```powershell
cd D:\Vya.pora\frontend
D:\flutter\bin\flutter.bat test
```
