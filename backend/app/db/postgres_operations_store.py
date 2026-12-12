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
                        SELECT a.*, o.entity_id AS op_entity_id
                        FROM sync_acknowledgements a
                        LEFT JOIN sync_operations o
                          ON a.merchant_id = o.merchant_id AND a.operation_id = o.operation_id
                        WHERE a.merchant_id = %s AND a.operation_id = %s
                        """,
                        (request.merchant_id, op.operation_id),
                    )
                    existing = cur.fetchone()
                    if existing is not None:
                        entity_id = str(existing.get("op_entity_id") or op.entity_id)
                        conflict_id = None
                        if existing["status"] == "conflict":
                            cur.execute(
                                """
                                SELECT id FROM conflict_records
                                WHERE merchant_id = %s AND entity_id = %s
                                ORDER BY created_at DESC
                                LIMIT 1
                                """,
                                (request.merchant_id, entity_id),
                            )
                            c_row = cur.fetchone()
                            if c_row is not None:
                                conflict_id = str(c_row["id"])
                        acks.append(
                            OperationAck(
                                operation_id=op.operation_id,
                                entity_id=entity_id,
                                status="duplicate",
                                server_version=existing["server_version"],
                                server_ack_at=existing["server_ack_at"],
                                detail=f"Duplicate operation ignored (original: {existing['status']})",
                                conflict_id=conflict_id,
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
            stock = int(p.get("current_stock", 0))
            if stock < 0:
                raise ValueError("Initial stock cannot be negative")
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
                    stock,
                    int(p.get("low_stock_threshold", 5)),
                    str(p.get("unit", "unit")).strip(),
                    now,
                    now,
                ),
            )
            return self._record_ack(cur, merchant_id, op, "accepted", now, server_version=1)

        if op.operation_type == "product_update":
            cur.execute(
                "SELECT * FROM products WHERE id = %s AND merchant_id = %s FOR UPDATE",
                (op.entity_id, merchant_id),
            )
            existing = cur.fetchone()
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
                    "selling_price": float(existing["selling_price"]),
                    "low_stock_threshold": existing["low_stock_threshold"],
                    "unit": existing["unit"],
                    "version": server_version,
                }
                cur.execute(
                    """
                    INSERT INTO conflict_records (
                        id, merchant_id, entity_id, entity_type, conflicting_field,
                        local_version, server_version, device_id, local_payload,
                        server_payload, resolution_status, created_at
                    ) VALUES (%s, %s, %s, 'product', 'details', %s, %s, %s, %s::jsonb, %s::jsonb, 'unresolved', %s)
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
                    detail="Product details edited on another device",
                    conflict_id=conflict_id,
                )

            next_ver = server_version + 1
            cur.execute(
                """
                UPDATE products
                SET name = %s, sku = %s, category = %s, selling_price = %s,
                    low_stock_threshold = %s, unit = %s, version = %s, updated_at = %s
                WHERE id = %s AND merchant_id = %s
                """,
                (
                    str(p.get("name", existing["name"])).strip(),
                    str(p.get("sku", existing["sku"])).strip(),
                    str(p.get("category", existing["category"])).strip(),
                    _money(p.get("selling_price", existing["selling_price"])),
                    int(p.get("low_stock_threshold", existing["low_stock_threshold"])),
                    str(p.get("unit", existing["unit"])).strip(),
                    next_ver,
                    now,
                    op.entity_id,
                    merchant_id,
                ),
            )
            return self._record_ack(cur, merchant_id, op, "accepted", now, server_version=next_ver)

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
            stock_updates: list[tuple[str, int, int]] = []
            for item in items:
                prod_id = str(item["product_id"])
                qty = int(item["quantity"])
                if qty <= 0:
                    raise ValueError("Sale item quantity must be positive")
                cur.execute(
                    "SELECT * FROM products WHERE id = %s AND merchant_id = %s FOR UPDATE",
                    (prod_id, merchant_id),
                )
                prod = cur.fetchone()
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
                cur.execute(
                    "SELECT * FROM customers WHERE id = %s AND merchant_id = %s FOR UPDATE",
                    (customer_id, merchant_id),
                )
                cust = cur.fetchone()
                if cust is None:
                    raise ValueError(f"Customer {customer_id} not found on server")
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

            for prod_id, delta_qty, next_stock in stock_updates:
                cur.execute(
                    """
                    INSERT INTO stock_movements (merchant_id, operation_id, product_id, delta_qty, reason, created_at)
                    VALUES (%s, %s, %s, %s, %s, %s)
                    """,
                    (
                        merchant_id,
                        f"{op.operation_id}:{prod_id}",
                        prod_id,
                        delta_qty,
                        f"Sale {op.entity_id}",
                        now,
                    ),
                )
                cur.execute(
                    "UPDATE products SET current_stock = %s, updated_at = %s WHERE id = %s AND merchant_id = %s",
                    (next_stock, now, prod_id, merchant_id),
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
            if amount <= 0:
                raise ValueError("Payment amount must be positive")
            cur.execute(
                "SELECT * FROM customers WHERE id = %s AND merchant_id = %s FOR UPDATE",
                (customer_id, merchant_id),
            )
            cust = cur.fetchone()
            if cust is None:
                raise ValueError(f"Customer {customer_id} not found on server")
            if amount > _money(cust["outstanding_balance"]):
                raise ValueError(
                    f"Payment {amount} exceeds server outstanding balance {cust['outstanding_balance']}"
                )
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

        if op.operation_type == "reversal":
            target_id = str(p["target_transaction_id"])
            reason = str(p.get("reason", "Reversal"))
            cur.execute(
                """
                SELECT 1 FROM transaction_history
                WHERE merchant_id = %s AND related_transaction_id = %s AND action_type = 'transaction_reversed'
                LIMIT 1
                """,
                (merchant_id, target_id),
            )
            if cur.fetchone() is not None:
                raise ValueError(f"Transaction {target_id} has already been reversed")

            cur.execute(
                "SELECT * FROM sales WHERE id = %s AND merchant_id = %s FOR UPDATE",
                (target_id, merchant_id),
            )
            sale = cur.fetchone()
            prev_value = ""
            related_entity = op.entity_id
            if sale is not None:
                prev_value = str(sale["total_amount"])
                related_entity = str(sale["customer_id"] or op.entity_id)
                if sale["tx_type"] == "reversal":
                    raise ValueError("Cannot reverse a reversal transaction")

                cur.execute(
                    """
                    SELECT * FROM stock_movements
                    WHERE merchant_id = %s AND operation_id LIKE %s
                    """,
                    (merchant_id, f"{sale['operation_id']}:%"),
                )
                movements = cur.fetchall()
                for mv in movements:
                    restore_qty = -int(mv["delta_qty"])
                    if restore_qty > 0:
                        prod_id = str(mv["product_id"])
                        cur.execute(
                            "UPDATE products SET current_stock = current_stock + %s, updated_at = %s WHERE id = %s AND merchant_id = %s",
                            (restore_qty, now, prod_id, merchant_id),
                        )
                        cur.execute(
                            """
                            INSERT INTO stock_movements (merchant_id, operation_id, product_id, delta_qty, reason, created_at)
                            VALUES (%s, %s, %s, %s, %s, %s)
                            """,
                            (
                                merchant_id,
                                f"{op.operation_id}:{prod_id}",
                                prod_id,
                                restore_qty,
                                f"Reversal {op.entity_id}",
                                now,
                            ),
                        )

                if sale["customer_id"] is not None:
                    cur.execute(
                        "SELECT * FROM customers WHERE id = %s AND merchant_id = %s FOR UPDATE",
                        (sale["customer_id"], merchant_id),
                    )
                    cust = cur.fetchone()
                    if cust is not None:
                        sale_total = _money(sale["total_amount"])
                        sale_paid = _money(sale["payment_amount"])
                        credit_due = max(Decimal("0.00"), sale_total - sale_paid)
                        next_credit = max(Decimal("0.00"), _money(cust["total_credit"]) - credit_due)
                        next_paid = max(Decimal("0.00"), _money(cust["total_paid"]) - sale_paid)
                        next_bal = max(Decimal("0.00"), next_credit - next_paid)
                        cur.execute(
                            """
                            UPDATE customers
                            SET total_credit = %s, total_paid = %s, outstanding_balance = %s, updated_at = %s
                            WHERE id = %s AND merchant_id = %s
                            """,
                            (next_credit, next_paid, next_bal, now, sale["customer_id"], merchant_id),
                        )

                cur.execute(
                    """
                    INSERT INTO sales (
                        id, merchant_id, operation_id, customer_id, tx_type, item_details,
                        total_amount, payment_amount, payment_method, notes, created_at
                    ) VALUES (%s, %s, %s, %s, 'reversal', %s, %s, %s, %s, %s, %s)
                    """,
                    (
                        op.entity_id,
                        merchant_id,
                        op.operation_id,
                        sale["customer_id"],
                        f"Reversal of {target_id}: {sale['item_details']}",
                        sale["total_amount"],
                        sale["payment_amount"],
                        sale["payment_method"],
                        reason,
                        now,
                    ),
                )
            else:
                cur.execute(
                    "SELECT * FROM payments WHERE id = %s AND merchant_id = %s FOR UPDATE",
                    (target_id, merchant_id),
                )
                pay = cur.fetchone()
                if pay is not None:
                    prev_value = str(pay["amount"])
                    related_entity = str(pay["customer_id"])
                    cur.execute(
                        "SELECT * FROM customers WHERE id = %s AND merchant_id = %s FOR UPDATE",
                        (pay["customer_id"], merchant_id),
                    )
                    cust = cur.fetchone()
                    if cust is not None:
                        pay_amt = _money(pay["amount"])
                        next_credit = _money(cust["total_credit"])
                        next_paid = max(Decimal("0.00"), _money(cust["total_paid"]) - pay_amt)
                        next_bal = max(Decimal("0.00"), next_credit - next_paid)
                        cur.execute(
                            """
                            UPDATE customers
                            SET total_paid = %s, outstanding_balance = %s, updated_at = %s
                            WHERE id = %s AND merchant_id = %s
                            """,
                            (next_paid, next_bal, now, pay["customer_id"], merchant_id),
                        )

            cur.execute(
                """
                INSERT INTO transaction_history (
                    merchant_id, related_transaction_id, action_type,
                    previous_value, new_value, related_entity_id, description, created_at
                ) VALUES (%s, %s, 'transaction_reversed', %s, '0.00', %s, %s, %s)
                """,
                (merchant_id, target_id, prev_value, related_entity, reason, now),
            )
            return self._record_ack(cur, merchant_id, op, "accepted", now)

        if op.operation_type == "customer_delete":
            cur.execute("SELECT * FROM customers WHERE id = %s AND merchant_id = %s", (op.entity_id, merchant_id))
            row = cur.fetchone()
            if row is not None and row.get("deleted_at") is None:
                base_version = int(p.get("base_version", row["version"]))
                server_version = int(row["version"])
                if base_version > 0 and base_version != server_version:
                    conflict_id = str(uuid.uuid4())
                    cur.execute(
                        """
                        INSERT INTO conflict_records (
                            id, merchant_id, entity_id, entity_type, conflicting_field,
                            local_version, server_version, device_id,
                            local_payload_json, server_payload_json,
                            resolution_status, created_at
                        ) VALUES (%s, %s, %s, 'customer', 'delete', %s, %s, %s, %s, %s, 'unresolved', %s)
                        """,
                        (conflict_id, merchant_id, op.entity_id, base_version, server_version, op.device_id, json.dumps(p), json.dumps(dict(row), default=str), now),
                    )
                    return self._record_ack(cur, merchant_id, op, "conflict", now, server_version=server_version, detail="Customer edited on another device before deletion", conflict_id=conflict_id)
                cur.execute("UPDATE customers SET deleted_at = %s, version = version + 1, updated_at = %s WHERE id = %s AND merchant_id = %s", (now, now, op.entity_id, merchant_id))
            return self._record_ack(cur, merchant_id, op, "accepted", now)

        if op.operation_type == "product_delete":
            cur.execute("SELECT * FROM products WHERE id = %s AND merchant_id = %s", (op.entity_id, merchant_id))
            row = cur.fetchone()
            if row is not None and row.get("deleted_at") is None:
                base_version = int(p.get("base_version", row["version"]))
                server_version = int(row["version"])
                if base_version > 0 and base_version != server_version:
                    conflict_id = str(uuid.uuid4())
                    cur.execute(
                        """
                        INSERT INTO conflict_records (
                            id, merchant_id, entity_id, entity_type, conflicting_field,
                            local_version, server_version, device_id,
                            local_payload_json, server_payload_json,
                            resolution_status, created_at
                        ) VALUES (%s, %s, %s, 'product', 'delete', %s, %s, %s, %s, %s, 'unresolved', %s)
                        """,
                        (conflict_id, merchant_id, op.entity_id, base_version, server_version, op.device_id, json.dumps(p), json.dumps(dict(row), default=str), now),
                    )
                    return self._record_ack(cur, merchant_id, op, "conflict", now, server_version=server_version, detail="Product edited on another device before deletion", conflict_id=conflict_id)
                cur.execute("UPDATE products SET deleted_at = %s, version = version + 1, updated_at = %s WHERE id = %s AND merchant_id = %s", (now, now, op.entity_id, merchant_id))
            return self._record_ack(cur, merchant_id, op, "accepted", now)

        if op.operation_type == "supplier_create":
            opening = _money(p.get("opening_payable", 0.0))
            cur.execute(
                """
                INSERT INTO suppliers (
                    id, merchant_id, name, phone, address,
                    total_purchases, total_paid, payable_balance, notes,
                    version, deleted_at, created_at, updated_at
                ) VALUES (%s, %s, %s, %s, %s, %s, 0, %s, %s, 1, NULL, %s, %s)
                ON CONFLICT (id) DO NOTHING
                """,
                (op.entity_id, merchant_id, str(p.get("name", "")).strip(), str(p.get("phone", "")).strip(), str(p.get("address", "")).strip(), opening, opening, str(p.get("notes", "")).strip(), op.client_timestamp, now),
            )
            return self._record_ack(cur, merchant_id, op, "accepted", now, server_version=1)

        if op.operation_type == "supplier_update":
            cur.execute("SELECT * FROM suppliers WHERE id = %s AND merchant_id = %s", (op.entity_id, merchant_id))
            row = cur.fetchone()
            if row is None:
                return self._record_ack(cur, merchant_id, op, "rejected", now, detail="Supplier not found")
            base_version = int(p.get("base_version", 1))
            server_version = int(row["version"])
            if base_version != server_version:
                conflict_id = str(uuid.uuid4())
                cur.execute(
                    """
                    INSERT INTO conflict_records (
                        id, merchant_id, entity_id, entity_type, conflicting_field,
                        local_version, server_version, device_id,
                        local_payload_json, server_payload_json,
                        resolution_status, created_at
                    ) VALUES (%s, %s, %s, 'supplier', 'profile', %s, %s, %s, %s, %s, 'unresolved', %s)
                    """,
                    (conflict_id, merchant_id, op.entity_id, base_version, server_version, op.device_id, json.dumps(p), json.dumps(dict(row), default=str), now),
                )
                return self._record_ack(cur, merchant_id, op, "conflict", now, server_version=server_version, detail="Supplier conflict detected", conflict_id=conflict_id)
            new_version = server_version + 1
            cur.execute(
                "UPDATE suppliers SET name = %s, phone = %s, address = %s, notes = %s, version = %s, updated_at = %s WHERE id = %s AND merchant_id = %s",
                (str(p.get("name", row["name"])).strip(), str(p.get("phone", row["phone"])).strip(), str(p.get("address", row["address"])).strip(), str(p.get("notes", row["notes"])).strip(), new_version, now, op.entity_id, merchant_id),
            )
            return self._record_ack(cur, merchant_id, op, "accepted", now, server_version=new_version)

        if op.operation_type == "supplier_delete":
            cur.execute("UPDATE suppliers SET deleted_at = %s, version = version + 1, updated_at = %s WHERE id = %s AND merchant_id = %s AND deleted_at IS NULL", (now, now, op.entity_id, merchant_id))
            return self._record_ack(cur, merchant_id, op, "accepted", now)

        if op.operation_type in ("supplier_purchase", "supplier_payment"):
            supplier_id = str(p.get("supplier_id", ""))
            cur.execute("SELECT * FROM suppliers WHERE id = %s AND merchant_id = %s", (supplier_id, merchant_id))
            sup = cur.fetchone()
            if sup is None:
                return self._record_ack(cur, merchant_id, op, "rejected", now, detail="Supplier not found")
            amount = _money(p.get("amount", 0))
            if amount <= 0:
                return self._record_ack(cur, merchant_id, op, "rejected", now, detail="Amount must be > 0")
            tx_type = "purchase" if op.operation_type == "supplier_purchase" else "payment"
            if tx_type == "payment" and amount > _money(sup["payable_balance"]) + Decimal("0.01"):
                return self._record_ack(cur, merchant_id, op, "rejected", now, detail="Payment exceeds supplier payable balance")
            cur.execute(
                """
                INSERT INTO supplier_transactions (
                    id, merchant_id, operation_id, supplier_id, supplier_name,
                    tx_type, amount, payment_method, notes, created_at
                ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
                """,
                (op.entity_id, merchant_id, op.operation_id, supplier_id, str(sup["name"]), tx_type, amount, str(p.get("payment_method", "cash")), str(p.get("notes", "")), now),
            )
            if tx_type == "purchase":
                new_purchases = _money(sup["total_purchases"]) + amount
                new_paid = _money(sup["total_paid"])
            else:
                new_purchases = _money(sup["total_purchases"])
                new_paid = _money(sup["total_paid"]) + amount
            new_payable = max(Decimal("0.00"), new_purchases - new_paid)
            cur.execute("UPDATE suppliers SET total_purchases = %s, total_paid = %s, payable_balance = %s, version = version + 1, updated_at = %s WHERE id = %s AND merchant_id = %s", (new_purchases, new_paid, new_payable, now, supplier_id, merchant_id))
            return self._record_ack(cur, merchant_id, op, "accepted", now)

        if op.operation_type == "team_create":
            cur.execute(
                """
                INSERT INTO team_members (
                    id, merchant_id, name, phone, role, relationship, status,
                    device_name, can_manage_finance, can_manage_settings,
                    last_sync_at, version, deleted_at, created_at, updated_at
                ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, 1, NULL, %s, %s)
                ON CONFLICT (id) DO NOTHING
                """,
                (op.entity_id, merchant_id, str(p.get("name", "")).strip(), str(p.get("phone", "")).strip(), str(p.get("role", "Staff")).strip(), str(p.get("relationship", "Staff")).strip(), str(p.get("status", "active")).strip(), str(p.get("device_name", "Authorized Device")).strip(), bool(p.get("can_manage_finance")), bool(p.get("can_manage_settings")), p.get("last_sync_at", op.client_timestamp), op.client_timestamp, now),
            )
            return self._record_ack(cur, merchant_id, op, "accepted", now, server_version=1)

        if op.operation_type == "team_update":
            cur.execute("SELECT * FROM team_members WHERE id = %s AND merchant_id = %s", (op.entity_id, merchant_id))
            row = cur.fetchone()
            if row is None:
                return self._record_ack(cur, merchant_id, op, "rejected", now, detail="Team member not found")
            new_version = int(row["version"]) + 1
            cur.execute(
                "UPDATE team_members SET role = %s, status = %s, can_manage_finance = %s, can_manage_settings = %s, version = %s, updated_at = %s WHERE id = %s AND merchant_id = %s",
                (str(p.get("role", row["role"])), str(p.get("status", row["status"])), bool(p.get("can_manage_finance", row["can_manage_finance"])), bool(p.get("can_manage_settings", row["can_manage_settings"])), new_version, now, op.entity_id, merchant_id),
            )
            return self._record_ack(cur, merchant_id, op, "accepted", now, server_version=new_version)

        if op.operation_type == "team_delete":
            cur.execute("UPDATE team_members SET deleted_at = %s, status = 'deleted', version = version + 1, updated_at = %s WHERE id = %s AND merchant_id = %s AND deleted_at IS NULL", (now, now, op.entity_id, merchant_id))
            return self._record_ack(cur, merchant_id, op, "accepted", now)

        if op.operation_type == "settings_update":
            cur.execute("SELECT version FROM merchant_settings WHERE merchant_id = %s", (merchant_id,))
            existing = cur.fetchone()
            next_version = (int(existing["version"]) + 1) if existing else 1
            settings_payload = dict(p.get("settings") or p)
            settings_payload["updated_at"] = now.isoformat()
            cur.execute(
                """
                INSERT INTO merchant_settings (merchant_id, settings_json, version, updated_at)
                VALUES (%s, %s, %s, %s)
                ON CONFLICT (merchant_id) DO UPDATE SET
                    settings_json = EXCLUDED.settings_json,
                    version = EXCLUDED.version,
                    updated_at = EXCLUDED.updated_at
                """,
                (merchant_id, json.dumps(settings_payload), next_version, now),
            )
            return self._record_ack(cur, merchant_id, op, "accepted", now, server_version=next_version)

        raise ValueError(f"Unsupported operation_type: {op.operation_type}")

    def get_changes(
        self, merchant_id: str, cursor: datetime | None = None, limit: int = 100
    ) -> RemoteChangesResponse:
        now = datetime.now(timezone.utc)
        with self._connect() as conn:
            with conn.cursor() as cur:
                if cursor is not None:
                    cur.execute("SELECT * FROM customers WHERE merchant_id = %s AND updated_at > %s ORDER BY updated_at ASC LIMIT %s", (merchant_id, cursor, limit))
                    customers = cur.fetchall()
                    cur.execute("SELECT * FROM products WHERE merchant_id = %s AND updated_at > %s ORDER BY updated_at ASC LIMIT %s", (merchant_id, cursor, limit))
                    products = cur.fetchall()
                    cur.execute("SELECT * FROM sales WHERE merchant_id = %s AND created_at > %s ORDER BY created_at ASC LIMIT %s", (merchant_id, cursor, limit))
                    sales = cur.fetchall()
                    cur.execute("SELECT * FROM payments WHERE merchant_id = %s AND created_at > %s ORDER BY created_at ASC LIMIT %s", (merchant_id, cursor, limit))
                    payments = cur.fetchall()
                    cur.execute("SELECT * FROM stock_movements WHERE merchant_id = %s AND created_at > %s ORDER BY created_at ASC LIMIT %s", (merchant_id, cursor, limit))
                    stock_movements = cur.fetchall()
                    cur.execute("SELECT * FROM suppliers WHERE merchant_id = %s AND updated_at > %s ORDER BY updated_at ASC LIMIT %s", (merchant_id, cursor, limit))
                    suppliers = cur.fetchall()
                    cur.execute("SELECT * FROM supplier_transactions WHERE merchant_id = %s AND created_at > %s ORDER BY created_at ASC LIMIT %s", (merchant_id, cursor, limit))
                    supplier_transactions = cur.fetchall()
                    cur.execute("SELECT * FROM team_members WHERE merchant_id = %s AND updated_at > %s ORDER BY updated_at ASC LIMIT %s", (merchant_id, cursor, limit))
                    team_members = cur.fetchall()
                    cur.execute("SELECT * FROM merchant_settings WHERE merchant_id = %s AND updated_at > %s", (merchant_id, cursor))
                    s_row = cur.fetchone()
                else:
                    cur.execute("SELECT * FROM customers WHERE merchant_id = %s ORDER BY updated_at ASC LIMIT %s", (merchant_id, limit))
                    customers = cur.fetchall()
                    cur.execute("SELECT * FROM products WHERE merchant_id = %s ORDER BY updated_at ASC LIMIT %s", (merchant_id, limit))
                    products = cur.fetchall()
                    cur.execute("SELECT * FROM sales WHERE merchant_id = %s ORDER BY created_at ASC LIMIT %s", (merchant_id, limit))
                    sales = cur.fetchall()
                    cur.execute("SELECT * FROM payments WHERE merchant_id = %s ORDER BY created_at ASC LIMIT %s", (merchant_id, limit))
                    payments = cur.fetchall()
                    cur.execute("SELECT * FROM stock_movements WHERE merchant_id = %s ORDER BY created_at ASC LIMIT %s", (merchant_id, limit))
                    stock_movements = cur.fetchall()
                    cur.execute("SELECT * FROM suppliers WHERE merchant_id = %s ORDER BY updated_at ASC LIMIT %s", (merchant_id, limit))
                    suppliers = cur.fetchall()
                    cur.execute("SELECT * FROM supplier_transactions WHERE merchant_id = %s ORDER BY created_at ASC LIMIT %s", (merchant_id, limit))
                    supplier_transactions = cur.fetchall()
                    cur.execute("SELECT * FROM team_members WHERE merchant_id = %s ORDER BY updated_at ASC LIMIT %s", (merchant_id, limit))
                    team_members = cur.fetchall()
                    cur.execute("SELECT * FROM merchant_settings WHERE merchant_id = %s", (merchant_id,))
                    s_row = cur.fetchone()
        merchant_settings = None
        if s_row is not None:
            raw_s = s_row["settings_json"]
            merchant_settings = dict(raw_s) if isinstance(raw_s, dict) else json.loads(raw_s)
            merchant_settings["version"] = s_row["version"]
            merchant_settings["updated_at"] = s_row["updated_at"].isoformat() if hasattr(s_row["updated_at"], "isoformat") else str(s_row["updated_at"])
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
                    "SELECT * FROM conflict_records WHERE id = %s AND merchant_id = %s FOR UPDATE",
                    (request.conflict_id, request.merchant_id),
                )
                row = cur.fetchone()
                if row is None:
                    return None

                raw_local = row["local_payload"]
                local_payload = json.loads(raw_local) if isinstance(raw_local, str) else dict(raw_local)
                entity_id = str(row["entity_id"])
                entity_type = str(row["entity_type"])
                details = f"Resolved via {request.strategy} by {request.resolved_by}"

                if request.strategy == "keep_client":
                    if entity_type == "customer":
                        cur.execute(
                            """
                            UPDATE customers
                            SET name = %s, phone = %s, address = %s, notes = %s, version = version + 1, updated_at = %s
                            WHERE id = %s AND merchant_id = %s
                            """,
                            (
                                str(local_payload.get("name", "")).strip(),
                                str(local_payload.get("phone", "")).strip(),
                                str(local_payload.get("address", "")).strip(),
                                str(local_payload.get("notes", "")).strip(),
                                now,
                                entity_id,
                                request.merchant_id,
                            ),
                        )
                    elif entity_type == "product":
                        cur.execute(
                            """
                            UPDATE products
                            SET name = %s, sku = %s, category = %s, selling_price = %s,
                                low_stock_threshold = %s, unit = %s, version = version + 1, updated_at = %s
                            WHERE id = %s AND merchant_id = %s
                            """,
                            (
                                str(local_payload.get("name", "")).strip(),
                                str(local_payload.get("sku", "")).strip(),
                                str(local_payload.get("category", "General")).strip(),
                                _money(local_payload.get("selling_price", 0)),
                                int(local_payload.get("low_stock_threshold", 5)),
                                str(local_payload.get("unit", "unit")).strip(),
                                now,
                                entity_id,
                                request.merchant_id,
                            ),
                        )

                cur.execute(
                    "UPDATE conflict_records SET resolution_status = 'resolved', resolution_details = %s, resolved_at = %s WHERE id = %s AND merchant_id = %s RETURNING *",
                    (details, now, request.conflict_id, request.merchant_id),
                )
                updated = cur.fetchone()
                cur.execute(
                    """
                    INSERT INTO transaction_history (
                        merchant_id, related_transaction_id, action_type,
                        previous_value, new_value, related_entity_id, description, created_at
                    ) VALUES (%s, %s, 'conflict_resolved', %s, %s, %s, %s, %s)
                    """,
                    (
                        request.merchant_id,
                        request.conflict_id,
                        f"v{row['server_version']}",
                        request.strategy,
                        entity_id,
                        details,
                        now,
                    ),
                )
            conn.commit()
        if updated is None:
            return None
        return EntityConflictRecordSchema(**{**updated, "id": str(updated["id"]), "merchant_id": str(updated["merchant_id"])})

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
