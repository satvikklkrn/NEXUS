# Vya.pora Architecture

## 1. Cross-Platform Layering

```
Presentation (Screens & WorkspaceController)
        │
        ▼
Domain (Models & Repository Interfaces: VyaporaDatabase)
        │
        ├──► Android Adapter: SqliteVyaporaDatabase (sqflite, v2)
        └──► Web Adapter:     IndexedDbVyaporaDatabase (idb_shim, v2)
```

- **No business logic duplication**: Validation, atomic multi-entity updates (e.g., billing deducting inventory, updating customer credit, recording transaction, and appending audit history), and dashboard aggregations live behind `VyaporaDatabase` and `WorkspaceController`.
- **Conditional imports**: `vyapora_db_factory.dart` selects `vyapora_db_factory_io.dart` on Android/IO and `vyapora_db_factory_web.dart` on Web (`dart.library.js_interop` / `dart.library.html`).

## 2. Local Database Schema (Version 2)

1. **`customers`**: `id`, `name`, `phone`, `address`, `total_credit`, `total_paid`, `outstanding_balance`, `notes`, `created_at`, `updated_at`, `last_activity_at`
2. **`inventory`**: `id`, `name`, `sku`, `category`, `selling_price`, `purchase_price`, `current_stock`, `low_stock_threshold`, `unit`, `created_at`, `updated_at`
3. **`local_transactions`**: `id`, `tx_type` (`credit_sale`, `cash_sale`, `payment`, `stock_adjustment`), `customer_id`, `customer_name`, `item_details`, `total_amount`, `payment_amount`, `payment_method`, `timestamp`, `notes`, `sync_status`
4. **`transaction_history`**: `id`, `related_transaction_id`, `action_type`, `previous_value`, `new_value`, `timestamp` (preserved even if customers or products are edited/deleted)
5. **`app_settings`**: `key`, `value_json`

## 6. Phase 06 Reporting, Reminders & Export

- **Offline-First Reporting (`ReportsService`)**: Reads directly from local `VyaporaDatabase` stores (`local_transactions`, `customers`, `inventory`, `sync_outbox`), ensuring pending operations are counted once and flagged via `pendingSyncCount`.
- **Cash vs Credit Separation**: Unpaid credit portions are never counted in `paymentsReceived` or `totalPaymentsCollected`.
- **Cost-Only Inventory Valuation**: Sums `purchasePrice * stockQty` only for products with cost data; returns `null` when unavailable.
- **Reminders (`ReminderService`)**: Pure template generator for English, Hindi, and Kannada drafts; editing/copying/sharing never mutates ledger state.
- **Export (`ReportExportService`)**: Generates RFC-4180 CSV and A4 PDF (`package:pdf`) in memory and shares via `share_plus` (`XFile.fromData`) across Android and Web.

