import json
from datetime import datetime, timezone
from decimal import Decimal
from typing import Any

from app.db.postgres_operations_store import PostgresOperationsSyncStore
from app.schemas.sync import (
    OperationBatchRequest,
    OutboxOperationPayload,
    ResolveEntityConflictRequest,
)


class _FakeCursor:
    def __init__(self, state: dict[str, Any]) -> None:
        self.state = state
        self._rows: list[dict[str, Any]] = []

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def execute(self, sql: str, params: tuple[Any, ...] = ()) -> None:
        s = " ".join(sql.split())
        self._rows = []

        if s.startswith("SAVEPOINT") or s.startswith("RELEASE SAVEPOINT") or s.startswith("ROLLBACK TO SAVEPOINT"):
            return

        if "FROM sync_acknowledgements a LEFT JOIN sync_operations o" in s:
            merchant_id, op_id = params
            ack = self.state["acks"].get((merchant_id, op_id))
            if ack is not None:
                op = self.state["ops"].get((merchant_id, op_id))
                row = dict(ack)
                row["op_entity_id"] = op["entity_id"] if op else None
                self._rows = [row]
            return

        if "SELECT id FROM conflict_records" in s:
            merchant_id, entity_id = params
            matches = [
                c for c in self.state["conflicts"].values()
                if c["merchant_id"] == merchant_id and c["entity_id"] == entity_id
            ]
            if matches:
                self._rows = [{"id": matches[-1]["id"]}]
            return

        if "INSERT INTO sync_operations" in s:
            op_id, merchant_id, entity_id, entity_type, op_type, device_id, user_id, ts, seq, payload_json, ack_at = params
            key = (merchant_id, op_id)
            if key not in self.state["ops"]:
                self.state["ops"][key] = {
                    "operation_id": op_id,
                    "merchant_id": merchant_id,
                    "entity_id": entity_id,
                    "entity_type": entity_type,
                    "operation_type": op_type,
                    "device_id": device_id,
                    "user_id": user_id,
                    "client_timestamp": ts,
                    "local_sequence": seq,
                    "payload": json.loads(payload_json),
                    "server_ack_at": ack_at,
                }
            return

        if "INSERT INTO sync_acknowledgements" in s:
            merchant_id, op_id, status, server_version, detail, ack_at = params
            key = (merchant_id, op_id)
            if key not in self.state["acks"]:
                self.state["acks"][key] = {
                    "merchant_id": merchant_id,
                    "operation_id": op_id,
                    "status": status,
                    "server_version": server_version,
                    "detail": detail,
                    "server_ack_at": ack_at,
                }
            return

        if "INSERT INTO customers" in s:
            cid, mid, name, phone, address, total_credit, total_paid, notes, created_at, updated_at = params
            if cid not in self.state["customers"]:
                self.state["customers"][cid] = {
                    "id": cid,
                    "merchant_id": mid,
                    "name": name,
                    "phone": phone,
                    "address": address,
                    "total_credit": total_credit,
                    "total_paid": Decimal("0.00"),
                    "outstanding_balance": total_paid,
                    "notes": notes,
                    "version": 1,
                    "created_at": created_at,
                    "updated_at": updated_at,
                }
            return

        if "SELECT * FROM customers WHERE id = %s AND merchant_id = %s" in s:
            cid, mid = params
            c = self.state["customers"].get(cid)
            if c and c["merchant_id"] == mid:
                self._rows = [dict(c)]
            return

        if "UPDATE customers SET total_credit = total_credit + %s" in s:
            credit_due, paid, credit_due2, now, cid, mid = params
            c = self.state["customers"][cid]
            c["total_credit"] += credit_due
            c["total_paid"] += paid
            c["outstanding_balance"] = max(Decimal("0.00"), c["outstanding_balance"] + credit_due2)
            c["updated_at"] = now
            return

        if "UPDATE customers SET total_credit = %s, total_paid = %s, outstanding_balance = %s" in s:
            next_credit, next_paid, next_bal, now, cid, mid = params
            c = self.state["customers"][cid]
            c["total_credit"] = next_credit
            c["total_paid"] = next_paid
            c["outstanding_balance"] = next_bal
            c["updated_at"] = now
            return

        if "INSERT INTO products" in s:
            pid, mid, name, sku, cat, sp, pp, stock, thresh, unit, created_at, updated_at = params
            if pid not in self.state["products"]:
                self.state["products"][pid] = {
                    "id": pid,
                    "merchant_id": mid,
                    "name": name,
                    "sku": sku,
                    "category": cat,
                    "selling_price": sp,
                    "purchase_price": pp,
                    "current_stock": stock,
                    "low_stock_threshold": thresh,
                    "unit": unit,
                    "version": 1,
                    "created_at": created_at,
                    "updated_at": updated_at,
                }
            return

        if "SELECT * FROM products WHERE id = %s AND merchant_id = %s" in s:
            pid, mid = params
            p = self.state["products"].get(pid)
            if p and p["merchant_id"] == mid:
                self._rows = [dict(p)]
            return

        if "UPDATE products SET name = %s, sku = %s, category = %s, selling_price = %s, low_stock_threshold = %s, unit = %s, version = %s" in s:
            name, sku, cat, sp, thresh, unit, next_ver, now, pid, mid = params
            p = self.state["products"][pid]
            p.update({
                "name": name,
                "sku": sku,
                "category": cat,
                "selling_price": sp,
                "low_stock_threshold": thresh,
                "unit": unit,
                "version": next_ver,
                "updated_at": now,
            })
            return

        if "UPDATE products SET name = %s, sku = %s, category = %s, selling_price = %s, low_stock_threshold = %s, unit = %s, version = version + 1" in s:
            name, sku, cat, sp, thresh, unit, now, pid, mid = params
            p = self.state["products"][pid]
            p.update({
                "name": name,
                "sku": sku,
                "category": cat,
                "selling_price": sp,
                "low_stock_threshold": thresh,
                "unit": unit,
                "version": p["version"] + 1,
                "updated_at": now,
            })
            return

        if "UPDATE products SET current_stock = current_stock + %s" in s:
            restore_qty, now, pid, mid = params
            p = self.state["products"][pid]
            p["current_stock"] += restore_qty
            p["updated_at"] = now
            return

        if "UPDATE products SET current_stock = %s" in s:
            next_stock, now, pid, mid = params
            p = self.state["products"][pid]
            p["current_stock"] = next_stock
            p["updated_at"] = now
            return

        if "INSERT INTO stock_movements" in s:
            mid, op_id, prod_id, delta_qty, reason, now = params
            self.state["stock_movements"].append({
                "merchant_id": mid,
                "operation_id": op_id,
                "product_id": prod_id,
                "delta_qty": delta_qty,
                "reason": reason,
                "created_at": now,
            })
            return

        if "SELECT * FROM stock_movements WHERE merchant_id = %s AND operation_id LIKE %s" in s:
            mid, pattern = params
            prefix = pattern[:-1]
            self._rows = [
                dict(m) for m in self.state["stock_movements"]
                if m["merchant_id"] == mid and m["operation_id"].startswith(prefix)
            ]
            return

        if "INSERT INTO sales" in s and "'reversal'" not in s:
            sid, mid, op_id, cid, tx_type, details, total, paid, method, notes, now = params
            self.state["sales"][sid] = {
                "id": sid,
                "merchant_id": mid,
                "operation_id": op_id,
                "customer_id": cid,
                "tx_type": tx_type,
                "item_details": details,
                "total_amount": total,
                "payment_amount": paid,
                "payment_method": method,
                "notes": notes,
                "created_at": now,
            }
            return

        if "INSERT INTO sales" in s and "'reversal'" in s:
            sid, mid, op_id, cid, details, total, paid, method, reason, now = params
            self.state["sales"][sid] = {
                "id": sid,
                "merchant_id": mid,
                "operation_id": op_id,
                "customer_id": cid,
                "tx_type": "reversal",
                "item_details": details,
                "total_amount": total,
                "payment_amount": paid,
                "payment_method": method,
                "notes": reason,
                "created_at": now,
            }
            return

        if "SELECT * FROM sales WHERE id = %s AND merchant_id = %s" in s:
            sid, mid = params
            sale = self.state["sales"].get(sid)
            if sale and sale["merchant_id"] == mid:
                self._rows = [dict(sale)]
            return

        if "SELECT * FROM payments WHERE id = %s AND merchant_id = %s" in s:
            self._rows = []
            return

        if "INSERT INTO conflict_records" in s:
            cid, mid, eid, lver, sver, dev, lpay, spay, now = params
            etype = "product" if "'product'" in s else "customer"
            field = "details" if "'details'" in s else "profile"
            self.state["conflicts"][cid] = {
                "id": cid,
                "merchant_id": mid,
                "entity_id": eid,
                "entity_type": etype,
                "conflicting_field": field,
                "local_version": lver,
                "server_version": sver,
                "device_id": dev,
                "local_payload": json.loads(lpay),
                "server_payload": json.loads(spay),
                "resolution_status": "unresolved",
                "resolution_details": "",
                "created_at": now,
                "resolved_at": None,
            }
            return

        if "SELECT * FROM conflict_records WHERE id = %s AND merchant_id = %s" in s:
            cid, mid = params
            c = self.state["conflicts"].get(cid)
            if c and c["merchant_id"] == mid:
                self._rows = [dict(c)]
            return

        if "UPDATE conflict_records SET resolution_status = 'resolved'" in s:
            details, now, cid, mid = params
            c = self.state["conflicts"][cid]
            c["resolution_status"] = "resolved"
            c["resolution_details"] = details
            c["resolved_at"] = now
            self._rows = [dict(c)]
            return

        if "SELECT 1 FROM transaction_history" in s:
            mid, rel_id = params
            hit = any(
                h["merchant_id"] == mid
                and h["related_transaction_id"] == rel_id
                and h["action_type"] == "transaction_reversed"
                for h in self.state["history"]
            )
            self._rows = [{"?column?": 1}] if hit else []
            return

        if "INSERT INTO transaction_history" in s:
            self.state["history"].append({
                "merchant_id": params[0],
                "related_transaction_id": params[1],
                "action_type": "conflict_resolved" if "'conflict_resolved'" in s else "transaction_reversed",
            })
            return

    def fetchone(self):
        return self._rows[0] if self._rows else None

    def fetchall(self):
        return list(self._rows)


class _FakeConn:
    def __init__(self, state: dict[str, Any]) -> None:
        self.state = state

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def cursor(self):
        return _FakeCursor(self.state)

    def commit(self):
        return None


class _FakePostgresStore(PostgresOperationsSyncStore):
    def __init__(self) -> None:
        super().__init__("postgresql://fake")
        self.state: dict[str, Any] = {
            "customers": {},
            "products": {},
            "sales": {},
            "stock_movements": [],
            "ops": {},
            "acks": {},
            "conflicts": {},
            "history": [],
        }

    def _connect(self):
        return _FakeConn(self.state)


def test_postgres_product_update_conflict_keep_client_sale_stock_and_reversal() -> None:
    store = _FakePostgresStore()
    now = datetime.now(timezone.utc)
    mid = "11111111-1111-1111-1111-111111111111"

    # 1. Seed customer + product
    res1 = store.process_operations(
        OperationBatchRequest(
            merchant_id=mid,
            operations=[
                OutboxOperationPayload(
                    operation_id="op-c1",
                    entity_id="cust-1",
                    entity_type="customer",
                    operation_type="customer_create",
                    device_id="dev-1",
                    user_id=mid,
                    client_timestamp=now,
                    local_sequence=1,
                    payload={"name": "Asha", "phone": "+919000000001"},
                ),
                OutboxOperationPayload(
                    operation_id="op-p1",
                    entity_id="prod-1",
                    entity_type="product",
                    operation_type="product_create",
                    device_id="dev-1",
                    user_id=mid,
                    client_timestamp=now,
                    local_sequence=2,
                    payload={"name": "Rice", "sku": "R1", "selling_price": 100.0, "current_stock": 10},
                ),
            ],
        )
    )
    assert [a.status for a in res1.acknowledgements] == ["accepted", "accepted"]

    # 2. Update product v1 -> v2, then stale product_update -> conflict + duplicate replay preserves conflict_id
    u1 = store.process_operations(
        OperationBatchRequest(
            merchant_id=mid,
            operations=[
                OutboxOperationPayload(
                    operation_id="op-pu1",
                    entity_id="prod-1",
                    entity_type="product",
                    operation_type="product_update",
                    device_id="dev-1",
                    user_id=mid,
                    client_timestamp=now,
                    local_sequence=3,
                    payload={"name": "Rice Gold", "selling_price": 120.0, "base_version": 1},
                )
            ],
        )
    )
    assert u1.acknowledgements[0].status == "accepted"
    assert store.state["products"]["prod-1"]["version"] == 2

    u2 = store.process_operations(
        OperationBatchRequest(
            merchant_id=mid,
            operations=[
                OutboxOperationPayload(
                    operation_id="op-pu2",
                    entity_id="prod-1",
                    entity_type="product",
                    operation_type="product_update",
                    device_id="dev-2",
                    user_id=mid,
                    client_timestamp=now,
                    local_sequence=1,
                    payload={"name": "Rice Platinum", "selling_price": 130.0, "base_version": 1},
                )
            ],
        )
    )
    assert u2.acknowledgements[0].status == "conflict"
    conflict_id = u2.acknowledgements[0].conflict_id
    assert conflict_id is not None

    u2_dup = store.process_operations(
        OperationBatchRequest(
            merchant_id=mid,
            operations=[
                OutboxOperationPayload(
                    operation_id="op-pu2",
                    entity_id="prod-1",
                    entity_type="product",
                    operation_type="product_update",
                    device_id="dev-2",
                    user_id=mid,
                    client_timestamp=now,
                    local_sequence=1,
                    payload={"name": "Rice Platinum", "selling_price": 130.0, "base_version": 1},
                )
            ],
        )
    )
    assert u2_dup.acknowledgements[0].status == "duplicate"
    assert u2_dup.acknowledgements[0].conflict_id == conflict_id

    # keep_client applies payload to product
    resolved = store.resolve_conflict(
        ResolveEntityConflictRequest(merchant_id=mid, conflict_id=conflict_id, strategy="keep_client")
    )
    assert resolved is not None and resolved.resolution_status == "resolved"
    assert store.state["products"]["prod-1"]["name"] == "Rice Platinum"

    # 3. Invalid sale payment (> total) is rejected; valid sale creates stock_movements; reversal restores stock & balance
    bad_sale = store.process_operations(
        OperationBatchRequest(
            merchant_id=mid,
            operations=[
                OutboxOperationPayload(
                    operation_id="op-sale-bad",
                    entity_id="sale-bad",
                    entity_type="sale",
                    operation_type="cash_sale",
                    device_id="dev-1",
                    user_id=mid,
                    client_timestamp=now,
                    local_sequence=4,
                    payload={
                        "customer_id": "cust-1",
                        "items": [{"product_id": "prod-1", "quantity": 1}],
                        "payment_amount": 9999.0,
                    },
                )
            ],
        )
    )
    assert bad_sale.acknowledgements[0].status == "rejected"

    good_sale = store.process_operations(
        OperationBatchRequest(
            merchant_id=mid,
            operations=[
                OutboxOperationPayload(
                    operation_id="op-sale-1",
                    entity_id="sale-1",
                    entity_type="sale",
                    operation_type="credit_sale",
                    device_id="dev-1",
                    user_id=mid,
                    client_timestamp=now,
                    local_sequence=5,
                    payload={
                        "customer_id": "cust-1",
                        "items": [{"product_id": "prod-1", "quantity": 2}],
                        "item_details": "Rice Platinum x2",
                        "payment_amount": 60.0,
                        "payment_method": "partial",
                    },
                )
            ],
        )
    )
    assert good_sale.acknowledgements[0].status == "accepted"
    assert store.state["products"]["prod-1"]["current_stock"] == 8
    assert store.state["customers"]["cust-1"]["outstanding_balance"] == Decimal("200.00")
    assert len(store.state["stock_movements"]) == 1

    rev = store.process_operations(
        OperationBatchRequest(
            merchant_id=mid,
            operations=[
                OutboxOperationPayload(
                    operation_id="op-rev-1",
                    entity_id="rev-1",
                    entity_type="reversal",
                    operation_type="reversal",
                    device_id="dev-1",
                    user_id=mid,
                    client_timestamp=now,
                    local_sequence=6,
                    payload={"target_transaction_id": "sale-1", "reason": "Returned"},
                )
            ],
        )
    )
    assert rev.acknowledgements[0].status == "accepted"
    assert store.state["products"]["prod-1"]["current_stock"] == 10
    assert store.state["customers"]["cust-1"]["outstanding_balance"] == Decimal("0.00")
