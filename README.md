# Vya.pora — *Sync it, Trust it....*

Cross-platform offline-first merchant management application for **Android** and **Web** (HackIgnite 1.0 PS05).

## Current Phase: Phase 05 — Offline Sync Engine & Conflict Resolution

- **Persistent Outbox (`sync_outbox`)**: Every customer, product, sale, payment, stock movement, and reversal is atomically saved alongside its `OutboxOperation` (`operation_id`, `local_sequence`, `device_id`, `status`: `pending`/`syncing`/`synced`/`failed`/`conflict`).
- **SyncService (`frontend/lib/domain/services/sync_service.dart`)**: Verifies actual server `/health` before syncing, uploads in deterministic `local_sequence` order with exponential backoff retry, downloads remote changes via cursor pagination, and preserves failed operations.
- **Idempotency & Conflict Resolution**: Backend enforces `UNIQUE (merchant_id, operation_id)` across PostgreSQL/SQLite; financial transactions and stock movements are immutable; customer/product edits use optimistic concurrency (`base_version`) and create auditable `conflict_records`.
- **FastAPI Sync Endpoints**: `POST /api/v1/sync/operations`, `GET /api/v1/sync/changes`, `GET /api/v1/sync/status`, `GET /api/v1/sync/conflicts`, `POST /api/v1/sync/conflicts/resolve`, `GET /api/v1/sync/history`.
- **Supabase PostgreSQL (`supabase/schema.sql`)**: Full schema with foreign keys, unique operation constraints, and Row Level Security (RLS) policies.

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
