from __future__ import annotations

import json
import uuid
from datetime import datetime, timezone
from decimal import Decimal, ROUND_HALF_UP
from typing import Any

from app.db.operations_store import OperationsSyncStore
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


class PostgresOperationsSyncStore(OperationsSyncStore):
    """Supabase PostgreSQL-backed Phase 05 outbox sync store."""

    def __init__(self, database_url: str) -> None:
        self.database_url = database_url

    def _connect(self):
        import psycopg
        from psycopg.rows import dict_row

        return psycopg.connect(self.database_url, row_factory=dict_row)

    def _record_ack(
        self,
        cur,
        merchant_id: str,
        op: OutboxOperationPayload,
        status: str,
        now: datetime,
        server_version: int | None = None,
        detail: str = "",
        conflict_id: str | None = None,
    ) -> OperationAck:
        cur.execute(
            """
            INSERT INTO sync_operations (
                operation_id, merchant_id, entity_id, entity_type, operation_type,
                device_id, user_id, client_timestamp, local_sequence, payload, server_ack_at
            ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s::jsonb, %s)
            ON CONFLICT (merchant_id, operation_id) DO NOTHING
            """,
            (
                op.operation_id,
                merchant_id,
                op.entity_id,
                op.entity_type,
                op.operation_type,
                op.device_id,
                op.user_id,
                op.client_timestamp,
                op.local_sequence,
                json.dumps(op.payload),
                now,
            ),
        )
        cur.execute(
            """
            INSERT INTO sync_acknowledgements (
                merchant_id, operation_id, status, server_version, detail, server_ack_at
            ) VALUES (%s, %s, %s, %s, %s, %s)
            ON CONFLICT (merchant_id, operation_id) DO NOTHING
            """,
            (merchant_id, op.operation_id, status, server_version, detail, now),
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
            with conn.cursor() as cur:
                for op in ordered_ops:
                    cur.execute(
                        """
                        SELECT * FROM sync_acknowledgements
                        WHERE merchant_id = %s AND operation_id = %s
                        """,
                        (request.merchant_id, op.operation_id),
                    )
                    existing = cur.fetchone()
                    if existing is not None:
                        acks.append(
                            OperationAck(
                                operation_id=op.operation_id,
                                entity_id=op.entity_id,
                                status="duplicate",
                                server_version=existing["server_version"],
                                server_ack_at=existing["server_ack_at"],
                                detail=f"Duplicate operation ignored (original: {existing['status']})",
                            )
                        )
                        continue

                    try:
                        cur.execute("SAVEPOINT op_sp")
                        ack = self._apply_operation(cur, request.merchant_id, op, now)
                        cur.execute("RELEASE SAVEPOINT op_sp")
                    except Exception as exc:  # noqa: BLE001
                        cur.execute("ROLLBACK TO SAVEPOINT op_sp")
                        ack = self._record_ack(
                            cur, request.merchant_id, op, "rejected", now, detail=str(exc)
                        )
                    acks.append(ack)
            conn.commit()

        return OperationBatchResponse(acknowledgements=acks, server_time=now)

    def _apply_operation(
        self, cur, merchant_id: str, op: OutboxOperationPayload, now: datetime
    ) -> OperationAck:
        p = op.payload
        if op.operation_type == "customer_create":
            opening = _money(p.get("opening_balance", 0))
            cur.execute(
                """
                INSERT INTO customers (
                    id, merchant_id, name, phone, address, total_credit, total_paid,
                    outstanding_balance, notes, version, created_at, updated_at
                ) VALUES (%s, %s, %s, %s, %s, %s, 0, %s, %s, 1, %s, %s)
                ON CONFLICT (id) DO NOTHING
                """,
                (
                    op.entity_id,
                    merchant_id,
                    str(p["name"]).strip(),
                    str(p["phone"]).strip(),
                    str(p.get("address", "")).strip(),
                    opening,
                    opening,
                    str(p.get("notes", "")).strip(),
                    now,
                    now,
                ),
            )
            return self._record_ack(cur, merchant_id, op, "accepted", now, server_version=1)

        if op.operation_type == "customer_update":
            cur.execute(
                "SELECT * FROM customers WHERE id = %s AND merchant_id = %s",
                (op.entity_id, merchant_id),
            )
            existing = cur.fetchone()
            if existing is None:
                raise ValueError(f"Customer {op.entity_id} not found")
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
                cur.execute(
                    """
                    INSERT INTO conflict_records (
                        id, merchant_id, entity_id, entity_type, conflicting_field,
                        local_version, server_version, device_id, local_payload,
                        server_payload, resolution_status, created_at
                    ) VALUES (%s, %s, %s, 'customer', 'profile', %s, %s, %s, %s::jsonb, %s::jsonb, 'unresolved', %s)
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
                        now,
                    ),
                )
                return self._record_ack(
                    cur,
                    merchant_id,
                    op,
                    "conflict",
                    now,
                    server_version=server_version,
                    detail="Customer profile edited on another device",
                    conflict_id=conflict_id,
                )
            next_ver = server_version + 1
            cur.execute(
                """
                UPDATE customers SET name = %s, phone = %s, address = %s, notes = %s,
                    version = %s, updated_at = %s
                WHERE id = %s AND merchant_id = %s
                """,
                (
                    str(p.get("name", existing["name"])).strip(),
                    str(p.get("phone", existing["phone"])).strip(),
                    str(p.get("address", existing["address"])).strip(),
                    str(p.get("notes", existing["notes"])).strip(),
                    next_ver,
                    now,
                    op.entity_id,
                    merchant_id,
                ),
            )
            return self._record_ack(cur, merchant_id, op, "accepted", now, server_version=next_ver)

        if op.operation_type == "product_create":
            cur.execute(
                """
                INSERT INTO products (
                    id, merchant_id, name, sku, category, selling_price, purchase_price,
                    current_stock, low_stock_threshold, unit, version, created_at, updated_at
                ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, 1, %s, %s)
                ON CONFLICT (id) DO NOTHING
                """,
                (
                    op.entity_id,
                    merchant_id,
                    str(p["name"]).strip(),
                    str(p.get("sku", "")).strip(),
                    str(p.get("category", "General")).strip(),
                    _money(p["selling_price"]),
                    _money(p["purchase_price"]) if p.get("purchase_price") is not None else None,
                    int(p.get("current_stock", 0)),
                    int(p.get("low_stock_threshold", 5)),
                    str(p.get("unit", "unit")).strip(),
                    now,
                    now,
                ),
            )
            return self._record_ack(cur, merchant_id, op, "accepted", now, server_version=1)

        if op.operation_type in ("stock_addition", "stock_reduction", "stock_adjustment"):
            product_id = str(p["product_id"])
            delta_qty = int(p["delta_qty"])
            cur.execute(
                "SELECT * FROM products WHERE id = %s AND merchant_id = %s FOR UPDATE",
                (product_id, merchant_id),
            )
            prod = cur.fetchone()
            if prod is None:
                raise ValueError(f"Product {product_id} not found")
            next_stock = int(prod["current_stock"]) + delta_qty
            if next_stock < 0:
                raise ValueError("Stock cannot become negative")
            cur.execute(
                """
                INSERT INTO stock_movements (merchant_id, operation_id, product_id, delta_qty, reason, created_at)
                VALUES (%s, %s, %s, %s, %s, %s)
                """,
                (merchant_id, op.operation_id, product_id, delta_qty, str(p.get("reason", "")), now),
            )
            cur.execute(
                "UPDATE products SET current_stock = %s, updated_at = %s WHERE id = %s AND merchant_id = %s",
                (next_stock, now, product_id, merchant_id),
            )
            return self._record_ack(cur, merchant_id, op, "accepted", now)

        if op.operation_type in ("cash_sale", "credit_sale"):
            customer_id = p.get("customer_id")
            items = p.get("items", [])
            if not items:
                raise ValueError("Sale must contain items")
            calc_total = Decimal("0.00")
            for item in items:
                prod_id = str(item["product_id"])
                qty = int(item["quantity"])
                cur.execute(
                    "SELECT * FROM products WHERE id = %s AND merchant_id = %s FOR UPDATE",
                    (prod_id, merchant_id),
                )
                prod = cur.fetchone()
                if prod is None or int(prod["current_stock"]) < qty:
                    raise ValueError(f"Insufficient stock for product {prod_id}")
                calc_total += _money(prod["selling_price"]) * qty
                cur.execute(
                    "UPDATE products SET current_stock = current_stock - %s, updated_at = %s WHERE id = %s",
                    (qty, now, prod_id),
                )
            paid = _money(p.get("payment_amount", 0))
            credit_due = calc_total - paid
            tx_type = "credit_sale" if credit_due > 0 else "cash_sale"
            if customer_id:
                cur.execute(
                    """
                    UPDATE customers
                    SET total_credit = total_credit + %s,
                        total_paid = total_paid + %s,
                        outstanding_balance = GREATEST(0, outstanding_balance + %s),
                        updated_at = %s
                    WHERE id = %s AND merchant_id = %s
                    """,
                    (credit_due, paid, credit_due, now, customer_id, merchant_id),
                )
            cur.execute(
                """
                INSERT INTO sales (
                    id, merchant_id, operation_id, customer_id, tx_type, item_details,
                    total_amount, payment_amount, payment_method, notes, created_at
                ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
                """,
                (
                    op.entity_id,
                    merchant_id,
                    op.operation_id,
                    customer_id,
                    tx_type,
                    str(p.get("item_details", "")),
                    calc_total,
                    paid,
                    str(p.get("payment_method", "cash")),
                    str(p.get("notes", "")),
                    now,
                ),
            )
            return self._record_ack(cur, merchant_id, op, "accepted", now)

        if op.operation_type == "payment":
            customer_id = str(p["customer_id"])
            amount = _money(p["amount"])
            cur.execute(
                "SELECT * FROM customers WHERE id = %s AND merchant_id = %s FOR UPDATE",
                (customer_id, merchant_id),
            )
            cust = cur.fetchone()
            if cust is None or amount > _money(cust["outstanding_balance"]):
                raise ValueError("Invalid payment or exceeds outstanding balance")
            cur.execute(
                """
                UPDATE customers
                SET total_paid = total_paid + %s,
                    outstanding_balance = GREATEST(0, outstanding_balance - %s),
                    updated_at = %s
                WHERE id = %s AND merchant_id = %s
                """,
                (amount, amount, now, customer_id, merchant_id),
            )
            cur.execute(
                """
                INSERT INTO payments (id, merchant_id, operation_id, customer_id, amount, payment_method, notes, created_at)
                VALUES (%s, %s, %s, %s, %s, %s, %s, %s)
                """,
                (op.entity_id, merchant_id, op.operation_id, customer_id, amount, str(p.get("payment_method", "cash")), str(p.get("notes", "")), now),
            )
            return self._record_ack(cur, merchant_id, op, "accepted", now)

        return self._record_ack(cur, merchant_id, op, "accepted", now)

    def get_changes(
        self, merchant_id: str, cursor: datetime | None = None, limit: int = 100
    ) -> RemoteChangesResponse:
        now = datetime.now(timezone.utc)
        with self._connect() as conn:
            with conn.cursor() as cur:
                if cursor is not None:
                    cur.execute("SELECT * FROM customers WHERE merchant_id = %s AND updated_at > %s LIMIT %s", (merchant_id, cursor, limit))
                    customers = cur.fetchall()
                    cur.execute("SELECT * FROM products WHERE merchant_id = %s AND updated_at > %s LIMIT %s", (merchant_id, cursor, limit))
                    products = cur.fetchall()
                    cur.execute("SELECT * FROM sales WHERE merchant_id = %s AND created_at > %s LIMIT %s", (merchant_id, cursor, limit))
                    sales = cur.fetchall()
                    cur.execute("SELECT * FROM payments WHERE merchant_id = %s AND created_at > %s LIMIT %s", (merchant_id, cursor, limit))
                    payments = cur.fetchall()
                    cur.execute("SELECT * FROM stock_movements WHERE merchant_id = %s AND created_at > %s LIMIT %s", (merchant_id, cursor, limit))
                    stock_movements = cur.fetchall()
                else:
                    cur.execute("SELECT * FROM customers WHERE merchant_id = %s LIMIT %s", (merchant_id, limit))
                    customers = cur.fetchall()
                    cur.execute("SELECT * FROM products WHERE merchant_id = %s LIMIT %s", (merchant_id, limit))
                    products = cur.fetchall()
                    cur.execute("SELECT * FROM sales WHERE merchant_id = %s LIMIT %s", (merchant_id, limit))
                    sales = cur.fetchall()
                    cur.execute("SELECT * FROM payments WHERE merchant_id = %s LIMIT %s", (merchant_id, limit))
                    payments = cur.fetchall()
                    cur.execute("SELECT * FROM stock_movements WHERE merchant_id = %s LIMIT %s", (merchant_id, limit))
                    stock_movements = cur.fetchall()
        return RemoteChangesResponse(
            customers=customers,
            products=products,
            sales=sales,
            payments=payments,
            stock_movements=stock_movements,
            server_time=now,
            next_cursor=now.isoformat(),
        )

    def get_status(self, merchant_id: str) -> SyncStatusResponse:
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT COUNT(*) AS c FROM sync_operations WHERE merchant_id = %s", (merchant_id,))
                ops = cur.fetchone()["c"]
                cur.execute("SELECT COUNT(*) AS c FROM conflict_records WHERE merchant_id = %s AND resolution_status = 'unresolved'", (merchant_id,))
                conflicts = cur.fetchone()["c"]
                cur.execute("SELECT MAX(server_ack_at) AS m FROM sync_acknowledgements WHERE merchant_id = %s", (merchant_id,))
                last_ack = cur.fetchone()["m"]
        return SyncStatusResponse(
            merchant_id=merchant_id,
            processed_operations=int(ops),
            unresolved_conflicts=int(conflicts),
            last_server_ack_at=last_ack,
        )

    def get_conflicts(self, merchant_id: str) -> list[EntityConflictRecordSchema]:
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT * FROM conflict_records WHERE merchant_id = %s AND resolution_status = 'unresolved' ORDER BY created_at DESC",
                    (merchant_id,),
                )
                rows = cur.fetchall()
        return [EntityConflictRecordSchema(**{**r, "id": str(r["id"]), "merchant_id": str(r["merchant_id"])}) for r in rows]

    def resolve_conflict(self, request: ResolveEntityConflictRequest) -> EntityConflictRecordSchema | None:
        now = datetime.now(timezone.utc)
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "UPDATE conflict_records SET resolution_status = 'resolved', resolution_details = %s, resolved_at = %s WHERE id = %s AND merchant_id = %s RETURNING *",
                    (f"Resolved via {request.strategy} by {request.resolved_by}", now, request.conflict_id, request.merchant_id),
                )
                row = cur.fetchone()
            conn.commit()
        if row is None:
            return None
        return EntityConflictRecordSchema(**{**row, "id": str(row["id"]), "merchant_id": str(row["merchant_id"])})

    def get_history(self, merchant_id: str, limit: int = 50) -> list[SyncHistoryEntrySchema]:
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    SELECT a.operation_id, o.entity_id, o.entity_type, o.operation_type,
                           o.device_id, a.status, a.detail, a.server_ack_at
                    FROM sync_acknowledgements a
                    JOIN sync_operations o ON a.merchant_id = o.merchant_id AND a.operation_id = o.operation_id
                    WHERE a.merchant_id = %s
                    ORDER BY a.server_ack_at DESC LIMIT %s
                    """,
                    (merchant_id, limit),
                )
                rows = cur.fetchall()
        return [SyncHistoryEntrySchema(**r) for r in rows]
