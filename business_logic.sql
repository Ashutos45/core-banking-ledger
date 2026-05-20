-- business_logic.sql

-- 1. process_transfer(sender_acc_id, receiver_acc_id, transfer_amount)
CREATE OR REPLACE PROCEDURE process_transfer(
    sender_acc_id UUID,
    receiver_acc_id UUID,
    transfer_amount NUMERIC
)
LANGUAGE plpgsql
AS $$
DECLARE
    sender_balance NUMERIC;
    sender_overdraft BOOLEAN;
    sender_status account_status;
    receiver_status account_status;
BEGIN
    -- Input validation
    IF transfer_amount <= 0 THEN
        RAISE EXCEPTION 'Transfer amount must be strictly greater than zero. (Amount: %)', transfer_amount USING ERRCODE = '22003';
    END IF;

    IF sender_acc_id = receiver_acc_id THEN
        RAISE EXCEPTION 'Sender and receiver accounts cannot be the same.' USING ERRCODE = '22023';
    END IF;

    -- Lock both accounts to prevent race conditions. 
    -- Ensure stable locking order to prevent deadlocks.
    IF sender_acc_id < receiver_acc_id THEN
        SELECT status, balance, allow_overdraft INTO sender_status, sender_balance, sender_overdraft 
        FROM accounts WHERE id = sender_acc_id FOR UPDATE;
        
        SELECT status INTO receiver_status 
        FROM accounts WHERE id = receiver_acc_id FOR UPDATE;
    ELSE
        SELECT status INTO receiver_status 
        FROM accounts WHERE id = receiver_acc_id FOR UPDATE;
        
        SELECT status, balance, allow_overdraft INTO sender_status, sender_balance, sender_overdraft 
        FROM accounts WHERE id = sender_acc_id FOR UPDATE;
    END IF;

    -- Validate sender existence and status
    IF sender_status IS NULL THEN
        RAISE EXCEPTION 'Sender account % not found', sender_acc_id USING ERRCODE = 'P0002';
    ELSIF sender_status != 'active' THEN
        RAISE EXCEPTION 'Sender account % is not active (Current status: %)', sender_acc_id, sender_status USING ERRCODE = 'P0001';
    END IF;

    -- Validate receiver existence and status
    IF receiver_status IS NULL THEN
        RAISE EXCEPTION 'Receiver account % not found', receiver_acc_id USING ERRCODE = 'P0002';
    ELSIF receiver_status != 'active' THEN
        RAISE EXCEPTION 'Receiver account % is not active (Current status: %)', receiver_acc_id, receiver_status USING ERRCODE = 'P0001';
    END IF;

    -- Check for sufficient balance honoring overdraft setting
    IF sender_balance - transfer_amount < 0 AND NOT sender_overdraft THEN
        RAISE EXCEPTION 'Insufficient balance for transfer. Account % (Balance: %, Attempted: %)', sender_acc_id, sender_balance, transfer_amount USING ERRCODE = 'P0001';
    END IF;

    -- Update balances
    UPDATE accounts 
    SET balance = balance - transfer_amount, updated_at = CURRENT_TIMESTAMP 
    WHERE id = sender_acc_id;
    
    UPDATE accounts 
    SET balance = balance + transfer_amount, updated_at = CURRENT_TIMESTAMP 
    WHERE id = receiver_acc_id;

    -- Insert ledger entries (transactions)
    -- Both entries are strictly positive amounts; nature of transaction determined by type
    INSERT INTO transactions (id, account_id, type, amount, reference_id, created_at) 
    VALUES (gen_random_uuid(), sender_acc_id, 'WITHDRAWAL', transfer_amount, 'TRF-' || extract(epoch from now())::text, CURRENT_TIMESTAMP);
    
    INSERT INTO transactions (id, account_id, type, amount, reference_id, created_at) 
    VALUES (gen_random_uuid(), receiver_acc_id, 'DEPOSIT', transfer_amount, 'TRF-' || extract(epoch from now())::text, CURRENT_TIMESTAMP);
END;
$$;


-- 2. Generate running balance statement query using window functions
-- Example usage with EXPLAIN ANALYZE for an arbitrary account
EXPLAIN ANALYZE
SELECT 
    t.id AS transaction_id,
    t.created_at,
    t.type,
    t.amount,
    SUM(CASE WHEN t.type IN ('DEPOSIT', 'INTEREST') THEN t.amount ELSE -t.amount END) OVER (
        PARTITION BY t.account_id 
        ORDER BY t.created_at, t.id
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) AS running_balance
FROM transactions t
WHERE t.account_id = '00000000-0000-0000-0000-000000000000'; -- Placeholder UUID


-- 3. Generate end-of-day balance query using CTE and generate_series()
EXPLAIN ANALYZE
WITH dates AS (
    SELECT generate_series(
        CURRENT_DATE - INTERVAL '30 days',
        CURRENT_DATE,
        INTERVAL '1 day'
    )::date AS day
),
daily_transactions AS (
    SELECT 
        account_id,
        created_at::date AS tx_date,
        SUM(CASE WHEN type IN ('DEPOSIT', 'INTEREST') THEN amount ELSE -amount END) AS daily_net
    FROM transactions
    GROUP BY account_id, created_at::date
),
account_balances AS (
    SELECT 
        d.day,
        a.id AS account_id,
        COALESCE(dt.daily_net, 0) AS daily_change,
        SUM(COALESCE(dt.daily_net, 0)) OVER (
            PARTITION BY a.id 
            ORDER BY d.day
        ) AS cumulative_balance
    FROM dates d
    CROSS JOIN accounts a
    LEFT JOIN daily_transactions dt 
      ON d.day = dt.tx_date AND a.id = dt.account_id
)
SELECT * 
FROM account_balances 
ORDER BY account_id, day;


-- 4. Generate analytics query: top 100 accounts with highest deposits in last 30 days
EXPLAIN ANALYZE
SELECT 
    a.id AS account_id,
    u.first_name,
    u.last_name,
    SUM(t.amount) AS total_deposits
FROM accounts a
JOIN users u ON a.user_id = u.id
JOIN transactions t ON a.id = t.account_id
WHERE t.type = 'DEPOSIT'
  AND t.created_at >= CURRENT_TIMESTAMP - INTERVAL '30 days'
GROUP BY a.id, u.first_name, u.last_name
ORDER BY total_deposits DESC
LIMIT 100;

-- 5. Sample Testing Queries
-- Note: Replace UUIDs with actual data from seed_data.sql when running.
/*
-- Test valid transfer
CALL process_transfer('acc00000-0000-0000-0000-000000000001', 'acc00000-0000-0000-0000-000000000002', 100.00);

-- Test insufficient funds
CALL process_transfer('acc00000-0000-0000-0000-000000000003', 'acc00000-0000-0000-0000-000000000001', 50000.00);

-- Test self-transfer rejection
CALL process_transfer('acc00000-0000-0000-0000-000000000001', 'acc00000-0000-0000-0000-000000000001', 100.00);

-- Test immutable ledger
UPDATE transactions SET amount = 99999 WHERE id = 'some-transaction-id';
DELETE FROM transactions WHERE id = 'some-transaction-id';
*/
