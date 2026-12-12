# Vya.pora — *Sync it, Trust it....*

Cross-platform offline-first merchant management application for **Android** and **Web** (HackIgnite 1.0 PS05).

## Architecture

- **Frontend (`frontend/`)**: Single shared Flutter + Dart codebase for Android and Web.
  - **Domain (`lib/domain/`)**: Platform-independent models (`MerchantTransaction`, `SyncQueueItem`, `SyncConflict`) and `LocalStore` repository interface.
  - **Local Persistence (`lib/data/local/`)**:
    - Android: SQLite via `sqflite` (`local_store_sqlite.dart`)
    - Web: IndexedDB via `idb_shim` (`local_store_indexeddb.dart`)
    - Selected via Dart conditional imports (`local_store_factory.dart`) so Web never imports `dart:io` or `sqflite`.
  - **Sync Engine (`lib/data/sync/sync_engine.dart`)**: Offline-first writes, persistent outbox queue, idempotent `client_tx_id` deduplication, optimistic concurrency conflict detection, and conflict resolution.
  - **Responsive UI (`lib/presentation/`)**: Adaptive `NavigationBar` on Android/mobile browsers and `NavigationRail` sidebar + `DataTable` + `fl_chart` analytics on desktop Web.
- **Backend (`backend/`)**: Python FastAPI service with `/api/v1/sync/push`, `/api/v1/sync/pull`, `/api/v1/sync/resolve`, `/api/v1/analytics/summary`, and `/health`.
- **Cloud Schema (`supabase/schema.sql`)**: PostgreSQL tables with `UNIQUE (merchant_id, client_tx_id)` idempotency constraint.

## Run & Build Commands

### 1. Backend (FastAPI)
```powershell
cd D:\Vya.pora\backend
D:\Vya.pora\backend\.venv\Scripts\uvicorn.exe app.main:app --reload --host 0.0.0.0 --port 8000
```

### 2. Run Web Locally (fixed port preserves IndexedDB origin across restarts)
```powershell
cd D:\Vya.pora\frontend
D:\flutter\bin\flutter.bat run -d chrome --web-port=8080
```

### 3. Run Android
```powershell
cd D:\Vya.pora\frontend
D:\flutter\bin\flutter.bat run -d android
```

### 4. Build Android APK
```powershell
cd D:\Vya.pora\frontend
D:\flutter\bin\flutter.bat build apk --release
```

### 5. Build Web Release
```powershell
cd D:\Vya.pora\frontend
D:\flutter\bin\flutter.bat build web --release
```

