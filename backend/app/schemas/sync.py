from datetime import datetime
from typing import Literal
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

