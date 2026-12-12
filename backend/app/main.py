from datetime import datetime
from fastapi import FastAPI, Header, HTTPException, Query
from fastapi.middleware.cors import CORSMiddleware

from app.core.config import get_settings
from app.db.store import PostgresSyncStore, SQLiteSyncStore, SyncStore
from app.schemas.sync import (
    AnalyticsSummary,
    ResolveConflictRequest,
    SyncPullResponse,
    SyncPushRequest,
    SyncPushResponse,
    TransactionPayload,
)

settings = get_settings()

app = FastAPI(
    title=settings.app_name,
    description=f"{settings.app_tagline} Offline-first merchant sync backend.",
    version="1.0.0",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.allowed_origins,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


def get_store() -> SyncStore:
    if settings.database_url:
        return PostgresSyncStore(settings.database_url)
    return SQLiteSyncStore(settings.local_db_path)


def verify_api_key(x_api_key: str | None) -> None:
    if settings.api_key and x_api_key != settings.api_key:
        raise HTTPException(status_code=401, detail="Invalid or missing API key")


@app.get("/health")
def health_check() -> dict[str, str]:
    return {
        "status": "ok",
        "app": "Vya.pora",
        "tagline": settings.app_tagline,
        "storage": "supabase_postgres" if settings.database_url else "local_sqlite",
    }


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

