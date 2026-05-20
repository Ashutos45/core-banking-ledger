# Core Banking Ledger & Audit Engine

A production-grade PostgreSQL implementation designed for high-concurrency fintech applications, providing a secure, immutable, double-entry style accounting ledger. 

## Project Overview

This capstone project establishes a secure relational database foundation capable of handling real-time financial transactions, analytics, and strict audit compliance. All core operations—such as transferring funds, tracking balances, and retaining immutability—are baked into the database layer via advanced PostgreSQL features (triggers, constraints, window functions, and table partitioning).

## Fintech Architecture & Features

- **Double-Entry Ledger Paradigm:** Tracks transfers using atomic transactions. By enforcing strictly positive values in the ledger and utilizing specific transaction types (`DEPOSIT`, `WITHDRAWAL`, `INTEREST`), the system inherently avoids logic bugs related to negative arithmetic. For transfers, the sender ledger entry uses `WITHDRAWAL` and the receiver ledger entry uses `DEPOSIT`.
- **Strict Ledger Immutability:** Transactions are mathematically sealed. An `AFTER INSERT / UPDATE / DELETE` block (via trigger) explicitly rejects `UPDATE` and `DELETE` commands, ensuring historical balances can never be silently altered.
- **Advanced Concurrency Control:** High-volume traffic requires stability. The `process_transfer` PL/pgSQL procedure mitigates race conditions through defensive `FOR UPDATE` row-level locks, enforced by deterministic ordering (locking the lower UUID first to prevent deadlocks).
- **Time-Series Partitioning:** The `transactions` table is dynamically segmented using Monthly Range Partitioning (`PARTITION BY RANGE`). This scales queries smoothly as transaction logs grow indefinitely.
- **Comprehensive Audit Trails:** Automatically logs all account status modifications (`active`, `suspended`, `closed`), including the executing user and highly precise timestamping (`TIMESTAMP(6) WITH TIME ZONE`), to comply with financial auditing regulations.
- **Index-Only Scans:** Utilizes highly optimized composite indexes with `INCLUDE` clauses to satisfy complex analytic queries entirely from the B-Tree index without accessing the table heap.

## Schema Details

- **`users`**: Contains core customer information and identity references.
- **`accounts`**: Links to `users` holding balance state, strict overdraft constraints, and account status tracking.
- **`transactions`**: An append-only ledger heavily constrained to ensure precise `NUMERIC(15,2)` amounts and valid ledger events.
- **`transactions_yXXXXmXX`**: Time-boxed partitions for efficient archival and querying.
- **`account_audit_log`**: An asynchronous log recording any compliance-related changes to `accounts`.

## Prerequisites
- PostgreSQL 15 or higher.

## Setup & Running Instructions

1. **Initialize the Schema:**
   Open a `psql` session (or any SQL client) and run the `schema_setup.sql` file. This establishes the types, tables, constraints, triggers, and partitioning rules.
   ```bash
   psql -U your_user -d your_database -f schema_setup.sql
   ```

2. **Load Business Logic:**
   Apply the PL/pgSQL procedures and analytic queries by running `business_logic.sql`.
   ```bash
   psql -U your_user -d your_database -f business_logic.sql
   ```

3. **Seed the Database (Optional):**
   Populate the tables with sample customers, accounts, and randomized transactional data for testing.
   ```bash
   psql -U your_user -d your_database -f seed_data.sql
   ```

## Testing Instructions

You can utilize the sample queries embedded in the `business_logic.sql` file to evaluate the core architecture:
- Invoke a secure transfer: `CALL process_transfer('uuid_1', 'uuid_2', 100.00);`
- Verify the overdraft rejection constraint by pushing an account balance negative.
- Attempt to `DELETE` a row from the `transactions` table to observe the immutability trigger raise an exception.

## Additional Improvements & Scalability Strategy
To further scale this architecture in a highly available production environment:
1. **Connection Pooling:** Use PgBouncer to manage thousands of active microservice connections efficiently.
2. **Archival Automation:** Implement cron-jobs via `pg_cron` to detach and archive older monthly partitions to cold storage seamlessly.
