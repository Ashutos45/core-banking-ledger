-- schema_setup.sql

-- 1. Create ENUM types
-- We use robust, lowercase enum values for consistency.
CREATE TYPE transaction_type AS ENUM ('DEPOSIT', 'WITHDRAWAL', 'INTEREST');
CREATE TYPE account_status AS ENUM ('active', 'suspended', 'closed');

-- 2. Create tables
CREATE TABLE users (
    -- gen_random_uuid() is native in PG13+ and production-safe
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    first_name VARCHAR(100) NOT NULL,
    last_name VARCHAR(100) NOT NULL,
    email VARCHAR(255) NOT NULL UNIQUE,
    created_at TIMESTAMP(6) WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at TIMESTAMP(6) WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP NOT NULL
);

CREATE TABLE accounts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    -- Restrict deletion of users to prevent orphaned ledger accounts
    user_id UUID NOT NULL REFERENCES users(id) ON UPDATE CASCADE ON DELETE RESTRICT,
    account_number VARCHAR(20) NOT NULL UNIQUE,
    status account_status NOT NULL DEFAULT 'active',
    -- NUMERIC(15,2) enforces financial precision safely
    balance NUMERIC(15,2) NOT NULL DEFAULT 0.00,
    allow_overdraft BOOLEAN NOT NULL DEFAULT false,
    created_at TIMESTAMP(6) WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at TIMESTAMP(6) WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP NOT NULL,
    
    -- 3. Add CHECK constraints: balance cannot go below 0 unless allow_overdraft=true
    CONSTRAINT check_balance_overdraft CHECK (
        balance >= 0 OR allow_overdraft = true
    )
);

-- Note: In PostgreSQL, to partition a table by a column, that column must be part of the primary key.
CREATE TABLE transactions (
    id UUID DEFAULT gen_random_uuid(),
    account_id UUID NOT NULL,
    type transaction_type NOT NULL,
    -- Amount MUST be strictly positive for all transaction types
    amount NUMERIC(15,2) NOT NULL,
    reference_id VARCHAR(100) NOT NULL,
    created_at TIMESTAMP(6) WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP NOT NULL,
    
    PRIMARY KEY (id, created_at),
    CONSTRAINT fk_account FOREIGN KEY (account_id) REFERENCES accounts(id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT check_positive_amount CHECK (amount > 0)
) PARTITION BY RANGE (created_at);

-- 4. Implement monthly partitioning (IF NOT EXISTS for idempotency)
CREATE TABLE IF NOT EXISTS transactions_y2026m05 PARTITION OF transactions
    FOR VALUES FROM ('2026-05-01 00:00:00+00') TO ('2026-06-01 00:00:00+00');

CREATE TABLE IF NOT EXISTS transactions_y2026m06 PARTITION OF transactions
    FOR VALUES FROM ('2026-06-01 00:00:00+00') TO ('2026-07-01 00:00:00+00');

-- 5. Make transactions table append-only to guarantee ledger immutability
CREATE OR REPLACE FUNCTION prevent_update_delete_transactions()
RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'Immutable Ledger Exception: UPDATE and DELETE operations on transactions are strictly prohibited.';
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER prevent_update_delete_transactions_trigger
BEFORE UPDATE OR DELETE ON transactions
FOR EACH ROW
EXECUTE FUNCTION prevent_update_delete_transactions();

-- 6. Create account_audit_log table
CREATE TABLE account_audit_log (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    account_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    old_status account_status,
    new_status account_status,
    changed_by_user VARCHAR(100) NOT NULL,
    changed_at TIMESTAMP(6) WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP NOT NULL
);

-- 7. Create trigger for account status changes
CREATE OR REPLACE FUNCTION log_account_status_change()
RETURNS TRIGGER AS $$
BEGIN
    IF OLD.status IS DISTINCT FROM NEW.status THEN
        INSERT INTO account_audit_log (
            account_id,
            old_status,
            new_status,
            changed_by_user,
            changed_at
        ) VALUES (
            NEW.id,
            OLD.status,
            NEW.status,
            SESSION_USER,
            CURRENT_TIMESTAMP
        );
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trigger_log_account_status_change
AFTER UPDATE OF status ON accounts
FOR EACH ROW
EXECUTE FUNCTION log_account_status_change();

-- 8. Production-Grade Indexing Strategy
-- Accelerates foreign key lookups and hash joins
CREATE INDEX IF NOT EXISTS idx_accounts_user_id ON accounts(user_id);
-- Accelerates transaction queries grouped by account
CREATE INDEX IF NOT EXISTS idx_transactions_account_id ON transactions(account_id);
-- Composite index for optimal analytics (Index Only Scan support)
CREATE INDEX IF NOT EXISTS idx_transactions_type_date 
    ON transactions(type, created_at) INCLUDE (account_id, amount);
-- Partial index to quickly identify active accounts
CREATE INDEX IF NOT EXISTS idx_accounts_active ON accounts(status) WHERE status = 'active';
