-- Vya.pora — Sync it, Trust it....
-- Phase 05 Supabase PostgreSQL Cloud Schema with Idempotency & RLS

CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- 1. Users and Merchant Accounts
CREATE TABLE IF NOT EXISTS merchants (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    owner_user_id UUID NOT NULL,
    name TEXT NOT NULL,
    phone TEXT,
    upi_id TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 2. Customers
CREATE TABLE IF NOT EXISTS customers (
    id UUID PRIMARY KEY,
    merchant_id UUID NOT NULL REFERENCES merchants(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    phone TEXT NOT NULL,
    address TEXT NOT NULL DEFAULT '',
    total_credit NUMERIC(12, 2) NOT NULL DEFAULT 0,
    total_paid NUMERIC(12, 2) NOT NULL DEFAULT 0,
    outstanding_balance NUMERIC(12, 2) NOT NULL DEFAULT 0,
    notes TEXT NOT NULL DEFAULT '',
    version INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_customer_merchant_phone UNIQUE (merchant_id, phone)
);

CREATE INDEX IF NOT EXISTS idx_customers_merchant_updated
    ON customers (merchant_id, updated_at);

-- 3. Products (Inventory)
CREATE TABLE IF NOT EXISTS products (
    id UUID PRIMARY KEY,
    merchant_id UUID NOT NULL REFERENCES merchants(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    sku TEXT NOT NULL,
    category TEXT NOT NULL DEFAULT 'General',
    selling_price NUMERIC(12, 2) NOT NULL CHECK (selling_price > 0),
    purchase_price NUMERIC(12, 2) NULL,
    current_stock INTEGER NOT NULL DEFAULT 0 CHECK (current_stock >= 0),
    low_stock_threshold INTEGER NOT NULL DEFAULT 5,
    unit TEXT NOT NULL DEFAULT 'unit',
    version INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_product_merchant_sku UNIQUE (merchant_id, sku)
);

CREATE INDEX IF NOT EXISTS idx_products_merchant_updated
    ON products (merchant_id, updated_at);

-- 4. Sales (Immutable financial records)
CREATE TABLE IF NOT EXISTS sales (
    id UUID PRIMARY KEY,
    merchant_id UUID NOT NULL REFERENCES merchants(id) ON DELETE CASCADE,
    operation_id TEXT NOT NULL,
    customer_id UUID NULL REFERENCES customers(id),
    tx_type TEXT NOT NULL CHECK (tx_type IN ('cash_sale', 'credit_sale', 'reversal')),
    item_details TEXT NOT NULL DEFAULT '',
    total_amount NUMERIC(12, 2) NOT NULL CHECK (total_amount >= 0),
    payment_amount NUMERIC(12, 2) NOT NULL CHECK (payment_amount >= 0),
    payment_method TEXT NOT NULL DEFAULT 'cash',
    notes TEXT NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_sales_merchant_op UNIQUE (merchant_id, operation_id)
);

-- 5. Payments (Immutable financial records)
CREATE TABLE IF NOT EXISTS payments (
    id UUID PRIMARY KEY,
    merchant_id UUID NOT NULL REFERENCES merchants(id) ON DELETE CASCADE,
    operation_id TEXT NOT NULL,
    customer_id UUID NOT NULL REFERENCES customers(id),
    amount NUMERIC(12, 2) NOT NULL CHECK (amount > 0),
    payment_method TEXT NOT NULL DEFAULT 'cash',
    notes TEXT NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_payments_merchant_op UNIQUE (merchant_id, operation_id)
);

-- 6. Stock Movements (Applied exactly once per operation_id)
CREATE TABLE IF NOT EXISTS stock_movements (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    merchant_id UUID NOT NULL REFERENCES merchants(id) ON DELETE CASCADE,
    operation_id TEXT NOT NULL,
    product_id UUID NOT NULL REFERENCES products(id),
    delta_qty INTEGER NOT NULL,
    reason TEXT NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_stock_merchant_op UNIQUE (merchant_id, operation_id)
);

-- 7. Transaction History (Audit trail)
CREATE TABLE IF NOT EXISTS transaction_history (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    merchant_id UUID NOT NULL REFERENCES merchants(id) ON DELETE CASCADE,
    related_transaction_id TEXT NOT NULL,
    action_type TEXT NOT NULL,
    previous_value TEXT NOT NULL DEFAULT '',
    new_value TEXT NOT NULL DEFAULT '',
    related_entity_id TEXT NOT NULL DEFAULT '',
    description TEXT NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 8. Sync Operations (Idempotency registry)
CREATE TABLE IF NOT EXISTS sync_operations (
    operation_id TEXT NOT NULL,
    merchant_id UUID NOT NULL REFERENCES merchants(id) ON DELETE CASCADE,
    entity_id TEXT NOT NULL,
    entity_type TEXT NOT NULL,
    operation_type TEXT NOT NULL,
    device_id TEXT NOT NULL,
    user_id TEXT NOT NULL,
    client_timestamp TIMESTAMPTZ NOT NULL,
    local_sequence BIGINT NOT NULL,
    payload JSONB NOT NULL,
    server_ack_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (merchant_id, operation_id)
);

-- 9. Sync Acknowledgements
CREATE TABLE IF NOT EXISTS sync_acknowledgements (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    merchant_id UUID NOT NULL REFERENCES merchants(id) ON DELETE CASCADE,
    operation_id TEXT NOT NULL,
    status TEXT NOT NULL,
    server_version INTEGER NULL,
    detail TEXT NOT NULL DEFAULT '',
    server_ack_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_ack_merchant_op UNIQUE (merchant_id, operation_id)
);

-- 10. Conflict Records
CREATE TABLE IF NOT EXISTS conflict_records (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    merchant_id UUID NOT NULL REFERENCES merchants(id) ON DELETE CASCADE,
    entity_id TEXT NOT NULL,
    entity_type TEXT NOT NULL,
    conflicting_field TEXT NOT NULL,
    local_version INTEGER NOT NULL,
    server_version INTEGER NOT NULL,
    device_id TEXT NOT NULL,
    local_payload JSONB NOT NULL,
    server_payload JSONB NOT NULL,
    resolution_status TEXT NOT NULL DEFAULT 'unresolved',
    resolution_details TEXT NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    resolved_at TIMESTAMPTZ NULL
);

CREATE INDEX IF NOT EXISTS idx_conflicts_merchant_status
    ON conflict_records (merchant_id, resolution_status);

-- Legacy compatibility table for Phase 1 /api/v1/sync/push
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

-- Row Level Security (Account-level isolation)
ALTER TABLE merchants ENABLE ROW LEVEL SECURITY;
ALTER TABLE customers ENABLE ROW LEVEL SECURITY;
ALTER TABLE products ENABLE ROW LEVEL SECURITY;
ALTER TABLE sales ENABLE ROW LEVEL SECURITY;
ALTER TABLE payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE stock_movements ENABLE ROW LEVEL SECURITY;
ALTER TABLE transaction_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE sync_operations ENABLE ROW LEVEL SECURITY;
ALTER TABLE sync_acknowledgements ENABLE ROW LEVEL SECURITY;
ALTER TABLE conflict_records ENABLE ROW LEVEL SECURITY;

CREATE POLICY merchant_owner_policy ON merchants
    USING (owner_user_id = auth.uid())
    WITH CHECK (owner_user_id = auth.uid());

CREATE POLICY customers_merchant_isolation ON customers
    USING (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()))
    WITH CHECK (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()));

CREATE POLICY products_merchant_isolation ON products
    USING (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()))
    WITH CHECK (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()));

CREATE POLICY sales_merchant_isolation ON sales
    USING (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()))
    WITH CHECK (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()));

CREATE POLICY payments_merchant_isolation ON payments
    USING (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()))
    WITH CHECK (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()));

CREATE POLICY stock_movements_merchant_isolation ON stock_movements
    USING (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()))
    WITH CHECK (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()));

CREATE POLICY history_merchant_isolation ON transaction_history
    USING (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()))
    WITH CHECK (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()));

CREATE POLICY sync_ops_merchant_isolation ON sync_operations
    USING (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()))
    WITH CHECK (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()));

CREATE POLICY sync_acks_merchant_isolation ON sync_acknowledgements
    USING (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()))
    WITH CHECK (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()));

CREATE POLICY conflicts_merchant_isolation ON conflict_records
    USING (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()))
    WITH CHECK (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()));

-- Phase 5 Complete Offline Data Sync Extensions
ALTER TABLE customers ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMPTZ NULL;
ALTER TABLE products ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMPTZ NULL;

CREATE TABLE IF NOT EXISTS suppliers (
    id TEXT PRIMARY KEY,
    merchant_id UUID NOT NULL REFERENCES merchants(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    phone TEXT NOT NULL,
    address TEXT NOT NULL DEFAULT '',
    total_purchases NUMERIC(14, 2) NOT NULL DEFAULT 0,
    total_paid NUMERIC(14, 2) NOT NULL DEFAULT 0,
    payable_balance NUMERIC(14, 2) NOT NULL DEFAULT 0,
    notes TEXT NOT NULL DEFAULT '',
    version INTEGER NOT NULL DEFAULT 1,
    deleted_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS supplier_transactions (
    id TEXT PRIMARY KEY,
    merchant_id UUID NOT NULL REFERENCES merchants(id) ON DELETE CASCADE,
    operation_id TEXT NOT NULL,
    supplier_id TEXT NOT NULL,
    supplier_name TEXT NOT NULL DEFAULT '',
    tx_type TEXT NOT NULL CHECK (tx_type IN ('purchase', 'payment')),
    amount NUMERIC(14, 2) NOT NULL CHECK (amount > 0),
    payment_method TEXT NOT NULL,
    notes TEXT NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_supplier_tx_op UNIQUE (merchant_id, operation_id)
);

CREATE TABLE IF NOT EXISTS team_members (
    id TEXT PRIMARY KEY,
    merchant_id UUID NOT NULL REFERENCES merchants(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    phone TEXT NOT NULL,
    role TEXT NOT NULL,
    relationship TEXT NOT NULL DEFAULT '',
    status TEXT NOT NULL DEFAULT 'active',
    device_name TEXT NOT NULL DEFAULT 'Authorized Device',
    can_manage_finance BOOLEAN NOT NULL DEFAULT FALSE,
    can_manage_settings BOOLEAN NOT NULL DEFAULT FALSE,
    last_sync_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    version INTEGER NOT NULL DEFAULT 1,
    deleted_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS merchant_settings (
    merchant_id UUID PRIMARY KEY REFERENCES merchants(id) ON DELETE CASCADE,
    settings_json JSONB NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE suppliers ENABLE ROW LEVEL SECURITY;
ALTER TABLE supplier_transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE team_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE merchant_settings ENABLE ROW LEVEL SECURITY;

CREATE POLICY suppliers_merchant_isolation ON suppliers
    USING (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()))
    WITH CHECK (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()));

CREATE POLICY supplier_tx_merchant_isolation ON supplier_transactions
    USING (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()))
    WITH CHECK (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()));

CREATE POLICY team_members_merchant_isolation ON team_members
    USING (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()))
    WITH CHECK (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()));

CREATE POLICY merchant_settings_isolation ON merchant_settings
    USING (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()))
    WITH CHECK (merchant_id IN (SELECT id FROM merchants WHERE owner_user_id = auth.uid()));
