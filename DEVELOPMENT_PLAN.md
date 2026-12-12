# Vya.pora Development Plan

## Phase 1 — Core Foundation & Architecture (Completed)
- Git repository, Python FastAPI sync backend, Supabase PostgreSQL schema, initial Flutter app & conditional storage abstractions.

## Phase 2 — Complete UI Development (Completed)
- Premium fintech light theme (deep navy + teal).
- 11 responsive screens (Splash, Onboarding, Dashboard, Customers, Inventory, Billing, Payments, Reports, Transaction History, Sync Center, Settings) for Android and Web.

## Phase 3 — Local Database & Offline Persistence (Completed)
- Structured models for Customers, Inventory, Transactions, Transaction History, and Settings.
- Shared repository interfaces (`CustomerRepository`, `InventoryRepository`, `TransactionRepository`, `PaymentRepository`, `HistoryRepository`, `SettingsRepository`).
- SQLite adapter (`sqflite`) for Android and IndexedDB adapter (`idb_shim`) for Web with schema versioning (`v2`) and atomic transactions.
- Connected all UI screens to real local persistence and removed temporary mock data.

## Phase 4 — Ledger, Billing, Payments & Inventory Business Logic (Completed)
- Dedicated services (`LedgerService`, `BillingService`, `PaymentService`, `InventoryService`, `TransactionHistoryService`, `DashboardService`).
- Decimal-safe `MoneyMath` (integer paise) calculations, overpayment & negative-stock guards, duplicate submission protection, and non-destructive transaction reversals.

## Phase 5 — Offline Sync Engine & Conflict Resolution (Completed)
- Persistent atomic `sync_outbox` in SQLite (v4) and IndexedDB (v3), `SyncService` with server health verification & exponential backoff, FastAPI `/api/v1/sync/*` endpoints with idempotent `operation_id` enforcement, Supabase PostgreSQL schema with RLS, and end-to-end tests (Scenarios A–G).

## Phase 6 — Reports, Analytics & Payment Reminders (Completed)
- `ReportsService` (Daily/Monthly reports, 7 date presets, Customer Outstanding, Inventory cost valuation), `ReminderService` (EN/HI/KN editable drafts), `ReportExportService` (CSV & PDF), and responsive `fl_chart` analytics.

## Phase 7 — Final Testing, Security, Performance & Hackathon Readiness (Completed)
- Security audit & hardening (`X-Merchant-Id` enforcement, RLS `WITH CHECK` policies, secret scan), SQLite v5 performance indexes, Transaction History pagination, isolated Hackathon Demo Mode (`DEMO_GUIDE.md`), and full E2E readiness tests.

