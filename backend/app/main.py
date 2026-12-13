from datetime import datetime
from fastapi import FastAPI, Header, HTTPException, Query
from fastapi.middleware.cors import CORSMiddleware

from app.core.config import get_settings
from app.db.operations_store import OperationsSyncStore, SQLiteOperationsSyncStore
from app.db.postgres_operations_store import PostgresOperationsSyncStore
from app.db.store import PostgresSyncStore, SQLiteSyncStore, SyncStore
from app.schemas.sync import (
    AnalyticsSummary,
    EntityConflictRecordSchema,
    OperationBatchRequest,
    OperationBatchResponse,
    RemoteChangesResponse,
    ResolveConflictRequest,
    ResolveEntityConflictRequest,
    SyncHistoryEntrySchema,
    SyncPullResponse,
    SyncPushRequest,
    SyncPushResponse,
    SyncStatusResponse,
    TransactionPayload,
)

settings = get_settings()

app = FastAPI(
    title=settings.app_name,
    description=f"{settings.app_tagline} Offline-first merchant sync backend.",
    version="1.1.0",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.allowed_origins,
    allow_credentials="*" not in settings.allowed_origins,
    allow_methods=["*"],
    allow_headers=["*"],
)


def get_store() -> SyncStore:
    if settings.database_url:
        return PostgresSyncStore(settings.database_url)
    return SQLiteSyncStore(settings.local_db_path)


def get_ops_store() -> OperationsSyncStore:
    if settings.database_url:
        return PostgresOperationsSyncStore(settings.database_url)
    return SQLiteOperationsSyncStore(settings.local_db_path)


def verify_api_key(
    x_api_key: str | None,
    x_merchant_id: str | None = None,
    target_merchant_id: str | None = None,
    require_merchant_header: bool = False,
) -> None:
    if settings.api_key and x_api_key != settings.api_key:
        raise HTTPException(status_code=401, detail="Invalid or missing API key")
    if require_merchant_header and not x_merchant_id:
        raise HTTPException(status_code=403, detail="Missing X-Merchant-Id header")
    if x_merchant_id and target_merchant_id and x_merchant_id != target_merchant_id:
        raise HTTPException(status_code=403, detail="Account ownership mismatch")


@app.get("/health")
def health_check() -> dict[str, str]:
    return {
        "status": "ok",
        "app": "Vya.pora",
        "tagline": settings.app_tagline,
        "storage": "supabase_postgres" if settings.database_url else "local_sqlite",
    }


# --- Legacy Phase 1 endpoints (kept for backward compatibility) ---

@app.post("/api/v1/sync/push", response_model=SyncPushResponse)
def push_transactions(
    payload: SyncPushRequest,
    x_api_key: str | None = Header(default=None),
) -> SyncPushResponse:
    verify_api_key(x_api_key)
    return get_store().push_transactions(payload)


@app.get("/api/v1/sync/pull", response_model=SyncPullResponse)
def pull_transactions(
    merchant_id: str = Query(min_length=1),
    since: datetime | None = Query(default=None),
    x_api_key: str | None = Header(default=None),
) -> SyncPullResponse:
    verify_api_key(x_api_key)
    return get_store().pull_transactions(merchant_id=merchant_id, since=since)


@app.post("/api/v1/sync/resolve", response_model=TransactionPayload)
def resolve_conflict(
    payload: ResolveConflictRequest,
    x_api_key: str | None = Header(default=None),
) -> TransactionPayload:
    verify_api_key(x_api_key)
    resolved = get_store().resolve_conflict(payload)
    if resolved is None:
        raise HTTPException(status_code=404, detail="Transaction not found for conflict resolution")
    return resolved


@app.get("/api/v1/analytics/summary", response_model=AnalyticsSummary)
def analytics_summary(
    merchant_id: str = Query(min_length=1),
    x_api_key: str | None = Header(default=None),
) -> AnalyticsSummary:
    verify_api_key(x_api_key)
    return get_store().get_analytics(merchant_id)


# --- Phase 05 Operation-Based Outbox Sync Endpoints ---

@app.post("/api/v1/sync/operations", response_model=OperationBatchResponse)
def upload_operations(
    payload: OperationBatchRequest,
    x_api_key: str | None = Header(default=None),
    x_merchant_id: str | None = Header(default=None),
) -> OperationBatchResponse:
    verify_api_key(x_api_key, x_merchant_id, payload.merchant_id, require_merchant_header=True)
    return get_ops_store().process_operations(payload)


@app.get("/api/v1/sync/changes", response_model=RemoteChangesResponse)
def download_changes(
    merchant_id: str = Query(min_length=1),
    cursor: datetime | None = Query(default=None),
    limit: int = Query(default=100, ge=1, le=500),
    x_api_key: str | None = Header(default=None),
    x_merchant_id: str | None = Header(default=None),
) -> RemoteChangesResponse:
    verify_api_key(x_api_key, x_merchant_id, merchant_id, require_merchant_header=True)
    return get_ops_store().get_changes(merchant_id=merchant_id, cursor=cursor, limit=limit)


@app.get("/api/v1/sync/status", response_model=SyncStatusResponse)
def sync_status(
    merchant_id: str = Query(min_length=1),
    x_api_key: str | None = Header(default=None),
    x_merchant_id: str | None = Header(default=None),
) -> SyncStatusResponse:
    verify_api_key(x_api_key, x_merchant_id, merchant_id, require_merchant_header=True)
    return get_ops_store().get_status(merchant_id)


@app.get("/api/v1/sync/conflicts", response_model=list[EntityConflictRecordSchema])
def list_conflicts(
    merchant_id: str = Query(min_length=1),
    x_api_key: str | None = Header(default=None),
    x_merchant_id: str | None = Header(default=None),
) -> list[EntityConflictRecordSchema]:
    verify_api_key(x_api_key, x_merchant_id, merchant_id, require_merchant_header=True)
    return get_ops_store().get_conflicts(merchant_id)


@app.post("/api/v1/sync/conflicts/resolve", response_model=EntityConflictRecordSchema)
def resolve_entity_conflict(
    payload: ResolveEntityConflictRequest,
    x_api_key: str | None = Header(default=None),
    x_merchant_id: str | None = Header(default=None),
) -> EntityConflictRecordSchema:
    verify_api_key(x_api_key, x_merchant_id, payload.merchant_id, require_merchant_header=True)
    resolved = get_ops_store().resolve_conflict(payload)
    if resolved is None:
        raise HTTPException(status_code=404, detail="Conflict record not found")
    return resolved


@app.get("/api/v1/sync/history", response_model=list[SyncHistoryEntrySchema])
def sync_history(
    merchant_id: str = Query(min_length=1),
    limit: int = Query(default=50, ge=1, le=200),
    x_api_key: str | None = Header(default=None),
    x_merchant_id: str | None = Header(default=None),
) -> list[SyncHistoryEntrySchema]:
    verify_api_key(x_api_key, x_merchant_id, merchant_id, require_merchant_header=True)
    return get_ops_store().get_history(merchant_id=merchant_id, limit=limit)
