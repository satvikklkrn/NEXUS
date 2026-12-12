from datetime import datetime, timezone
from pathlib import Path
from fastapi.testclient import TestClient

from app.core.config import get_settings
from app.main import app


def _make_client(tmp_path: Path) -> TestClient:
    settings = get_settings()
    settings.database_url = ""
    settings.local_db_path = str(tmp_path / "test_sync.db")
    settings.api_key = ""
    return TestClient(app)


def test_idempotent_push_prevents_duplicates(tmp_path: Path) -> None:
    client = _make_client(tmp_path)
    now = datetime.now(timezone.utc).isoformat()
    payload = {
        "merchant_id": "merchant-1",
        "transactions": [
            {
                "client_tx_id": "tx-uuid-001",
                "merchant_id": "merchant-1",
                "customer_name": "Ramesh",
                "tx_type": "sale",
                "amount": 450.0,
                "payment_method": "upi",
                "notes": "Rice bag",
                "version": 1,
                "base_version": 0,
                "created_at": now,
                "updated_at": now,
            }
        ],
    }

    first = client.post("/api/v1/sync/push", json=payload)
    assert first.status_code == 200
    assert first.json()["accepted_ids"] == ["tx-uuid-001"]
    assert first.json()["duplicate_ids"] == []

    second = client.post("/api/v1/sync/push", json=payload)
    assert second.status_code == 200
    assert second.json()["accepted_ids"] == []
    assert second.json()["duplicate_ids"] == ["tx-uuid-001"]

    pulled = client.get("/api/v1/sync/pull", params={"merchant_id": "merchant-1"})
    assert pulled.status_code == 200
    assert len(pulled.json()["transactions"]) == 1


def test_conflict_detection_and_resolution(tmp_path: Path) -> None:
    client = _make_client(tmp_path)
    now = datetime.now(timezone.utc).isoformat()
    initial = {
        "merchant_id": "merchant-1",
        "transactions": [
            {
                "client_tx_id": "tx-uuid-002",
                "merchant_id": "merchant-1",
                "customer_name": "Sita",
                "tx_type": "sale",
                "amount": 1000.0,
                "payment_method": "cash",
                "notes": "Initial",
                "version": 1,
                "base_version": 0,
                "created_at": now,
                "updated_at": now,
            }
        ],
    }
    assert client.post("/api/v1/sync/push", json=initial).status_code == 200

    # Simulate stale client update (base_version=0 instead of 1)
    stale_update = {
        "merchant_id": "merchant-1",
        "transactions": [
            {
                "client_tx_id": "tx-uuid-002",
                "merchant_id": "merchant-1",
                "customer_name": "Sita",
                "tx_type": "sale",
                "amount": 1200.0,
                "payment_method": "cash",
                "notes": "Offline edit",
                "version": 2,
                "base_version": 0,
                "created_at": now,
                "updated_at": now,
            }
        ],
    }
    conflict_res = client.post("/api/v1/sync/push", json=stale_update)
    assert conflict_res.status_code == 200
    conflicts = conflict_res.json()["conflicts"]
    assert len(conflicts) == 1
    assert conflicts[0]["client_tx_id"] == "tx-uuid-002"

    resolved = client.post(
        "/api/v1/sync/resolve",
        json={
            "merchant_id": "merchant-1",
            "client_tx_id": "tx-uuid-002",
            "strategy": "keep_client",
            "client_record": stale_update["transactions"][0],
        },
    )
    assert resolved.status_code == 200
    assert resolved.json()["amount"] == 1200.0
    assert resolved.json()["version"] == 2

