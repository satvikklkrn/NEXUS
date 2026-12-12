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

## 5. Phase 05 Offline Sync & Conflict Resolution

- **Outbox Pattern**: Business writes and `sync_outbox` entries execute inside a single SQLite/IndexedDB transaction so no sale or payment is ever unqueued.
- **Deterministic Ordering**: Operations are ordered by `local_sequence` (customers/products created before dependent sales/payments); server records authoritative `server_ack_at`.
- **Idempotency**: Every client operation carries a UUIDv4 `operation_id`. The backend checks `sync_acknowledgements` (`UNIQUE (merchant_id, operation_id)`) and returns `status: "duplicate"` without re-applying.
- **Conflict Strategy**:
  - **Sales & Payments**: Immutable; corrections use `reversal` entries.
  - **Stock Movements**: Applied exactly once by `operation_id`; negative-resulting stock is rejected.
  - **Customer & Product Edits**: Optimistic concurrency (`base_version != server_version`) creates a `conflict_records` entry preserving both payloads for explicit user resolution (`keep_server` | `keep_client`).

