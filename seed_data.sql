-- seed_data.sql

-- Optional cleanup
-- TRUNCATE transactions, account_audit_log, accounts, users CASCADE;

--------------------------------------------------
-- INSERT SAMPLE USERS
--------------------------------------------------

INSERT INTO users (
    id,
    first_name,
    last_name,
    email,
    created_at,
    updated_at
)
VALUES
(
    'a1b2c3d4-0000-0000-0000-000000000001',
    'Alice',
    'Smith',
    'alice.smith@example.com',
    '2026-05-01 10:00:00+00',
    '2026-05-01 10:00:00+00'
),
(
    'a1b2c3d4-0000-0000-0000-000000000002',
    'Bob',
    'Jones',
    'bob.jones@example.com',
    '2026-05-02 11:30:00+00',
    '2026-05-02 11:30:00+00'
),
(
    'a1b2c3d4-0000-0000-0000-000000000003',
    'Charlie',
    'Brown',
    'charlie.brown@example.com',
    '2026-05-03 09:15:00+00',
    '2026-05-03 09:15:00+00'
);

--------------------------------------------------
-- INSERT SAMPLE ACCOUNTS
--------------------------------------------------

INSERT INTO accounts (
    id,
    user_id,
    account_number,
    status,
    balance,
    allow_overdraft,
    created_at,
    updated_at
)
VALUES
(
    '11111111-1111-1111-1111-111111111111',
    'a1b2c3d4-0000-0000-0000-000000000001',
    'ACC-1001',
    'active',
    15000.00,
    false,
    '2026-05-01 10:05:00+00',
    '2026-05-01 10:05:00+00'
),
(
    '22222222-2222-2222-2222-222222222222',
    'a1b2c3d4-0000-0000-0000-000000000002',
    'ACC-1002',
    'active',
    5000.00,
    true,
    '2026-05-02 11:35:00+00',
    '2026-05-02 11:35:00+00'
),
(
    '33333333-3333-3333-3333-333333333333',
    'a1b2c3d4-0000-0000-0000-000000000003',
    'ACC-1003',
    'active',
    200.00,
    false,
    '2026-05-03 09:20:00+00',
    '2026-05-03 09:20:00+00'
);

--------------------------------------------------
-- INSERT RANDOMIZED TRANSACTIONS
--------------------------------------------------

DO $$
DECLARE
    acc_ids UUID[] := ARRAY[
        '11111111-1111-1111-1111-111111111111'::uuid,
        '22222222-2222-2222-2222-222222222222'::uuid,
        '33333333-3333-3333-3333-333333333333'::uuid
    ];

    tx_types transaction_type[] := ARRAY[
        'DEPOSIT'::transaction_type,
        'WITHDRAWAL'::transaction_type,
        'INTEREST'::transaction_type
    ];

    rand_acc UUID;
    rand_type transaction_type;
    rand_amt NUMERIC(15,2);
    rand_time TIMESTAMP(6) WITH TIME ZONE;

BEGIN

    FOR i IN 1..60 LOOP

        rand_acc := acc_ids[1 + floor(random() * 3)::int];

        rand_type := tx_types[1 + floor(random() * 3)::int];

        rand_amt := ROUND((random() * 1000 + 10)::numeric, 2);

        rand_time :=
            '2026-05-01 00:00:00+00'::timestamp
            + (random() * interval '45 days');

        INSERT INTO transactions (
            id,
            account_id,
            type,
            amount,
            reference_id,
            created_at
        )
        VALUES (
            gen_random_uuid(),
            rand_acc,
            rand_type,
            rand_amt,
            'REF-' || LPAD(i::text, 5, '0'),
            rand_time
        );

    END LOOP;

END $$;