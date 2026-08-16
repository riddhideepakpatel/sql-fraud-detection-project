# SQL Transaction Fraud Detection System

A PostgreSQL project that models a bank's core transaction pipeline — customers, accounts, merchants, and transactions — and uses SQL to automatically flag suspicious activity.

## Overview

Fraud rarely announces itself. It shows up as *patterns*: an unusually large purchase, a location that doesn't match a customer's history, several transactions fired off within minutes of each other. This project builds a small relational database, seeds it with realistic (and a few intentionally suspicious) transactions, and writes SQL that surfaces those patterns automatically — the same basic approach real fraud-monitoring systems use.

## Tech stack

- **PostgreSQL** — relational database
- **psql** — command-line interface used to build and query the database

## Schema

Four tables, connected by foreign keys:

```
customers  →  accounts  →  transactions  ←  merchants
```

| Table | Purpose | Key columns |
|---|---|---|
| `customers` | Who the shoppers are | `customer_id` (PK), `full_name`, `home_country` |
| `merchants` | Where purchases happen | `merchant_id` (PK), `merchant_name`, `category`, `country` |
| `accounts` | Bank accounts, owned by a customer | `account_id` (PK), `customer_id` (FK → customers) |
| `transactions` | Every purchase | `transactions_id` (PK), `account_id` (FK → accounts), `merchant_id` (FK → merchants), `amount`, `transaction_time`, `location` |

Foreign keys enforce that every account belongs to a real customer, and every transaction belongs to a real account and a real merchant.

## The planted fraud pattern

Account 1 (Alice Johnson) normally makes small purchases in New York. The seed data includes three transactions — $5,000, $4,800, and $4,950 — placed at a merchant in **Lagos, Nigeria**, all within **4 minutes** of each other, at **3 AM**. This is the pattern the detection queries are built to catch.

## Detection logic

Built up in layers:

1. **Filtering & sorting** (`WHERE`, `ORDER BY`) — surface transactions above a dollar threshold or in a given location.
2. **Aggregation** (`GROUP BY`, `HAVING`) — compare each account's transaction count and average spend against its peers; Alice's average spend came out **10–60x higher** than every other account.
3. **Joins** — connect `transactions` → `accounts` → `customers` and `transactions` → `merchants` to turn opaque IDs into a readable report (name, merchant, category, location).
4. **Window functions** (`LAG() OVER (PARTITION BY ... ORDER BY ...)`) — calculate the time gap between each account's consecutive transactions, catching the 2-minute gaps between the Lagos purchases.
5. **Scoring** (`CASE WHEN`, CTEs) — combine multiple rules (large amount, rapid succession) into a single `fraud_score` per transaction, so results can be ranked by how many red flags they trip rather than a single yes/no.

## The final view

All of the above is saved as a reusable view:

```sql
SELECT * FROM flagged_transactions ORDER BY fraud_score DESC;
```

This returns every transaction with a `high_amount_flag`, a `rapid_flag`, and a combined `fraud_score` — the highest-scoring rows are the ones most worth investigating first.

## Performance

An index (`idx_transactions_account_id`) was added on `transactions.account_id` to speed up per-account lookups. On this dataset's 12 rows, `EXPLAIN ANALYZE` shows PostgreSQL still chooses a sequential scan — at this scale, checking every row is cheaper than consulting the index. At real-world scale (millions of rows), the same index would meaningfully cut lookup time.

## Key finding

Three transactions (IDs 9 and 10, then 8) were correctly surfaced as the highest-risk activity in the dataset — the same three transactions the data was designed to hide — using nothing but SQL logic: no manual inspection required.

## Possible extensions

- Add more rule types to the fraud score (e.g., flag purchases in a merchant category the customer has never used before)
- Compare a transaction's amount against that account's own historical average, rather than a fixed threshold
- Materialize the view and schedule it to refresh, simulating a daily fraud report
