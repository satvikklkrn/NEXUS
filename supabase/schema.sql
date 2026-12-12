-- Vya.pora — Sync it, Trust it....
-- Supabase PostgreSQL Schema for Offline-First Merchant Management

CREATE EXTENSION IF NOT EXISTS "pgcrypto";

CREATE TABLE IF NOT EXISTS merchants (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name TEXT NOT NULL,
    phone TEXT,
    upi_id TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS transactions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    merchant_id UUID NOT NULL,
    client_tx_id TEXT NOT NULL,
    customer_name TEXT NOT NULL DEFAULT 'Walk-in Customer',
    tx_type TEXT NOT NULL CHECK (tx_type IN ('sale', 'expense', 'credit_given', 'credit_received')),
    amount NUMERIC(12, 2) NOT NULL CHECK (amount >= 0),
    payment_method TEXT NOT NULL DEFAULT 'cash',
    notes TEXT DEFAULT '',
    version INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    deleted_at TIMESTAMPTZ NULL,
    CONSTRAINT uq_merchant_client_tx UNIQUE (merchant_id, client_tx_id)
);

CREATE INDEX IF NOT EXISTS idx_transactions_merchant_updated
    ON transactions (merchant_id, updated_at);

CREATE TABLE IF NOT EXISTS inventory_items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    merchant_id UUID NOT NULL,
    client_item_id TEXT NOT NULL,
    name TEXT NOT NULL,
    sku TEXT DEFAULT '',
    stock_qty INTEGER NOT NULL DEFAULT 0,
    unit_price NUMERIC(12, 2) NOT NULL DEFAULT 0,
    low_stock_threshold INTEGER NOT NULL DEFAULT 5,
    version INTEGER NOT NULL DEFAULT 1,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    deleted_at TIMESTAMPTZ NULL,
    CONSTRAINT uq_merchant_client_item UNIQUE (merchant_id, client_item_id)
);

CREATE TABLE IF NOT EXISTS sync_audit_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    merchant_id UUID NOT NULL,
    client_tx_id TEXT NOT NULL,
    action TEXT NOT NULL,
    status TEXT NOT NULL,
    conflict_details JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

