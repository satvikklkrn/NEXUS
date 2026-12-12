from datetime import datetime
from typing import Any, Literal
from pydantic import BaseModel, Field


TxType = Literal["sale", "expense", "credit_given", "credit_received"]
ResolutionStrategy = Literal["keep_server", "keep_client"]


class TransactionPayload(BaseModel):
    client_tx_id: str = Field(min_length=1, max_length=128)
    merchant_id: str = Field(min_length=1, max_length=128)
    customer_name: str = Field(default="Walk-in Customer", max_length=120)
    tx_type: TxType
    amount: float = Field(ge=0)
    payment_method: str = Field(default="cash", max_length=40)
    notes: str = Field(default="", max_length=500)
    version: int = Field(default=1, ge=1)
    base_version: int = Field(default=0, ge=0)
    created_at: datetime
    updated_at: datetime
    deleted_at: datetime | None = None


class SyncPushRequest(BaseModel):
    merchant_id: str = Field(min_length=1, max_length=128)
    transactions: list[TransactionPayload] = Field(default_factory=list)


class SyncConflict(BaseModel):
    client_tx_id: str
    reason: str
    client_record: TransactionPayload
    server_record: TransactionPayload


class SyncPushResponse(BaseModel):
    accepted_ids: list[str]
    duplicate_ids: list[str]
    conflicts: list[SyncConflict]
    server_time: datetime


class SyncPullResponse(BaseModel):
    transactions: list[TransactionPayload]
    server_time: datetime


class ResolveConflictRequest(BaseModel):
    merchant_id: str = Field(min_length=1, max_length=128)
    client_tx_id: str = Field(min_length=1, max_length=128)
    strategy: ResolutionStrategy
    client_record: TransactionPayload | None = None


class AnalyticsSummary(BaseModel):
    merchant_id: str
    total_sales: float
    total_expenses: float
    net_cashflow: float
    credit_outstanding: float
    transaction_count: int


# --- Phase 05 Operation-Based Outbox Sync Schemas ---

EntityType = Literal[
    "customer",
    "product",
    "sale",
    "payment",
    "stock_movement",
    "reversal",
    "supplier",
    "supplier_transaction",
    "team_member",
    "merchant_settings",
]
OperationType = Literal[
    "customer_create",
    "customer_update",
    "customer_delete",
    "product_create",
    "product_update",
    "product_delete",
    "credit_sale",
    "cash_sale",
    "payment",
    "stock_addition",
    "stock_reduction",
    "stock_adjustment",
    "reversal",
    "supplier_create",
    "supplier_update",
    "supplier_delete",
    "supplier_purchase",
    "supplier_payment",
    "team_create",
    "team_update",
    "team_delete",
    "settings_update",
]


class OutboxOperationPayload(BaseModel):
    operation_id: str = Field(min_length=1, max_length=128)
    entity_id: str = Field(min_length=1, max_length=128)
    entity_type: EntityType
    operation_type: OperationType
    device_id: str = Field(min_length=1, max_length=128)
    user_id: str = Field(min_length=1, max_length=128)
    client_timestamp: datetime
    local_sequence: int = Field(ge=1)
    payload: dict[str, Any] = Field(default_factory=dict)


class OperationBatchRequest(BaseModel):
    merchant_id: str = Field(min_length=1, max_length=128)
    operations: list[OutboxOperationPayload] = Field(default_factory=list)


class OperationAck(BaseModel):
    operation_id: str
    entity_id: str
    status: Literal["accepted", "duplicate", "rejected", "conflict"]
    server_version: int | None = None
    server_ack_at: datetime
    detail: str = ""
    conflict_id: str | None = None


class OperationBatchResponse(BaseModel):
    acknowledgements: list[OperationAck]
    server_time: datetime


class EntityConflictRecordSchema(BaseModel):
    id: str
    merchant_id: str
    entity_id: str
    entity_type: str
    conflicting_field: str
    local_version: int
    server_version: int
    device_id: str
    local_payload: dict[str, Any]
    server_payload: dict[str, Any]
    resolution_status: Literal["unresolved", "resolved"]
    resolution_details: str = ""
    created_at: datetime
    resolved_at: datetime | None = None


class ResolveEntityConflictRequest(BaseModel):
    merchant_id: str = Field(min_length=1, max_length=128)
    conflict_id: str = Field(min_length=1, max_length=128)
    strategy: ResolutionStrategy
    resolved_by: str = Field(default="merchant", max_length=128)


class RemoteChangesResponse(BaseModel):
    customers: list[dict[str, Any]]
    products: list[dict[str, Any]]
    sales: list[dict[str, Any]]
    payments: list[dict[str, Any]]
    stock_movements: list[dict[str, Any]]
    suppliers: list[dict[str, Any]] = Field(default_factory=list)
    supplier_transactions: list[dict[str, Any]] = Field(default_factory=list)
    team_members: list[dict[str, Any]] = Field(default_factory=list)
    merchant_settings: dict[str, Any] | None = None
    server_time: datetime
    next_cursor: str | None = None


class SyncStatusResponse(BaseModel):
    merchant_id: str
    processed_operations: int
    unresolved_conflicts: int
    last_server_ack_at: datetime | None = None


class SyncHistoryEntrySchema(BaseModel):
    operation_id: str
    entity_id: str
    entity_type: str
    operation_type: str
    device_id: str
    status: str
    detail: str
    server_ack_at: datetime
