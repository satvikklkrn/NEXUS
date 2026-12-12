from __future__ import annotations

import json
import sqlite3
import uuid
from abc import ABC, abstractmethod
from datetime import datetime, timezone
from decimal import Decimal, ROUND_HALF_UP
from pathlib import Path
from typing import Any

from app.schemas.sync import (
    EntityConflictRecordSchema,
    OperationAck,
    OperationBatchRequest,
    OperationBatchResponse,
    OutboxOperationPayload,
    RemoteChangesResponse,
    ResolveEntityConflictRequest,
    SyncHistoryEntrySchema,
    SyncStatusResponse,
)


def _money(val: Any) -> Decimal:
    return Decimal(str(val)).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)


class OperationsSyncStore(ABC):
    """Phase 05 operation-based outbox synchronization store."""

    @abstractmethod
    def process_operations(self, request: OperationBatchRequest) -> OperationBatchResponse:
        raise NotImplementedError

    @abstractmethod
    def get_changes(
        self, merchant_id: str, cursor: datetime | None = None, limit: int = 100
    ) -> RemoteChangesResponse:
        raise NotImplementedError

    @abstractmethod
    def get_status(self, merchant_id: str) -> SyncStatusResponse:
        raise NotImplementedError

    @abstractmethod
    def get_conflicts(self, merchant_id: str) -> list[EntityConflictRecordSchema]:
        raise NotImplementedError

    @abstractmethod
    def resolve_conflict(
        self, request: ResolveEntityConflictRequest
    ) -> EntityConflictRecordSchema | None:
        raise NotImplementedError

    @abstractmethod
    def get_history(self, merchant_id: str, limit: int = 50) -> list[SyncHistoryEntrySchema]:
        raise NotImplementedError


class SQLiteOperationsSyncStore(OperationsSyncStore):
    """SQLite-backed Phase 05 store for local development and automated tests."""

    def __init__(self, db_path: str) -> None:
        self.db_path = db_path
        Path(db_path).parent.mkdir(parents=True, exist_ok=True)
        self._init_schema()

    def _connect(self) -> sqlite3.Connection:
        conn = sqlite3.connect(self.db_path)
        conn.row_factory = sqlite3.Row
        return conn

    def _init_schema(self) -> None:
        with self._connect() as conn:
            conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS customers (
                    id TEXT PRIMARY KEY,
                    merchant_id TEXT NOT NULL,
                    name TEXT NOT NULL,
                    phone TEXT NOT NULL,
                    address TEXT NOT NULL DEFAULT '',
                    total_credit REAL NOT NULL DEFAULT 0,
                    total_paid REAL NOT NULL DEFAULT 0,
                    outstanding_balance REAL NOT NULL DEFAULT 0,
                    notes TEXT NOT NULL DEFAULT '',
                    version INTEGER NOT NULL DEFAULT 1,
                    deleted_at TEXT NULL,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS products (
                    id TEXT PRIMARY KEY,
                    merchant_id TEXT NOT NULL,
                    name TEXT NOT NULL,
                    sku TEXT NOT NULL,
                    category TEXT NOT NULL DEFAULT 'General',
                    selling_price REAL NOT NULL,
                    purchase_price REAL NULL,
                    current_stock INTEGER NOT NULL DEFAULT 0,
                    low_stock_threshold INTEGER NOT NULL DEFAULT 5,
                    unit TEXT NOT NULL DEFAULT 'unit',
                    version INTEGER NOT NULL DEFAULT 1,
                    deleted_at TEXT NULL,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS suppliers (
                    id TEXT PRIMARY KEY,
                    merchant_id TEXT NOT NULL,
                    name TEXT NOT NULL,
                    phone TEXT NOT NULL,
                    address TEXT NOT NULL DEFAULT '',
                    total_purchases REAL NOT NULL DEFAULT 0,
                    total_paid REAL NOT NULL DEFAULT 0,
                    payable_balance REAL NOT NULL DEFAULT 0,
                    notes TEXT NOT NULL DEFAULT '',
                    version INTEGER NOT NULL DEFAULT 1,
                    deleted_at TEXT NULL,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS supplier_transactions (
                    id TEXT PRIMARY KEY,
                    merchant_id TEXT NOT NULL,
                    operation_id TEXT NOT NULL,
                    supplier_id TEXT NOT NULL,
                    supplier_name TEXT NOT NULL DEFAULT '',
                    tx_type TEXT NOT NULL,
                    amount REAL NOT NULL,
                    payment_method TEXT NOT NULL,
                    notes TEXT NOT NULL DEFAULT '',
                    created_at TEXT NOT NULL,
                    UNIQUE (merchant_id, operation_id)
                );
                CREATE TABLE IF NOT EXISTS team_members (
                    id TEXT PRIMARY KEY,
                    merchant_id TEXT NOT NULL,
                    name TEXT NOT NULL,
                    phone TEXT NOT NULL,
                    role TEXT NOT NULL,
                    relationship TEXT NOT NULL DEFAULT '',
                    status TEXT NOT NULL DEFAULT 'active',
                    device_name TEXT NOT NULL DEFAULT 'Authorized Device',
                    can_manage_finance INTEGER NOT NULL DEFAULT 0,
                    can_manage_settings INTEGER NOT NULL DEFAULT 0,
                    last_sync_at TEXT NOT NULL,
                    version INTEGER NOT NULL DEFAULT 1,
                    deleted_at TEXT NULL,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS merchant_settings (
                    merchant_id TEXT PRIMARY KEY,
                    settings_json TEXT NOT NULL,
                    version INTEGER NOT NULL DEFAULT 1,
                    updated_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS sales (
                    id TEXT PRIMARY KEY,
                    merchant_id TEXT NOT NULL,
                    operation_id TEXT NOT NULL,
                    customer_id TEXT NULL,
                    tx_type TEXT NOT NULL,
                    item_details TEXT NOT NULL DEFAULT '',
                    total_amount REAL NOT NULL,
                    payment_amount REAL NOT NULL,
                    payment_method TEXT NOT NULL,
                    notes TEXT NOT NULL DEFAULT '',
                    created_at TEXT NOT NULL,
                    UNIQUE (merchant_id, operation_id)
                );
                CREATE TABLE IF NOT EXISTS payments (
                    id TEXT PRIMARY KEY,
                    merchant_id TEXT NOT NULL,
                    operation_id TEXT NOT NULL,
                    customer_id TEXT NOT NULL,
                    amount REAL NOT NULL,
                    payment_method TEXT NOT NULL,
                    notes TEXT NOT NULL DEFAULT '',
                    created_at TEXT NOT NULL,
                    UNIQUE (merchant_id, operation_id)
                );
                CREATE TABLE IF NOT EXISTS stock_movements (
                    id TEXT PRIMARY KEY,
                    merchant_id TEXT NOT NULL,
                    operation_id TEXT NOT NULL,
                    product_id TEXT NOT NULL,
                    delta_qty INTEGER NOT NULL,
                    reason TEXT NOT NULL DEFAULT '',
                    created_at TEXT NOT NULL,
                    UNIQUE (merchant_id, operation_id)
                );
                CREATE TABLE IF NOT EXISTS sync_operations (
                    operation_id TEXT NOT NULL,
                    merchant_id TEXT NOT NULL,
                    entity_id TEXT NOT NULL,
                    entity_type TEXT NOT NULL,
                    operation_type TEXT NOT NULL,
                    device_id TEXT NOT NULL,
                    user_id TEXT NOT NULL,
                    client_timestamp TEXT NOT NULL,
                    local_sequence INTEGER NOT NULL,
                    payload_json TEXT NOT NULL,
                    server_ack_at TEXT NOT NULL,
                    PRIMARY KEY (merchant_id, operation_id)
                );
                CREATE TABLE IF NOT EXISTS sync_acknowledgements (
                    merchant_id TEXT NOT NULL,
                    operation_id TEXT NOT NULL,
                    entity_id TEXT NOT NULL,
                    status TEXT NOT NULL,
                    server_version INTEGER NULL,
                    detail TEXT NOT NULL DEFAULT '',
                    conflict_id TEXT NULL,
                    server_ack_at TEXT NOT NULL,
                    PRIMARY KEY (merchant_id, operation_id)
                );
                CREATE TABLE IF NOT EXISTS conflict_records (
                    id TEXT PRIMARY KEY,
                    merchant_id TEXT NOT NULL,
                    entity_id TEXT NOT NULL,
                    entity_type TEXT NOT NULL,
                    conflicting_field TEXT NOT NULL,
                    local_version INTEGER NOT NULL,
                    server_version INTEGER NOT NULL,
                    device_id TEXT NOT NULL,
                    local_payload_json TEXT NOT NULL,
                    server_payload_json TEXT NOT NULL,
                    resolution_status TEXT NOT NULL DEFAULT 'unresolved',
                    resolution_details TEXT NOT NULL DEFAULT '',
                    created_at TEXT NOT NULL,
                    resolved_at TEXT NULL
                );
                CREATE TABLE IF NOT EXISTS transaction_history (
                    id TEXT PRIMARY KEY,
                    merchant_id TEXT NOT NULL,
                    related_transaction_id TEXT NOT NULL,
                    action_type TEXT NOT NULL,
                    previous_value TEXT NOT NULL DEFAULT '',
                    new_value TEXT NOT NULL DEFAULT '',
                    related_entity_id TEXT NOT NULL DEFAULT '',
                    description TEXT NOT NULL DEFAULT '',
                    created_at TEXT NOT NULL
                );
                """
            )
            for table in ("customers", "products"):
                cols = {
                    r["name"]
                    for r in conn.execute(f"PRAGMA table_info({table})").fetchall()
                }
                if "deleted_at" not in cols:
                    conn.execute(
                        f"ALTER TABLE {table} ADD COLUMN deleted_at TEXT NULL"
                    )

    def _record_ack(
        self,
        conn: sqlite3.Connection,
        merchant_id: str,
        op: OutboxOperationPayload,
        status: str,
        now: datetime,
        server_version: int | None = None,
        detail: str = "",
        conflict_id: str | None = None,
    ) -> OperationAck:
        conn.execute(
            """
            INSERT OR IGNORE INTO sync_operations (
                operation_id, merchant_id, entity_id, entity_type, operation_type,
                device_id, user_id, client_timestamp, local_sequence, payload_json, server_ack_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                op.operation_id,
                merchant_id,
                op.entity_id,
                op.entity_type,
                op.operation_type,
                op.device_id,
                op.user_id,
                op.client_timestamp.isoformat(),
                op.local_sequence,
                json.dumps(op.payload),
                now.isoformat(),
            ),
        )
        conn.execute(
            """
            INSERT OR REPLACE INTO sync_acknowledgements (
                merchant_id, operation_id, entity_id, status, server_version, detail, conflict_id, server_ack_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                merchant_id,
                op.operation_id,
                op.entity_id,
                status,
                server_version,
                detail,
                conflict_id,
                now.isoformat(),
            ),
        )
        return OperationAck(
            operation_id=op.operation_id,
            entity_id=op.entity_id,
            status=status,  # type: ignore[arg-type]
            server_version=server_version,
            server_ack_at=now,
            detail=detail,
            conflict_id=conflict_id,
        )

    def process_operations(self, request: OperationBatchRequest) -> OperationBatchResponse:
        now = datetime.now(timezone.utc)
        acks: list[OperationAck] = []
        ordered_ops = sorted(request.operations, key=lambda o: o.local_sequence)

        with self._connect() as conn:
            for op in ordered_ops:
                # 1. Idempotency check
                existing_ack = conn.execute(
                    """
                    SELECT * FROM sync_acknowledgements
                    WHERE merchant_id = ? AND operation_id = ?
                    """,
                    (request.merchant_id, op.operation_id),
                ).fetchone()
                if existing_ack is not None:
                    acks.append(
                        OperationAck(
                            operation_id=op.operation_id,
                            entity_id=existing_ack["entity_id"],
                            status="duplicate",
                            server_version=existing_ack["server_version"],
                            server_ack_at=datetime.fromisoformat(existing_ack["server_ack_at"]),
                            detail=f"Duplicate operation ignored (original: {existing_ack['status']})",
                            conflict_id=existing_ack["conflict_id"],
                        )
                    )
                    continue

                try:
                    ack = self._apply_operation(conn, request.merchant_id, op, now)
                except Exception as exc:  # noqa: BLE001
                    ack = self._record_ack(
                        conn,
                        request.merchant_id,
                        op,
                        "rejected",
                        now,
                        detail=str(exc),
                    )
                acks.append(ack)

        return OperationBatchResponse(acknowledgements=acks, server_time=now)

    def _apply_operation(
        self,
        conn: sqlite3.Connection,
        merchant_id: str,
        op: OutboxOperationPayload,
        now: datetime,
    ) -> OperationAck:
        p = op.payload

        if op.operation_type == "customer_create":
            existing = conn.execute(
                "SELECT * FROM customers WHERE id = ? AND merchant_id = ?",
                (op.entity_id, merchant_id),
            ).fetchone()
            if existing is not None:
                return self._record_ack(
                    conn, merchant_id, op, "duplicate", now, server_version=existing["version"]
                )
            opening = _money(p.get("opening_balance", 0))
            if opening < 0:
                raise ValueError("Opening balance cannot be negative")
            conn.execute(
                """
                INSERT INTO customers (
                    id, merchant_id, name, phone, address, total_credit, total_paid,
                    outstanding_balance, notes, version, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    op.entity_id,
                    merchant_id,
                    str(p["name"]).strip(),
                    str(p["phone"]).strip(),
                    str(p.get("address", "")).strip(),
                    float(opening),
                    0.0,
                    float(opening),
                    str(p.get("notes", "")).strip(),
                    1,
                    now.isoformat(),
                    now.isoformat(),
                ),
            )
            return self._record_ack(conn, merchant_id, op, "accepted", now, server_version=1)

        if op.operation_type == "customer_update":
            existing = conn.execute(
                "SELECT * FROM customers WHERE id = ? AND merchant_id = ?",
                (op.entity_id, merchant_id),
            ).fetchone()
            if existing is None:
                raise ValueError(f"Customer {op.entity_id} not found on server")
            base_version = int(p.get("base_version", 1))
            server_version = int(existing["version"])
            if base_version != server_version:
                conflict_id = str(uuid.uuid4())
                server_payload = {
                    "name": existing["name"],
                    "phone": existing["phone"],
                    "address": existing["address"],
                    "notes": existing["notes"],
                    "version": server_version,
                }
                conn.execute(
                    """
                    INSERT INTO conflict_records (
                        id, merchant_id, entity_id, entity_type, conflicting_field,
                        local_version, server_version, device_id, local_payload_json,
                        server_payload_json, resolution_status, created_at
                    ) VALUES (?, ?, ?, 'customer', 'profile', ?, ?, ?, ?, ?, 'unresolved', ?)
                    """,
                    (
                        conflict_id,
                        merchant_id,
                        op.entity_id,
                        base_version,
                        server_version,
                        op.device_id,
                        json.dumps(p),
                        json.dumps(server_payload),
                        now.isoformat(),
                    ),
                )
                return self._record_ack(
                    conn,
                    merchant_id,
                    op,
                    "conflict",
                    now,
                    server_version=server_version,
                    detail="Customer profile edited on another device",
                    conflict_id=conflict_id,
                )

            next_ver = server_version + 1
            conn.execute(
                """
                UPDATE customers
                SET name = ?, phone = ?, address = ?, notes = ?, version = ?, updated_at = ?
                WHERE id = ? AND merchant_id = ?
                """,
                (
                    str(p.get("name", existing["name"])).strip(),
                    str(p.get("phone", existing["phone"])).strip(),
                    str(p.get("address", existing["address"])).strip(),
                    str(p.get("notes", existing["notes"])).strip(),
                    next_ver,
                    now.isoformat(),
                    op.entity_id,
                    merchant_id,
                ),
            )
            return self._record_ack(conn, merchant_id, op, "accepted", now, server_version=next_ver)

        if op.operation_type == "product_create":
            existing = conn.execute(
                "SELECT * FROM products WHERE id = ? AND merchant_id = ?",
                (op.entity_id, merchant_id),
            ).fetchone()
            if existing is not None:
                return self._record_ack(
                    conn, merchant_id, op, "duplicate", now, server_version=existing["version"]
                )
            stock = int(p.get("current_stock", 0))
            if stock < 0:
                raise ValueError("Initial stock cannot be negative")
            conn.execute(
                """
                INSERT INTO products (
                    id, merchant_id, name, sku, category, selling_price, purchase_price,
                    current_stock, low_stock_threshold, unit, version, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    op.entity_id,
                    merchant_id,
                    str(p["name"]).strip(),
                    str(p.get("sku", "")).strip(),
                    str(p.get("category", "General")).strip(),
                    float(_money(p["selling_price"])),
                    float(_money(p["purchase_price"])) if p.get("purchase_price") is not None else None,
                    stock,
                    int(p.get("low_stock_threshold", 5)),
                    str(p.get("unit", "unit")).strip(),
                    1,
                    now.isoformat(),
                    now.isoformat(),
                ),
            )
            return self._record_ack(conn, merchant_id, op, "accepted", now, server_version=1)

        if op.operation_type == "product_update":
            existing = conn.execute(
                "SELECT * FROM products WHERE id = ? AND merchant_id = ?",
                (op.entity_id, merchant_id),
            ).fetchone()
            if existing is None:
                raise ValueError(f"Product {op.entity_id} not found on server")
            base_version = int(p.get("base_version", 1))
            server_version = int(existing["version"])
            if base_version != server_version:
                conflict_id = str(uuid.uuid4())
                server_payload = {
                    "name": existing["name"],
                    "sku": existing["sku"],
                    "category": existing["category"],
                    "selling_price": existing["selling_price"],
                    "low_stock_threshold": existing["low_stock_threshold"],
                    "unit": existing["unit"],
                    "version": server_version,
                }
                conn.execute(
                    """
                    INSERT INTO conflict_records (
                        id, merchant_id, entity_id, entity_type, conflicting_field,
                        local_version, server_version, device_id, local_payload_json,
                        server_payload_json, resolution_status, created_at
                    ) VALUES (?, ?, ?, 'product', 'details', ?, ?, ?, ?, ?, 'unresolved', ?)
                    """,
                    (
                        conflict_id,
                        merchant_id,
                        op.entity_id,
                        base_version,
                        server_version,
                        op.device_id,
                        json.dumps(p),
                        json.dumps(server_payload),
                        now.isoformat(),
                    ),
                )
                return self._record_ack(
                    conn,
                    merchant_id,
                    op,
                    "conflict",
                    now,
                    server_version=server_version,
                    detail="Product details edited on another device",
                    conflict_id=conflict_id,
                )

            next_ver = server_version + 1
            conn.execute(
                """
                UPDATE products
                SET name = ?, sku = ?, category = ?, selling_price = ?,
                    low_stock_threshold = ?, unit = ?, version = ?, updated_at = ?
                WHERE id = ? AND merchant_id = ?
                """,
                (
                    str(p.get("name", existing["name"])).strip(),
                    str(p.get("sku", existing["sku"])).strip(),
                    str(p.get("category", existing["category"])).strip(),
                    float(_money(p.get("selling_price", existing["selling_price"]))),
                    int(p.get("low_stock_threshold", existing["low_stock_threshold"])),
                    str(p.get("unit", existing["unit"])).strip(),
                    next_ver,
                    now.isoformat(),
                    op.entity_id,
                    merchant_id,
                ),
            )
            return self._record_ack(conn, merchant_id, op, "accepted", now, server_version=next_ver)

        if op.operation_type in ("stock_addition", "stock_reduction", "stock_adjustment"):
            product_id = str(p["product_id"])
            delta_qty = int(p["delta_qty"])
            prod = conn.execute(
                "SELECT * FROM products WHERE id = ? AND merchant_id = ?",
                (product_id, merchant_id),
            ).fetchone()
            if prod is None:
                raise ValueError(f"Product {product_id} not found on server")
            next_stock = int(prod["current_stock"]) + delta_qty
            if next_stock < 0:
                raise ValueError(
                    f"Stock movement rejected: would make stock negative ({next_stock})"
                )
            conn.execute(
                """
                INSERT INTO stock_movements (id, merchant_id, operation_id, product_id, delta_qty, reason, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    str(uuid.uuid4()),
                    merchant_id,
                    op.operation_id,
                    product_id,
                    delta_qty,
                    str(p.get("reason", "")),
                    now.isoformat(),
                ),
            )
            conn.execute(
                "UPDATE products SET current_stock = ?, updated_at = ? WHERE id = ? AND merchant_id = ?",
                (next_stock, now.isoformat(), product_id, merchant_id),
            )
            return self._record_ack(conn, merchant_id, op, "accepted", now)

        if op.operation_type in ("cash_sale", "credit_sale"):
            customer_id = p.get("customer_id")
            items = p.get("items", [])
            if not items:
                raise ValueError("Sale must contain at least one item")
            # Server recalculates total from authoritative product prices
            calc_total = Decimal("0.00")
            stock_updates: list[tuple[str, int, int]] = []
            for item in items:
                prod_id = str(item["product_id"])
                qty = int(item["quantity"])
                if qty <= 0:
                    raise ValueError("Sale item quantity must be positive")
                prod = conn.execute(
                    "SELECT * FROM products WHERE id = ? AND merchant_id = ?",
                    (prod_id, merchant_id),
                ).fetchone()
                if prod is None:
                    raise ValueError(f"Product {prod_id} not found on server")
                if int(prod["current_stock"]) < qty:
                    raise ValueError(
                        f"Insufficient server stock for {prod['name']}: available {prod['current_stock']}, requested {qty}"
                    )
                calc_total += _money(prod["selling_price"]) * qty
                stock_updates.append((prod_id, -qty, int(prod["current_stock"]) - qty))

            paid = _money(p.get("payment_amount", 0))
            if paid < 0 or paid > calc_total:
                raise ValueError("Invalid payment amount for sale")
            credit_due = calc_total - paid
            tx_type = "credit_sale" if credit_due > 0 else "cash_sale"

            if customer_id:
                cust = conn.execute(
                    "SELECT * FROM customers WHERE id = ? AND merchant_id = ?",
                    (customer_id, merchant_id),
                ).fetchone()
                if cust is None:
                    raise ValueError(f"Customer {customer_id} not found on server")
                next_credit = _money(cust["total_credit"]) + credit_due
                next_paid = _money(cust["total_paid"]) + paid
                next_bal = _money(cust["outstanding_balance"]) + credit_due
                conn.execute(
                    """
                    UPDATE customers
                    SET total_credit = ?, total_paid = ?, outstanding_balance = ?, updated_at = ?
                    WHERE id = ? AND merchant_id = ?
                    """,
                    (
                        float(next_credit),
                        float(next_paid),
                        float(next_bal),
                        now.isoformat(),
                        customer_id,
                        merchant_id,
                    ),
                )

            for prod_id, delta_qty, next_stock in stock_updates:
                conn.execute(
                    """
                    INSERT INTO stock_movements (id, merchant_id, operation_id, product_id, delta_qty, reason, created_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    """,
                    (
                        str(uuid.uuid4()),
                        merchant_id,
                        f"{op.operation_id}:{prod_id}",
                        prod_id,
                        delta_qty,
                        f"Sale {op.entity_id}",
                        now.isoformat(),
                    ),
                )
                conn.execute(
                    "UPDATE products SET current_stock = ?, updated_at = ? WHERE id = ? AND merchant_id = ?",
                    (next_stock, now.isoformat(), prod_id, merchant_id),
                )

            conn.execute(
                """
                INSERT INTO sales (
                    id, merchant_id, operation_id, customer_id, tx_type, item_details,
                    total_amount, payment_amount, payment_method, notes, created_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    op.entity_id,
                    merchant_id,
                    op.operation_id,
                    customer_id,
                    tx_type,
                    str(p.get("item_details", "")),
                    float(calc_total),
                    float(paid),
                    str(p.get("payment_method", "cash")),
                    str(p.get("notes", "")),
                    now.isoformat(),
                ),
            )
            return self._record_ack(conn, merchant_id, op, "accepted", now)

        if op.operation_type == "payment":
            customer_id = str(p["customer_id"])
            amount = _money(p["amount"])
            if amount <= 0:
                raise ValueError("Payment amount must be positive")
            cust = conn.execute(
                "SELECT * FROM customers WHERE id = ? AND merchant_id = ?",
                (customer_id, merchant_id),
            ).fetchone()
            if cust is None:
                raise ValueError(f"Customer {customer_id} not found on server")
            if amount > _money(cust["outstanding_balance"]):
                raise ValueError(
                    f"Payment {amount} exceeds server outstanding balance {cust['outstanding_balance']}"
                )
            next_paid = _money(cust["total_paid"]) + amount
            next_bal = max(Decimal("0.00"), _money(cust["outstanding_balance"]) - amount)
            conn.execute(
                """
                UPDATE customers SET total_paid = ?, outstanding_balance = ?, updated_at = ?
                WHERE id = ? AND merchant_id = ?
                """,
                (float(next_paid), float(next_bal), now.isoformat(), customer_id, merchant_id),
            )
            conn.execute(
                """
                INSERT INTO payments (id, merchant_id, operation_id, customer_id, amount, payment_method, notes, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    op.entity_id,
                    merchant_id,
                    op.operation_id,
                    customer_id,
                    float(amount),
                    str(p.get("payment_method", "cash")),
                    str(p.get("notes", "")),
                    now.isoformat(),
                ),
            )
            return self._record_ack(conn, merchant_id, op, "accepted", now)

        if op.operation_type == "reversal":
            target_id = str(p["target_transaction_id"])
            reason = str(p.get("reason", "Reversal"))
            conn.execute(
                """
                INSERT INTO transaction_history (
                    id, merchant_id, related_transaction_id, action_type,
                    previous_value, new_value, related_entity_id, description, created_at
                ) VALUES (?, ?, ?, 'transaction_reversed', '', '0.00', ?, ?, ?)
                """,
                (
                    str(uuid.uuid4()),
                    merchant_id,
                    target_id,
                    op.entity_id,
                    reason,
                    now.isoformat(),
                ),
            )
            return self._record_ack(conn, merchant_id, op, "accepted", now)

        if op.operation_type == "customer_delete":
            row = conn.execute(
                "SELECT * FROM customers WHERE id = ? AND merchant_id = ?",
                (op.entity_id, merchant_id),
            ).fetchone()
            if row is not None and row["deleted_at"] is None:
                base_version = int(p.get("base_version", row["version"]))
                server_version = int(row["version"])
                if base_version > 0 and base_version != server_version:
                    conflict_id = str(uuid.uuid4())
                    conn.execute(
                        """
                        INSERT INTO conflict_records (
                            id, merchant_id, entity_id, entity_type, conflicting_field,
                            local_version, server_version, device_id,
                            local_payload_json, server_payload_json,
                            resolution_status, created_at
                        ) VALUES (?, ?, ?, 'customer', 'delete', ?, ?, ?, ?, ?, 'unresolved', ?)
                        """,
                        (
                            conflict_id,
                            merchant_id,
                            op.entity_id,
                            base_version,
                            server_version,
                            op.device_id,
                            json.dumps(p),
                            json.dumps(dict(row)),
                            now.isoformat(),
                        ),
                    )
                    return self._record_ack(
                        conn,
                        merchant_id,
                        op,
                        "conflict",
                        now,
                        server_version=server_version,
                        detail="Customer edited on another device before deletion",
                        conflict_id=conflict_id,
                    )
                conn.execute(
                    """
                    UPDATE customers
                    SET deleted_at = ?, version = version + 1, updated_at = ?
                    WHERE id = ? AND merchant_id = ?
                    """,
                    (now.isoformat(), now.isoformat(), op.entity_id, merchant_id),
                )
            return self._record_ack(conn, merchant_id, op, "accepted", now)

        if op.operation_type == "product_delete":
            row = conn.execute(
                "SELECT * FROM products WHERE id = ? AND merchant_id = ?",
                (op.entity_id, merchant_id),
            ).fetchone()
            if row is not None and row["deleted_at"] is None:
                base_version = int(p.get("base_version", row["version"]))
                server_version = int(row["version"])
                if base_version > 0 and base_version != server_version:
                    conflict_id = str(uuid.uuid4())
                    conn.execute(
                        """
                        INSERT INTO conflict_records (
                            id, merchant_id, entity_id, entity_type, conflicting_field,
                            local_version, server_version, device_id,
                            local_payload_json, server_payload_json,
                            resolution_status, created_at
                        ) VALUES (?, ?, ?, 'product', 'delete', ?, ?, ?, ?, ?, 'unresolved', ?)
                        """,
                        (
                            conflict_id,
                            merchant_id,
                            op.entity_id,
                            base_version,
                            server_version,
                            op.device_id,
                            json.dumps(p),
                            json.dumps(dict(row)),
                            now.isoformat(),
                        ),
                    )
                    return self._record_ack(
                        conn,
                        merchant_id,
                        op,
                        "conflict",
                        now,
                        server_version=server_version,
                        detail="Product edited on another device before deletion",
                        conflict_id=conflict_id,
                    )
                conn.execute(
                    """
                    UPDATE products
                    SET deleted_at = ?, version = version + 1, updated_at = ?
                    WHERE id = ? AND merchant_id = ?
                    """,
                    (now.isoformat(), now.isoformat(), op.entity_id, merchant_id),
                )
            return self._record_ack(conn, merchant_id, op, "accepted", now)

        if op.operation_type == "supplier_create":
            opening = float(_money(p.get("opening_payable", 0.0)))
            conn.execute(
                """
                INSERT OR IGNORE INTO suppliers (
                    id, merchant_id, name, phone, address,
                    total_purchases, total_paid, payable_balance, notes,
                    version, deleted_at, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, 0, ?, ?, 1, NULL, ?, ?)
                """,
                (
                    op.entity_id,
                    merchant_id,
                    str(p.get("name", "")).strip(),
                    str(p.get("phone", "")).strip(),
                    str(p.get("address", "")).strip(),
                    opening,
                    opening,
                    str(p.get("notes", "")).strip(),
                    op.client_timestamp.isoformat(),
                    now.isoformat(),
                ),
            )
            return self._record_ack(conn, merchant_id, op, "accepted", now, server_version=1)

        if op.operation_type == "supplier_update":
            row = conn.execute(
                "SELECT * FROM suppliers WHERE id = ? AND merchant_id = ?",
                (op.entity_id, merchant_id),
            ).fetchone()
            if row is None:
                return self._record_ack(
                    conn, merchant_id, op, "rejected", now, detail="Supplier not found"
                )
            base_version = int(p.get("base_version", 1))
            server_version = int(row["version"])
            if base_version != server_version:
                conflict_id = str(uuid.uuid4())
                conn.execute(
                    """
                    INSERT INTO conflict_records (
                        id, merchant_id, entity_id, entity_type, conflicting_field,
                        local_version, server_version, device_id,
                        local_payload_json, server_payload_json,
                        resolution_status, created_at
                    ) VALUES (?, ?, ?, 'supplier', 'profile', ?, ?, ?, ?, ?, 'unresolved', ?)
                    """,
                    (
                        conflict_id,
                        merchant_id,
                        op.entity_id,
                        base_version,
                        server_version,
                        op.device_id,
                        json.dumps(p),
                        json.dumps(dict(row)),
                        now.isoformat(),
                    ),
                )
                return self._record_ack(
                    conn,
                    merchant_id,
                    op,
                    "conflict",
                    now,
                    server_version=server_version,
                    detail="Supplier conflict detected",
                    conflict_id=conflict_id,
                )
            new_version = server_version + 1
            conn.execute(
                """
                UPDATE suppliers
                SET name = ?, phone = ?, address = ?, notes = ?,
                    version = ?, updated_at = ?
                WHERE id = ? AND merchant_id = ?
                """,
                (
                    str(p.get("name", row["name"])).strip(),
                    str(p.get("phone", row["phone"])).strip(),
                    str(p.get("address", row["address"])).strip(),
                    str(p.get("notes", row["notes"])).strip(),
                    new_version,
                    now.isoformat(),
                    op.entity_id,
                    merchant_id,
                ),
            )
            return self._record_ack(conn, merchant_id, op, "accepted", now, server_version=new_version)

        if op.operation_type == "supplier_delete":
            row = conn.execute(
                "SELECT * FROM suppliers WHERE id = ? AND merchant_id = ?",
                (op.entity_id, merchant_id),
            ).fetchone()
            if row is not None and row["deleted_at"] is None:
                conn.execute(
                    """
                    UPDATE suppliers
                    SET deleted_at = ?, version = version + 1, updated_at = ?
                    WHERE id = ? AND merchant_id = ?
                    """,
                    (now.isoformat(), now.isoformat(), op.entity_id, merchant_id),
                )
            return self._record_ack(conn, merchant_id, op, "accepted", now)

        if op.operation_type in ("supplier_purchase", "supplier_payment"):
            supplier_id = str(p.get("supplier_id", ""))
            sup = conn.execute(
                "SELECT * FROM suppliers WHERE id = ? AND merchant_id = ?",
                (supplier_id, merchant_id),
            ).fetchone()
            if sup is None:
                return self._record_ack(
                    conn, merchant_id, op, "rejected", now, detail="Supplier not found"
                )
            amount = _money(p.get("amount", 0))
            if amount <= 0:
                return self._record_ack(
                    conn, merchant_id, op, "rejected", now, detail="Amount must be > 0"
                )
            tx_type = "purchase" if op.operation_type == "supplier_purchase" else "payment"
            if tx_type == "payment" and float(amount) > float(sup["payable_balance"]) + 1e-6:
                return self._record_ack(
                    conn,
                    merchant_id,
                    op,
                    "rejected",
                    now,
                    detail="Payment exceeds supplier payable balance",
                )
            conn.execute(
                """
                INSERT INTO supplier_transactions (
                    id, merchant_id, operation_id, supplier_id, supplier_name,
                    tx_type, amount, payment_method, notes, created_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    op.entity_id,
                    merchant_id,
                    op.operation_id,
                    supplier_id,
                    str(sup["name"]),
                    tx_type,
                    float(amount),
                    str(p.get("payment_method", "cash")),
                    str(p.get("notes", "")),
                    now.isoformat(),
                ),
            )
            if tx_type == "purchase":
                new_purchases = float(_money(sup["total_purchases"]) + amount)
                new_paid = float(_money(sup["total_paid"]))
            else:
                new_purchases = float(_money(sup["total_purchases"]))
                new_paid = float(_money(sup["total_paid"]) + amount)
            new_payable = max(0.0, float(_money(new_purchases - new_paid)))
            conn.execute(
                """
                UPDATE suppliers
                SET total_purchases = ?, total_paid = ?, payable_balance = ?,
                    version = version + 1, updated_at = ?
                WHERE id = ? AND merchant_id = ?
                """,
                (new_purchases, new_paid, new_payable, now.isoformat(), supplier_id, merchant_id),
            )
            return self._record_ack(conn, merchant_id, op, "accepted", now)

        if op.operation_type == "team_create":
            conn.execute(
                """
                INSERT OR IGNORE INTO team_members (
                    id, merchant_id, name, phone, role, relationship, status,
                    device_name, can_manage_finance, can_manage_settings,
                    last_sync_at, version, deleted_at, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, NULL, ?, ?)
                """,
                (
                    op.entity_id,
                    merchant_id,
                    str(p.get("name", "")).strip(),
                    str(p.get("phone", "")).strip(),
                    str(p.get("role", "Staff")).strip(),
                    str(p.get("relationship", "Staff")).strip(),
                    str(p.get("status", "active")).strip(),
                    str(p.get("device_name", "Authorized Device")).strip(),
                    1 if p.get("can_manage_finance") else 0,
                    1 if p.get("can_manage_settings") else 0,
                    str(p.get("last_sync_at", op.client_timestamp.isoformat())),
                    op.client_timestamp.isoformat(),
                    now.isoformat(),
                ),
            )
            return self._record_ack(conn, merchant_id, op, "accepted", now, server_version=1)

        if op.operation_type == "team_update":
            row = conn.execute(
                "SELECT * FROM team_members WHERE id = ? AND merchant_id = ?",
                (op.entity_id, merchant_id),
            ).fetchone()
            if row is None:
                return self._record_ack(
                    conn, merchant_id, op, "rejected", now, detail="Team member not found"
                )
            new_version = int(row["version"]) + 1
            conn.execute(
                """
                UPDATE team_members
                SET role = ?, status = ?, can_manage_finance = ?,
                    can_manage_settings = ?, version = ?, updated_at = ?
                WHERE id = ? AND merchant_id = ?
                """,
                (
                    str(p.get("role", row["role"])),
                    str(p.get("status", row["status"])),
                    1 if p.get("can_manage_finance", row["can_manage_finance"]) else 0,
                    1 if p.get("can_manage_settings", row["can_manage_settings"]) else 0,
                    new_version,
                    now.isoformat(),
                    op.entity_id,
                    merchant_id,
                ),
            )
            return self._record_ack(conn, merchant_id, op, "accepted", now, server_version=new_version)

        if op.operation_type == "team_delete":
            row = conn.execute(
                "SELECT * FROM team_members WHERE id = ? AND merchant_id = ?",
                (op.entity_id, merchant_id),
            ).fetchone()
            if row is not None and row["deleted_at"] is None:
                conn.execute(
                    """
                    UPDATE team_members
                    SET deleted_at = ?, status = 'deleted', version = version + 1, updated_at = ?
                    WHERE id = ? AND merchant_id = ?
                    """,
                    (now.isoformat(), now.isoformat(), op.entity_id, merchant_id),
                )
            return self._record_ack(conn, merchant_id, op, "accepted", now)

        if op.operation_type == "settings_update":
            existing = conn.execute(
                "SELECT * FROM merchant_settings WHERE merchant_id = ?",
                (merchant_id,),
            ).fetchone()
            next_version = (int(existing["version"]) + 1) if existing else 1
            settings_payload = dict(p.get("settings") or p)
            settings_payload["updated_at"] = now.isoformat()
            conn.execute(
                """
                INSERT INTO merchant_settings (merchant_id, settings_json, version, updated_at)
                VALUES (?, ?, ?, ?)
                ON CONFLICT(merchant_id) DO UPDATE SET
                    settings_json = excluded.settings_json,
                    version = excluded.version,
                    updated_at = excluded.updated_at
                """,
                (merchant_id, json.dumps(settings_payload), next_version, now.isoformat()),
            )
            return self._record_ack(conn, merchant_id, op, "accepted", now, server_version=next_version)

        raise ValueError(f"Unsupported operation_type: {op.operation_type}")

    def get_changes(
        self, merchant_id: str, cursor: datetime | None = None, limit: int = 100
    ) -> RemoteChangesResponse:
        now = datetime.now(timezone.utc)
        cursor_iso = cursor.isoformat() if cursor else ""
        with self._connect() as conn:
            if cursor_iso:
                customers = [
                    dict(r)
                    for r in conn.execute(
                        "SELECT * FROM customers WHERE merchant_id = ? AND updated_at > ? ORDER BY updated_at ASC LIMIT ?",
                        (merchant_id, cursor_iso, limit),
                    ).fetchall()
                ]
                products = [
                    dict(r)
                    for r in conn.execute(
                        "SELECT * FROM products WHERE merchant_id = ? AND updated_at > ? ORDER BY updated_at ASC LIMIT ?",
                        (merchant_id, cursor_iso, limit),
                    ).fetchall()
                ]
                sales = [
                    dict(r)
                    for r in conn.execute(
                        "SELECT * FROM sales WHERE merchant_id = ? AND created_at > ? ORDER BY created_at ASC LIMIT ?",
                        (merchant_id, cursor_iso, limit),
                    ).fetchall()
                ]
                payments = [
                    dict(r)
                    for r in conn.execute(
                        "SELECT * FROM payments WHERE merchant_id = ? AND created_at > ? ORDER BY created_at ASC LIMIT ?",
                        (merchant_id, cursor_iso, limit),
                    ).fetchall()
                ]
                stock_movements = [
                    dict(r)
                    for r in conn.execute(
                        "SELECT * FROM stock_movements WHERE merchant_id = ? AND created_at > ? ORDER BY created_at ASC LIMIT ?",
                        (merchant_id, cursor_iso, limit),
                    ).fetchall()
                ]
                suppliers = [
                    dict(r)
                    for r in conn.execute(
                        "SELECT * FROM suppliers WHERE merchant_id = ? AND updated_at > ? ORDER BY updated_at ASC LIMIT ?",
                        (merchant_id, cursor_iso, limit),
                    ).fetchall()
                ]
                supplier_transactions = [
                    dict(r)
                    for r in conn.execute(
                        "SELECT * FROM supplier_transactions WHERE merchant_id = ? AND created_at > ? ORDER BY created_at ASC LIMIT ?",
                        (merchant_id, cursor_iso, limit),
                    ).fetchall()
                ]
                team_members = [
                    dict(r)
                    for r in conn.execute(
                        "SELECT * FROM team_members WHERE merchant_id = ? AND updated_at > ? ORDER BY updated_at ASC LIMIT ?",
                        (merchant_id, cursor_iso, limit),
                    ).fetchall()
                ]
                s_row = conn.execute(
                    "SELECT * FROM merchant_settings WHERE merchant_id = ? AND updated_at > ?",
                    (merchant_id, cursor_iso),
                ).fetchone()
            else:
                customers = [
                    dict(r)
                    for r in conn.execute(
                        "SELECT * FROM customers WHERE merchant_id = ? ORDER BY updated_at ASC LIMIT ?",
                        (merchant_id, limit),
                    ).fetchall()
                ]
                products = [
                    dict(r)
                    for r in conn.execute(
                        "SELECT * FROM products WHERE merchant_id = ? ORDER BY updated_at ASC LIMIT ?",
                        (merchant_id, limit),
                    ).fetchall()
                ]
                sales = [
                    dict(r)
                    for r in conn.execute(
                        "SELECT * FROM sales WHERE merchant_id = ? ORDER BY created_at ASC LIMIT ?",
                        (merchant_id, limit),
                    ).fetchall()
                ]
                payments = [
                    dict(r)
                    for r in conn.execute(
                        "SELECT * FROM payments WHERE merchant_id = ? ORDER BY created_at ASC LIMIT ?",
                        (merchant_id, limit),
                    ).fetchall()
                ]
                stock_movements = [
                    dict(r)
                    for r in conn.execute(
                        "SELECT * FROM stock_movements WHERE merchant_id = ? ORDER BY created_at ASC LIMIT ?",
                        (merchant_id, limit),
                    ).fetchall()
                ]
                suppliers = [
                    dict(r)
                    for r in conn.execute(
                        "SELECT * FROM suppliers WHERE merchant_id = ? ORDER BY updated_at ASC LIMIT ?",
                        (merchant_id, limit),
                    ).fetchall()
                ]
                supplier_transactions = [
                    dict(r)
                    for r in conn.execute(
                        "SELECT * FROM supplier_transactions WHERE merchant_id = ? ORDER BY created_at ASC LIMIT ?",
                        (merchant_id, limit),
                    ).fetchall()
                ]
                team_members = [
                    dict(r)
                    for r in conn.execute(
                        "SELECT * FROM team_members WHERE merchant_id = ? ORDER BY updated_at ASC LIMIT ?",
                        (merchant_id, limit),
                    ).fetchall()
                ]
                s_row = conn.execute(
                    "SELECT * FROM merchant_settings WHERE merchant_id = ?",
                    (merchant_id,),
                ).fetchone()

            merchant_settings = None
            if s_row is not None:
                merchant_settings = json.loads(s_row["settings_json"])
                merchant_settings["version"] = s_row["version"]
                merchant_settings["updated_at"] = s_row["updated_at"]

        return RemoteChangesResponse(
            customers=customers,
            products=products,
            sales=sales,
            payments=payments,
            stock_movements=stock_movements,
            suppliers=suppliers,
            supplier_transactions=supplier_transactions,
            team_members=team_members,
            merchant_settings=merchant_settings,
            server_time=now,
            next_cursor=now.isoformat(),
        )

    def get_status(self, merchant_id: str) -> SyncStatusResponse:
        with self._connect() as conn:
            ops_count = conn.execute(
                "SELECT COUNT(*) FROM sync_operations WHERE merchant_id = ?",
                (merchant_id,),
            ).fetchone()[0]
            conflicts_count = conn.execute(
                "SELECT COUNT(*) FROM conflict_records WHERE merchant_id = ? AND resolution_status = 'unresolved'",
                (merchant_id,),
            ).fetchone()[0]
            last_ack = conn.execute(
                "SELECT MAX(server_ack_at) FROM sync_acknowledgements WHERE merchant_id = ?",
                (merchant_id,),
            ).fetchone()[0]
        return SyncStatusResponse(
            merchant_id=merchant_id,
            processed_operations=int(ops_count),
            unresolved_conflicts=int(conflicts_count),
            last_server_ack_at=datetime.fromisoformat(last_ack) if last_ack else None,
        )

    def get_conflicts(self, merchant_id: str) -> list[EntityConflictRecordSchema]:
        with self._connect() as conn:
            rows = conn.execute(
                "SELECT * FROM conflict_records WHERE merchant_id = ? AND resolution_status = 'unresolved' ORDER BY created_at DESC",
                (merchant_id,),
            ).fetchall()
        return [self._row_to_conflict(r) for r in rows]

    def resolve_conflict(
        self, request: ResolveEntityConflictRequest
    ) -> EntityConflictRecordSchema | None:
        now = datetime.now(timezone.utc)
        with self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM conflict_records WHERE id = ? AND merchant_id = ?",
                (request.conflict_id, request.merchant_id),
            ).fetchone()
            if row is None:
                return None

            local_payload = json.loads(row["local_payload_json"])
            entity_id = row["entity_id"]
            entity_type = row["entity_type"]
            details = f"Resolved via {request.strategy} by {request.resolved_by}"

            if request.strategy == "keep_client":
                if entity_type == "customer":
                    conn.execute(
                        """
                        UPDATE customers
                        SET name = ?, phone = ?, address = ?, notes = ?, version = version + 1, updated_at = ?
                        WHERE id = ? AND merchant_id = ?
                        """,
                        (
                            local_payload.get("name", ""),
                            local_payload.get("phone", ""),
                            local_payload.get("address", ""),
                            local_payload.get("notes", ""),
                            now.isoformat(),
                            entity_id,
                            request.merchant_id,
                        ),
                    )
                elif entity_type == "supplier":
                    conn.execute(
                        """
                        UPDATE suppliers
                        SET name = ?, phone = ?, address = ?, notes = ?, version = version + 1, updated_at = ?
                        WHERE id = ? AND merchant_id = ?
                        """,
                        (
                            local_payload.get("name", ""),
                            local_payload.get("phone", ""),
                            local_payload.get("address", ""),
                            local_payload.get("notes", ""),
                            now.isoformat(),
                            entity_id,
                            request.merchant_id,
                        ),
                    )
                elif entity_type == "product":
                    conn.execute(
                        """
                        UPDATE products
                        SET name = ?, sku = ?, category = ?, selling_price = ?,
                            low_stock_threshold = ?, unit = ?, version = version + 1, updated_at = ?
                        WHERE id = ? AND merchant_id = ?
                        """,
                        (
                            local_payload.get("name", ""),
                            local_payload.get("sku", ""),
                            local_payload.get("category", "General"),
                            float(_money(local_payload.get("selling_price", 0))),
                            int(local_payload.get("low_stock_threshold", 5)),
                            local_payload.get("unit", "unit"),
                            now.isoformat(),
                            entity_id,
                            request.merchant_id,
                        ),
                    )

            conn.execute(
                """
                UPDATE conflict_records
                SET resolution_status = 'resolved', resolution_details = ?, resolved_at = ?
                WHERE id = ? AND merchant_id = ?
                """,
                (details, now.isoformat(), request.conflict_id, request.merchant_id),
            )
            conn.execute(
                """
                INSERT INTO transaction_history (
                    id, merchant_id, related_transaction_id, action_type,
                    previous_value, new_value, related_entity_id, description, created_at
                ) VALUES (?, ?, ?, 'conflict_resolved', ?, ?, ?, ?, ?)
                """,
                (
                    str(uuid.uuid4()),
                    request.merchant_id,
                    request.conflict_id,
                    f"v{row['server_version']}",
                    request.strategy,
                    entity_id,
                    details,
                    now.isoformat(),
                ),
            )
            updated = conn.execute(
                "SELECT * FROM conflict_records WHERE id = ? AND merchant_id = ?",
                (request.conflict_id, request.merchant_id),
            ).fetchone()
            return self._row_to_conflict(updated)

    def get_history(self, merchant_id: str, limit: int = 50) -> list[SyncHistoryEntrySchema]:
        with self._connect() as conn:
            rows = conn.execute(
                """
                SELECT a.operation_id, a.entity_id, o.entity_type, o.operation_type,
                       o.device_id, a.status, a.detail, a.server_ack_at
                FROM sync_acknowledgements a
                JOIN sync_operations o
                  ON a.merchant_id = o.merchant_id AND a.operation_id = o.operation_id
                WHERE a.merchant_id = ?
                ORDER BY a.server_ack_at DESC
                LIMIT ?
                """,
                (merchant_id, limit),
            ).fetchall()
        return [
            SyncHistoryEntrySchema(
                operation_id=r["operation_id"],
                entity_id=r["entity_id"],
                entity_type=r["entity_type"],
                operation_type=r["operation_type"],
                device_id=r["device_id"],
                status=r["status"],
                detail=r["detail"],
                server_ack_at=datetime.fromisoformat(r["server_ack_at"]),
            )
            for r in rows
        ]

    @staticmethod
    def _row_to_conflict(row: sqlite3.Row) -> EntityConflictRecordSchema:
        return EntityConflictRecordSchema(
            id=row["id"],
            merchant_id=row["merchant_id"],
            entity_id=row["entity_id"],
            entity_type=row["entity_type"],
            conflicting_field=row["conflicting_field"],
            local_version=int(row["local_version"]),
            server_version=int(row["server_version"]),
            device_id=row["device_id"],
            local_payload=json.loads(row["local_payload_json"]),
            server_payload=json.loads(row["server_payload_json"]),
            resolution_status=row["resolution_status"],
            resolution_details=row["resolution_details"],
            created_at=datetime.fromisoformat(row["created_at"]),
            resolved_at=datetime.fromisoformat(row["resolved_at"])
            if row["resolved_at"]
            else None,
        )
