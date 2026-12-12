from datetime import datetime, timezone
from pathlib import Path
from fastapi.testclient import TestClient

from app.core.config import get_settings
from app.main import app


def _make_client(tmp_path: Path) -> TestClient:
    settings = get_settings()
    settings.database_url = ""
    settings.local_db_path = str(tmp_path / "phase5_ops.db")
    settings.api_key = ""
    return TestClient(app)


def test_idempotent_operations_and_server_recalculation(tmp_path: Path) -> None:
    client = _make_client(tmp_path)
    now = datetime.now(timezone.utc).isoformat()
    merchant_id = "11111111-1111-1111-1111-111111111111"

    batch = {
        "merchant_id": merchant_id,
        "operations": [
            {
                "operation_id": "op-cust-1",
                "entity_id": "cust-1",
                "entity_type": "customer",
                "operation_type": "customer_create",
                "device_id": "dev-android",
                "user_id": merchant_id,
                "client_timestamp": now,
                "local_sequence": 1,
                "payload": {"name": "Asha", "phone": "+919820111223", "opening_balance": 0},
            },
            {
                "operation_id": "op-prod-1",
                "entity_id": "prod-1",
                "entity_type": "product",
                "operation_type": "product_create",
                "device_id": "dev-android",
                "user_id": merchant_id,
                "client_timestamp": now,
                "local_sequence": 2,
                "payload": {
                    "name": "Rice 25kg",
                    "sku": "R-25",
                    "category": "Grains",
                    "selling_price": 1200.0,
                    "current_stock": 10,
                    "low_stock_threshold": 3,
                    "unit": "bag",
                },
            },
            {
                "operation_id": "op-sale-1",
                "entity_id": "sale-1",
                "entity_type": "sale",
                "operation_type": "credit_sale",
                "device_id": "dev-android",
                "user_id": merchant_id,
                "client_timestamp": now,
                "local_sequence": 3,
                "payload": {
                    "customer_id": "cust-1",
                    "items": [{"product_id": "prod-1", "quantity": 2}],
                    "item_details": "Rice 25kg x2",
                    "payment_amount": 400.0,
                    "payment_method": "partial",
                },
            },
            {
                "operation_id": "op-pay-1",
                "entity_id": "pay-1",
                "entity_type": "payment",
                "operation_type": "payment",
                "device_id": "dev-android",
                "user_id": merchant_id,
                "client_timestamp": now,
                "local_sequence": 4,
                "payload": {
                    "customer_id": "cust-1",
                    "amount": 500.0,
                    "payment_method": "upi",
                },
            },
        ],
    }

    res1 = client.post(
        "/api/v1/sync/operations",
        json=batch,
        headers={"X-Merchant-Id": merchant_id},
    )
    assert res1.status_code == 200
    assert [a["status"] for a in res1.json()["acknowledgements"]] == [
        "accepted",
        "accepted",
        "accepted",
        "accepted",
    ]

    # Duplicate delivery (Test D)
    res2 = client.post(
        "/api/v1/sync/operations",
        json=batch,
        headers={"X-Merchant-Id": merchant_id},
    )
    assert res2.status_code == 200
    assert [a["status"] for a in res2.json()["acknowledgements"]] == [
        "duplicate",
        "duplicate",
        "duplicate",
        "duplicate",
    ]

    changes = client.get(
        "/api/v1/sync/changes",
        params={"merchant_id": merchant_id},
        headers={"X-Merchant-Id": merchant_id},
    )
    assert changes.status_code == 200
    data = changes.json()
    assert len(data["sales"]) == 1
    assert len(data["payments"]) == 1
    assert data["products"][0]["current_stock"] == 8
    # 2 * 1200 = 2400 total; 400 paid at sale + 500 payment = 900 paid -> 1500 due
    assert data["customers"][0]["outstanding_balance"] == 1500.0


def test_conflict_detection_resolution_and_stock_movements(tmp_path: Path) -> None:
    client = _make_client(tmp_path)
    now = datetime.now(timezone.utc).isoformat()
    merchant_id = "11111111-1111-1111-1111-111111111111"

    # Seed customer and product
    client.post(
        "/api/v1/sync/operations",
        headers={"X-Merchant-Id": merchant_id},
        json={
            "merchant_id": merchant_id,
            "operations": [
                {
                    "operation_id": "op-c1",
                    "entity_id": "cust-1",
                    "entity_type": "customer",
                    "operation_type": "customer_create",
                    "device_id": "dev-1",
                    "user_id": merchant_id,
                    "client_timestamp": now,
                    "local_sequence": 1,
                    "payload": {"name": "Kiran", "phone": "+919765433445"},
                },
                {
                    "operation_id": "op-p1",
                    "entity_id": "prod-1",
                    "entity_type": "product",
                    "operation_type": "product_create",
                    "device_id": "dev-1",
                    "user_id": merchant_id,
                    "client_timestamp": now,
                    "local_sequence": 2,
                    "payload": {"name": "Oil", "sku": "OIL-1", "selling_price": 150.0, "current_stock": 20},
                },
            ],
        },
    )

    # Device 1 updates customer (v1 -> v2)
    u1 = client.post(
        "/api/v1/sync/operations",
        headers={"X-Merchant-Id": merchant_id},
        json={
            "merchant_id": merchant_id,
            "operations": [
                {
                    "operation_id": "op-cu-1",
                    "entity_id": "cust-1",
                    "entity_type": "customer",
                    "operation_type": "customer_update",
                    "device_id": "dev-1",
                    "user_id": merchant_id,
                    "client_timestamp": now,
                    "local_sequence": 3,
                    "payload": {"name": "Kiran Store", "phone": "+919765433445", "base_version": 1},
                }
            ],
        },
    )
    assert u1.json()["acknowledgements"][0]["status"] == "accepted"

    # Device 2 updates customer with stale base_version=1 -> conflict (Test E)
    u2 = client.post(
        "/api/v1/sync/operations",
        headers={"X-Merchant-Id": merchant_id},
        json={
            "merchant_id": merchant_id,
            "operations": [
                {
                    "operation_id": "op-cu-2",
                    "entity_id": "cust-1",
                    "entity_type": "customer",
                    "operation_type": "customer_update",
                    "device_id": "dev-2",
                    "user_id": merchant_id,
                    "client_timestamp": now,
                    "local_sequence": 1,
                    "payload": {"name": "Kiran Mart", "phone": "+919765433445", "base_version": 1},
                }
            ],
        },
    )
    assert u2.json()["acknowledgements"][0]["status"] == "conflict"

    conflicts = client.get(
        "/api/v1/sync/conflicts",
        params={"merchant_id": merchant_id},
        headers={"X-Merchant-Id": merchant_id},
    ).json()
    assert len(conflicts) == 1
    conflict_id = conflicts[0]["id"]

    resolved = client.post(
        "/api/v1/sync/conflicts/resolve",
        headers={"X-Merchant-Id": merchant_id},
        json={
            "merchant_id": merchant_id,
            "conflict_id": conflict_id,
            "strategy": "keep_client",
        },
    )
    assert resolved.status_code == 200
    assert resolved.json()["resolution_status"] == "resolved"

    # Inventory movements from two devices (Test F: 20 + 5 - 3 = 22)
    m = client.post(
        "/api/v1/sync/operations",
        headers={"X-Merchant-Id": merchant_id},
        json={
            "merchant_id": merchant_id,
            "operations": [
                {
                    "operation_id": "op-stk-1",
                    "entity_id": "stk-1",
                    "entity_type": "stock_movement",
                    "operation_type": "stock_addition",
                    "device_id": "dev-1",
                    "user_id": merchant_id,
                    "client_timestamp": now,
                    "local_sequence": 4,
                    "payload": {"product_id": "prod-1", "delta_qty": 5, "reason": "Restock"},
                },
                {
                    "operation_id": "op-stk-2",
                    "entity_id": "stk-2",
                    "entity_type": "stock_movement",
                    "operation_type": "stock_reduction",
                    "device_id": "dev-2",
                    "user_id": merchant_id,
                    "client_timestamp": now,
                    "local_sequence": 2,
                    "payload": {"product_id": "prod-1", "delta_qty": -3, "reason": "Sale"},
                },
            ],
        },
    )
    assert [a["status"] for a in m.json()["acknowledgements"]] == ["accepted", "accepted"]
    changes = client.get(
        "/api/v1/sync/changes",
        params={"merchant_id": merchant_id},
        headers={"X-Merchant-Id": merchant_id},
    ).json()
    assert changes["products"][0]["current_stock"] == 22
    assert changes["customers"][0]["name"] == "Kiran Mart"

    # Missing X-Merchant-Id returns 403
    missing_hdr = client.get("/api/v1/sync/status", params={"merchant_id": merchant_id})
    assert missing_hdr.status_code == 403

    # Account ownership mismatch returns 403
    forbidden = client.get(
        "/api/v1/sync/status",
        params={"merchant_id": merchant_id},
        headers={"X-Merchant-Id": "other-merchant"},
    )
    assert forbidden.status_code == 403

    # Invalid API key returns 401 when API key is configured
    settings = get_settings()
    settings.api_key = "super-secret-backend-key"
    try:
        unauth = client.get(
            "/api/v1/sync/status",
            params={"merchant_id": merchant_id},
            headers={"X-Merchant-Id": merchant_id, "X-API-Key": "wrong-key"},
        )
        assert unauth.status_code == 401
    finally:
        settings.api_key = ""


def test_phase5_complete_sync_deletes_suppliers_team_settings(tmp_path):
    client = _make_client(tmp_path)
    merchant_id = "merchant-complete-1"
    now = datetime.now(timezone.utc).isoformat()

    batch1 = client.post(
        "/api/v1/sync/operations",
        headers={"X-Merchant-Id": merchant_id},
        json={
            "merchant_id": merchant_id,
            "operations": [
                {
                    "operation_id": "op-c-1",
                    "entity_id": "cust-del-1",
                    "entity_type": "customer",
                    "operation_type": "customer_create",
                    "device_id": "dev-1",
                    "user_id": merchant_id,
                    "client_timestamp": now,
                    "local_sequence": 1,
                    "payload": {"name": "To Delete", "phone": "+919000011111"},
                },
                {
                    "operation_id": "op-p-1",
                    "entity_id": "prod-del-1",
                    "entity_type": "product",
                    "operation_type": "product_create",
                    "device_id": "dev-1",
                    "user_id": merchant_id,
                    "client_timestamp": now,
                    "local_sequence": 2,
                    "payload": {
                        "name": "Old Soap",
                        "sku": "OS-1",
                        "selling_price": 30.0,
                        "current_stock": 10,
                    },
                },
                {
                    "operation_id": "op-s-1",
                    "entity_id": "sup-1",
                    "entity_type": "supplier",
                    "operation_type": "supplier_create",
                    "device_id": "dev-1",
                    "user_id": merchant_id,
                    "client_timestamp": now,
                    "local_sequence": 3,
                    "payload": {
                        "name": "Deccan Mills",
                        "phone": "+919888877777",
                        "opening_payable": 0.0,
                    },
                },
                {
                    "operation_id": "op-sp-1",
                    "entity_id": "stx-1",
                    "entity_type": "supplier_transaction",
                    "operation_type": "supplier_purchase",
                    "device_id": "dev-1",
                    "user_id": merchant_id,
                    "client_timestamp": now,
                    "local_sequence": 4,
                    "payload": {
                        "supplier_id": "sup-1",
                        "amount": 1500.0,
                        "payment_method": "credit",
                        "notes": "Grain lot",
                    },
                },
                {
                    "operation_id": "op-spay-1",
                    "entity_id": "stx-2",
                    "entity_type": "supplier_transaction",
                    "operation_type": "supplier_payment",
                    "device_id": "dev-1",
                    "user_id": merchant_id,
                    "client_timestamp": now,
                    "local_sequence": 5,
                    "payload": {
                        "supplier_id": "sup-1",
                        "amount": 500.0,
                        "payment_method": "upi",
                        "notes": "Advance",
                    },
                },
                {
                    "operation_id": "op-tm-1",
                    "entity_id": "tm-1",
                    "entity_type": "team_member",
                    "operation_type": "team_create",
                    "device_id": "dev-1",
                    "user_id": merchant_id,
                    "client_timestamp": now,
                    "local_sequence": 6,
                    "payload": {
                        "name": "Anil",
                        "phone": "+919777766666",
                        "role": "Staff",
                        "relationship": "Staff",
                        "device_name": "Counter Phone",
                        "can_manage_finance": False,
                        "can_manage_settings": False,
                    },
                },
                {
                    "operation_id": "op-set-1",
                    "entity_id": "merchant_settings",
                    "entity_type": "merchant_settings",
                    "operation_type": "settings_update",
                    "device_id": "dev-1",
                    "user_id": merchant_id,
                    "client_timestamp": now,
                    "local_sequence": 7,
                    "payload": {
                        "settings": {
                            "owner_name": "Satvik",
                            "business_name": "Satvik Kirana",
                            "language_code": "kn",
                            "is_dark_mode": 1,
                        }
                    },
                },
            ],
        },
    )
    assert batch1.status_code == 200
    assert all(a["status"] == "accepted" for a in batch1.json()["acknowledgements"])

    # Duplicate delivery returns duplicate
    dup = client.post(
        "/api/v1/sync/operations",
        headers={"X-Merchant-Id": merchant_id},
        json={
            "merchant_id": merchant_id,
            "operations": [
                {
                    "operation_id": "op-sp-1",
                    "entity_id": "stx-1",
                    "entity_type": "supplier_transaction",
                    "operation_type": "supplier_purchase",
                    "device_id": "dev-1",
                    "user_id": merchant_id,
                    "client_timestamp": now,
                    "local_sequence": 4,
                    "payload": {
                        "supplier_id": "sup-1",
                        "amount": 1500.0,
                        "payment_method": "credit",
                        "notes": "Grain lot",
                    },
                }
            ],
        },
    )
    assert dup.json()["acknowledgements"][0]["status"] == "duplicate"

    # Supplier update conflict detection (stale base_version=0 vs 1)
    conflict_res = client.post(
        "/api/v1/sync/operations",
        headers={"X-Merchant-Id": merchant_id},
        json={
            "merchant_id": merchant_id,
            "operations": [
                {
                    "operation_id": "op-sup-conf",
                    "entity_id": "sup-1",
                    "entity_type": "supplier",
                    "operation_type": "supplier_update",
                    "device_id": "dev-2",
                    "user_id": merchant_id,
                    "client_timestamp": now,
                    "local_sequence": 1,
                    "payload": {
                        "name": "Deccan Conflicted",
                        "phone": "+919888877777",
                        "base_version": 0,
                    },
                }
            ],
        },
    )
    assert conflict_res.json()["acknowledgements"][0]["status"] == "conflict"

    # Deletions propagate as tombstones
    deletes = client.post(
        "/api/v1/sync/operations",
        headers={"X-Merchant-Id": merchant_id},
        json={
            "merchant_id": merchant_id,
            "operations": [
                {
                    "operation_id": "op-c-del",
                    "entity_id": "cust-del-1",
                    "entity_type": "customer",
                    "operation_type": "customer_delete",
                    "device_id": "dev-1",
                    "user_id": merchant_id,
                    "client_timestamp": now,
                    "local_sequence": 8,
                    "payload": {"base_version": 1},
                },
                {
                    "operation_id": "op-p-del",
                    "entity_id": "prod-del-1",
                    "entity_type": "product",
                    "operation_type": "product_delete",
                    "device_id": "dev-1",
                    "user_id": merchant_id,
                    "client_timestamp": now,
                    "local_sequence": 9,
                    "payload": {"base_version": 1},
                },
                {
                    "operation_id": "op-tm-del",
                    "entity_id": "tm-1",
                    "entity_type": "team_member",
                    "operation_type": "team_delete",
                    "device_id": "dev-1",
                    "user_id": merchant_id,
                    "client_timestamp": now,
                    "local_sequence": 10,
                    "payload": {},
                },
            ],
        },
    )
    assert all(a["status"] == "accepted" for a in deletes.json()["acknowledgements"])

    changes = client.get(
        "/api/v1/sync/changes",
        params={"merchant_id": merchant_id},
        headers={"X-Merchant-Id": merchant_id},
    ).json()
    assert changes["customers"][0]["deleted_at"] is not None
    assert changes["products"][0]["deleted_at"] is not None
    assert changes["suppliers"][0]["payable_balance"] == 1000.0
    assert len(changes["supplier_transactions"]) == 2
    assert changes["team_members"][0]["deleted_at"] is not None
    assert changes["merchant_settings"]["business_name"] == "Satvik Kirana"


