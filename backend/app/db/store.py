from __future__ import annotations

import json
import sqlite3
from abc import ABC, abstractmethod
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from app.schemas.sync import (
    AnalyticsSummary,
    ResolveConflictRequest,
    SyncConflict,
    SyncPullResponse,
    SyncPushRequest,
    SyncPushResponse,
    TransactionPayload,
)


class SyncStore(ABC):
    """Platform-independent backend persistence interface for sync operations."""

    @abstractmethod
    def push_transactions(self, request: SyncPushRequest) -> SyncPushResponse:
        raise NotImplementedError

    @abstractmethod
    def pull_transactions(self, merchant_id: str, since: datetime | None = None) -> SyncPullResponse:
        raise NotImplementedError

    @abstractmethod
    def resolve_conflict(self, request: ResolveConflictRequest) -> TransactionPayload | None:
        raise NotImplementedError

    @abstractmethod
    def get_analytics(self, merchant_id: str) -> AnalyticsSummary:
        raise NotImplementedError


class SQLiteSyncStore(SyncStore):
    """SQLite-backed sync store for local development and automated testing."""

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
                CREATE TABLE IF NOT EXISTS transactions (
                    merchant_id TEXT NOT NULL,
                    client_tx_id TEXT NOT NULL,
                    customer_name TEXT NOT NULL,
                    tx_type TEXT NOT NULL,
                    amount REAL NOT NULL,
                    payment_method TEXT NOT NULL,
                    notes TEXT NOT NULL,
                    version INTEGER NOT NULL,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL,
                    deleted_at TEXT NULL,
                    PRIMARY KEY (merchant_id, client_tx_id)
                );
                CREATE TABLE IF NOT EXISTS sync_audit_logs (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    merchant_id TEXT NOT NULL,
                    client_tx_id TEXT NOT NULL,
                    action TEXT NOT NULL,
                    status TEXT NOT NULL,
                    details TEXT,
                    created_at TEXT NOT NULL
                );
                """
            )

    @staticmethod
    def _row_to_payload(row: sqlite3.Row) -> TransactionPayload:
        return TransactionPayload(
            client_tx_id=row["client_tx_id"],
            merchant_id=row["merchant_id"],
            customer_name=row["customer_name"],
            tx_type=row["tx_type"],
            amount=float(row["amount"]),
            payment_method=row["payment_method"],
            notes=row["notes"],
            version=int(row["version"]),
            base_version=int(row["version"]),
            created_at=datetime.fromisoformat(row["created_at"]),
            updated_at=datetime.fromisoformat(row["updated_at"]),
            deleted_at=datetime.fromisoformat(row["deleted_at"]) if row["deleted_at"] else None,
        )

    def _log_audit(
        self,
        conn: sqlite3.Connection,
        merchant_id: str,
        client_tx_id: str,
        action: str,
        status: str,
        details: dict[str, Any] | None = None,
    ) -> None:
        conn.execute(
            """
            INSERT INTO sync_audit_logs (merchant_id, client_tx_id, action, status, details, created_at)
            VALUES (?, ?, ?, ?, ?, ?)
            """,
            (
                merchant_id,
                client_tx_id,
                action,
                status,
                json.dumps(details) if details else None,
                datetime.now(timezone.utc).isoformat(),
            ),
        )

    def push_transactions(self, request: SyncPushRequest) -> SyncPushResponse:
        accepted_ids: list[str] = []
        duplicate_ids: list[str] = []
        conflicts: list[SyncConflict] = []
        now = datetime.now(timezone.utc)

        with self._connect() as conn:
            for tx in request.transactions:
                existing = conn.execute(
                    "SELECT * FROM transactions WHERE merchant_id = ? AND client_tx_id = ?",
                    (request.merchant_id, tx.client_tx_id),
                ).fetchone()

                if existing is None:
                    conn.execute(
                        """
                        INSERT INTO transactions (
                            merchant_id, client_tx_id, customer_name, tx_type, amount,
                            payment_method, notes, version, created_at, updated_at, deleted_at
                        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                        (
                            request.merchant_id,
                            tx.client_tx_id,
                            tx.customer_name,
                            tx.tx_type,
                            tx.amount,
                            tx.payment_method,
                            tx.notes,
                            tx.version,
                            tx.created_at.isoformat(),
                            now.isoformat(),
                            tx.deleted_at.isoformat() if tx.deleted_at else None,
                        ),
                    )
                    accepted_ids.append(tx.client_tx_id)
                    self._log_audit(conn, request.merchant_id, tx.client_tx_id, "insert", "accepted")
                    continue

                server_record = self._row_to_payload(existing)

                # Idempotent retry of the exact same version and payload
                if (
                    tx.base_version == 0
                    and server_record.version == tx.version
                    and server_record.amount == tx.amount
                    and server_record.tx_type == tx.tx_type
                    and server_record.customer_name == tx.customer_name
                    and server_record.notes == tx.notes
                ):
                    duplicate_ids.append(tx.client_tx_id)
                    self._log_audit(conn, request.merchant_id, tx.client_tx_id, "retry", "duplicate_ignored")
                    continue

                # Optimistic concurrency check for updates
                if tx.base_version != server_record.version:
                    conflicts.append(
                        SyncConflict(
                            client_tx_id=tx.client_tx_id,
                            reason=(
                                f"Version mismatch: client base_version={tx.base_version}, "
                                f"server version={server_record.version}"
                            ),
                            client_record=tx,
                            server_record=server_record,
                        )
                    )
                    self._log_audit(
                        conn,
                        request.merchant_id,
                        tx.client_tx_id,
                        "update",
                        "conflict",
                        {"base_version": tx.base_version, "server_version": server_record.version},
                    )
                    continue

                next_version = server_record.version + 1
                conn.execute(
                    """
                    UPDATE transactions
                    SET customer_name = ?, tx_type = ?, amount = ?, payment_method = ?,
                        notes = ?, version = ?, updated_at = ?, deleted_at = ?
                    WHERE merchant_id = ? AND client_tx_id = ?
                    """,
                    (
                        tx.customer_name,
                        tx.tx_type,
                        tx.amount,
                        tx.payment_method,
                        tx.notes,
                        next_version,
                        now.isoformat(),
                        tx.deleted_at.isoformat() if tx.deleted_at else None,
                        request.merchant_id,
                        tx.client_tx_id,
                    ),
                )
                accepted_ids.append(tx.client_tx_id)
                self._log_audit(conn, request.merchant_id, tx.client_tx_id, "update", "accepted")

        return SyncPushResponse(
            accepted_ids=accepted_ids,
            duplicate_ids=duplicate_ids,
            conflicts=conflicts,
            server_time=now,
        )

    def pull_transactions(self, merchant_id: str, since: datetime | None = None) -> SyncPullResponse:
        now = datetime.now(timezone.utc)
        with self._connect() as conn:
            if since is not None:
                rows = conn.execute(
                    """
                    SELECT * FROM transactions
                    WHERE merchant_id = ? AND updated_at > ?
                    ORDER BY updated_at ASC
                    """,
                    (merchant_id, since.isoformat()),
                ).fetchall()
            else:
                rows = conn.execute(
                    """
                    SELECT * FROM transactions
                    WHERE merchant_id = ?
                    ORDER BY updated_at DESC
                    """,
                    (merchant_id,),
                ).fetchall()

        return SyncPullResponse(
            transactions=[self._row_to_payload(r) for r in rows],
            server_time=now,
        )

    def resolve_conflict(self, request: ResolveConflictRequest) -> TransactionPayload | None:
        now = datetime.now(timezone.utc)
        with self._connect() as conn:
            existing = conn.execute(
                "SELECT * FROM transactions WHERE merchant_id = ? AND client_tx_id = ?",
                (request.merchant_id, request.client_tx_id),
            ).fetchone()
            if existing is None:
                return None

            server_record = self._row_to_payload(existing)
            if request.strategy == "keep_server" or request.client_record is None:
                self._log_audit(conn, request.merchant_id, request.client_tx_id, "resolve", "keep_server")
                return server_record

            next_version = server_record.version + 1
            client_tx = request.client_record
            conn.execute(
                """
                UPDATE transactions
                SET customer_name = ?, tx_type = ?, amount = ?, payment_method = ?,
                    notes = ?, version = ?, updated_at = ?, deleted_at = ?
                WHERE merchant_id = ? AND client_tx_id = ?
                """,
                (
                    client_tx.customer_name,
                    client_tx.tx_type,
                    client_tx.amount,
                    client_tx.payment_method,
                    client_tx.notes,
                    next_version,
                    now.isoformat(),
                    client_tx.deleted_at.isoformat() if client_tx.deleted_at else None,
                    request.merchant_id,
                    request.client_tx_id,
                ),
            )
            self._log_audit(conn, request.merchant_id, request.client_tx_id, "resolve", "keep_client")
            updated = conn.execute(
                "SELECT * FROM transactions WHERE merchant_id = ? AND client_tx_id = ?",
                (request.merchant_id, request.client_tx_id),
            ).fetchone()
            return self._row_to_payload(updated)

    def get_analytics(self, merchant_id: str) -> AnalyticsSummary:
        with self._connect() as conn:
            rows = conn.execute(
                "SELECT tx_type, amount FROM transactions WHERE merchant_id = ? AND deleted_at IS NULL",
                (merchant_id,),
            ).fetchall()

        sales = sum(float(r["amount"]) for r in rows if r["tx_type"] == "sale")
        expenses = sum(float(r["amount"]) for r in rows if r["tx_type"] == "expense")
        credit_given = sum(float(r["amount"]) for r in rows if r["tx_type"] == "credit_given")
        credit_received = sum(float(r["amount"]) for r in rows if r["tx_type"] == "credit_received")

        return AnalyticsSummary(
            merchant_id=merchant_id,
            total_sales=round(sales, 2),
            total_expenses=round(expenses, 2),
            net_cashflow=round(sales - expenses, 2),
            credit_outstanding=round(max(0.0, credit_given - credit_received), 2),
            transaction_count=len(rows),
        )


class PostgresSyncStore(SyncStore):
    """Supabase PostgreSQL-backed sync store using psycopg."""

    def __init__(self, database_url: str) -> None:
        self.database_url = database_url

    def _connect(self):
        import psycopg
        from psycopg.rows import dict_row

        return psycopg.connect(self.database_url, row_factory=dict_row)

    @staticmethod
    def _row_to_payload(row: dict[str, Any]) -> TransactionPayload:
        return TransactionPayload(
            client_tx_id=row["client_tx_id"],
            merchant_id=str(row["merchant_id"]),
            customer_name=row["customer_name"],
            tx_type=row["tx_type"],
            amount=float(row["amount"]),
            payment_method=row["payment_method"],
            notes=row["notes"] or "",
            version=int(row["version"]),
            base_version=int(row["version"]),
            created_at=row["created_at"],
            updated_at=row["updated_at"],
            deleted_at=row["deleted_at"],
        )

    def push_transactions(self, request: SyncPushRequest) -> SyncPushResponse:
        accepted_ids: list[str] = []
        duplicate_ids: list[str] = []
        conflicts: list[SyncConflict] = []
        now = datetime.now(timezone.utc)

        with self._connect() as conn:
            with conn.cursor() as cur:
                for tx in request.transactions:
                    cur.execute(
                        "SELECT * FROM transactions WHERE merchant_id = %s AND client_tx_id = %s",
                        (request.merchant_id, tx.client_tx_id),
                    )
                    existing = cur.fetchone()

                    if existing is None:
                        cur.execute(
                            """
                            INSERT INTO transactions (
                                merchant_id, client_tx_id, customer_name, tx_type, amount,
                                payment_method, notes, version, created_at, updated_at, deleted_at
                            ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
                            ON CONFLICT (merchant_id, client_tx_id) DO NOTHING
                            """,
                            (
                                request.merchant_id,
                                tx.client_tx_id,
                                tx.customer_name,
                                tx.tx_type,
                                tx.amount,
                                tx.payment_method,
                                tx.notes,
                                tx.version,
                                tx.created_at,
                                now,
                                tx.deleted_at,
                            ),
                        )
                        accepted_ids.append(tx.client_tx_id)
                        continue

                    server_record = self._row_to_payload(existing)
                    if (
                        tx.base_version == 0
                        and server_record.version == tx.version
                        and server_record.amount == tx.amount
                        and server_record.tx_type == tx.tx_type
                    ):
                        duplicate_ids.append(tx.client_tx_id)
                        continue

                    if tx.base_version != server_record.version:
                        conflicts.append(
                            SyncConflict(
                                client_tx_id=tx.client_tx_id,
                                reason=(
                                    f"Version mismatch: client base_version={tx.base_version}, "
                                    f"server version={server_record.version}"
                                ),
                                client_record=tx,
                                server_record=server_record,
                            )
                        )
                        continue

                    cur.execute(
                        """
                        UPDATE transactions
                        SET customer_name = %s, tx_type = %s, amount = %s, payment_method = %s,
                            notes = %s, version = version + 1, updated_at = %s, deleted_at = %s
                        WHERE merchant_id = %s AND client_tx_id = %s AND version = %s
                        """,
                        (
                            tx.customer_name,
                            tx.tx_type,
                            tx.amount,
                            tx.payment_method,
                            tx.notes,
                            now,
                            tx.deleted_at,
                            request.merchant_id,
                            tx.client_tx_id,
                            tx.base_version,
                        ),
                    )
                    accepted_ids.append(tx.client_tx_id)
            conn.commit()

        return SyncPushResponse(
            accepted_ids=accepted_ids,
            duplicate_ids=duplicate_ids,
            conflicts=conflicts,
            server_time=now,
        )

    def pull_transactions(self, merchant_id: str, since: datetime | None = None) -> SyncPullResponse:
        now = datetime.now(timezone.utc)
        with self._connect() as conn:
            with conn.cursor() as cur:
                if since is not None:
                    cur.execute(
                        """
                        SELECT * FROM transactions
                        WHERE merchant_id = %s AND updated_at > %s
                        ORDER BY updated_at ASC
                        """,
                        (merchant_id, since),
                    )
                else:
                    cur.execute(
                        """
                        SELECT * FROM transactions
                        WHERE merchant_id = %s
                        ORDER BY updated_at DESC
                        """,
                        (merchant_id,),
                    )
                rows = cur.fetchall()

        return SyncPullResponse(
            transactions=[self._row_to_payload(r) for r in rows],
            server_time=now,
        )

    def resolve_conflict(self, request: ResolveConflictRequest) -> TransactionPayload | None:
        now = datetime.now(timezone.utc)
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT * FROM transactions WHERE merchant_id = %s AND client_tx_id = %s",
                    (request.merchant_id, request.client_tx_id),
                )
                existing = cur.fetchone()
                if existing is None:
                    return None
                if request.strategy == "keep_server" or request.client_record is None:
                    return self._row_to_payload(existing)

                tx = request.client_record
                cur.execute(
                    """
                    UPDATE transactions
                    SET customer_name = %s, tx_type = %s, amount = %s, payment_method = %s,
                        notes = %s, version = version + 1, updated_at = %s, deleted_at = %s
                    WHERE merchant_id = %s AND client_tx_id = %s
                    RETURNING *
                    """,
                    (
                        tx.customer_name,
                        tx.tx_type,
                        tx.amount,
                        tx.payment_method,
                        tx.notes,
                        now,
                        tx.deleted_at,
                        request.merchant_id,
                        request.client_tx_id,
                    ),
                )
                updated = cur.fetchone()
            conn.commit()
        return self._row_to_payload(updated) if updated else None

    def get_analytics(self, merchant_id: str) -> AnalyticsSummary:
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT tx_type, amount FROM transactions WHERE merchant_id = %s AND deleted_at IS NULL",
                    (merchant_id,),
                )
                rows = cur.fetchall()

        sales = sum(float(r["amount"]) for r in rows if r["tx_type"] == "sale")
        expenses = sum(float(r["amount"]) for r in rows if r["tx_type"] == "expense")
        credit_given = sum(float(r["amount"]) for r in rows if r["tx_type"] == "credit_given")
        credit_received = sum(float(r["amount"]) for r in rows if r["tx_type"] == "credit_received")

        return AnalyticsSummary(
            merchant_id=merchant_id,
            total_sales=round(sales, 2),
            total_expenses=round(expenses, 2),
            net_cashflow=round(sales - expenses, 2),
            credit_outstanding=round(max(0.0, credit_given - credit_received), 2),
            transaction_count=len(rows),
        )

