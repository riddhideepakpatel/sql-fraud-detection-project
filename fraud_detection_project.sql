-- ============================================================
-- SQL Transaction Fraud Detection System
-- A PostgreSQL project modeling a bank's transaction pipeline
-- and using SQL to automatically flag suspicious activity.
-- ============================================================


-- ============================================================
-- SESSION 2: SCHEMA
-- ============================================================

CREATE DATABASE fraud_detection;
-- \c fraud_detection

CREATE TABLE customers (
    customer_id SERIAL PRIMARY KEY,
    full_name VARCHAR(100),
    email VARCHAR(100),
    home_country VARCHAR(50),
    signup_date DATE
);

CREATE TABLE merchants (
    merchant_id SERIAL PRIMARY KEY,
    merchant_name VARCHAR(100),
    category VARCHAR(50),
    country VARCHAR(50)
);

CREATE TABLE accounts (
    account_id SERIAL PRIMARY KEY,
    customer_id INT REFERENCES customers(customer_id),
    account_type VARCHAR(20),
    balance NUMERIC(12,2)
);

CREATE TABLE transactions (
    transactions_id SERIAL PRIMARY KEY,
    account_id INT REFERENCES accounts(account_id),
    merchant_id INT REFERENCES merchants(merchant_id),
    amount NUMERIC(12,2),
    transaction_time TIMESTAMP,
    location VARCHAR(50)
);


-- ============================================================
-- SESSION 2/3: SEED DATA
-- ============================================================

INSERT INTO customers (full_name, email, home_country, signup_date) VALUES
('Alice Johnson', 'alice@email.com', 'USA', '2024-01-15'),
('Bob Smith', 'bob@email.com', 'USA', '2024-02-20'),
('Carla Mendes', 'carla@email.com', 'Brazil', '2024-03-10'),
('David Lee', 'david@email.com', 'South Korea', '2024-04-05'),
('Emma Wilson', 'emma@email.com', 'UK', '2024-05-01');

INSERT INTO merchants (merchant_name, category, country) VALUES
('Walmart', 'grocery', 'USA'),
('Amazon', 'electronics', 'USA'),
('Shell Gas Station', 'fuel', 'USA'),
('Zara', 'clothing', 'Spain'),
('Local Diner', 'restaurant', 'USA');

INSERT INTO accounts (customer_id, account_type, balance) VALUES
(1, 'checking', 2500.00),
(2, 'savings', 8300.50),
(3, 'checking', 1200.75),
(5, 'credit', 500.00),
(6, 'savings', 15000.00);

-- Includes a planted fraud pattern: account 1 (Alice) normally shops
-- small amounts in New York. Rows 8-10 are three large, rapid-fire
-- transactions in Lagos, Nigeria, at 3 AM -- the pattern this project
-- is built to catch.
INSERT INTO transactions (account_id, merchant_id, amount, transaction_time, location) VALUES
(1, 1, 85.50, '2026-07-01 09:15:00', 'New York, USA'),
(1, 3, 40.00, '2026-07-02 18:30:00', 'New York, USA'),
(2, 2, 250.00, '2026-07-03 14:20:00', 'Chicago, USA'),
(2, 5, 22.75, '2026-07-04 12:00:00', 'Chicago, USA'),
(3, 1, 60.30, '2026-07-05 10:10:00', 'Sao Paulo, Brazil'),
(4, 4, 150.00, '2026-07-06 16:45:00', 'Madrid, Spain'),
(5, 2, 300.00, '2026-07-07 11:00:00', 'Seoul, South Korea'),
(1, 2, 5000.00, '2026-07-08 03:12:00', 'Lagos, Nigeria'),
(1, 2, 4800.00, '2026-07-08 03:14:00', 'Lagos, Nigeria'),
(1, 2, 4950.00, '2026-07-08 03:16:00', 'Lagos, Nigeria'),
(2, 3, 15.00, '2026-07-09 08:00:00', 'Chicago, USA'),
(3, 5, 32.20, '2026-07-10 19:30:00', 'Sao Paulo, Brazil');


-- ============================================================
-- SESSION 3: FILTERING & SORTING
-- ============================================================

-- Transactions above a dollar threshold
SELECT * FROM transactions WHERE amount > 1000;

-- Transactions in a specific location
SELECT * FROM transactions WHERE location = 'Lagos, Nigeria';

-- Combine filters
SELECT * FROM transactions WHERE amount > 1000 AND location = 'Lagos, Nigeria';

-- Sort by amount, biggest first
SELECT * FROM transactions ORDER BY amount DESC;

-- Sort chronologically
SELECT * FROM transactions ORDER BY transaction_time ASC;

-- Top 3 biggest transactions
SELECT * FROM transactions ORDER BY amount DESC LIMIT 3;


-- ============================================================
-- SESSION 4: AGGREGATION
-- ============================================================

SELECT COUNT(*) FROM transactions;
SELECT SUM(amount) FROM transactions;
SELECT AVG(amount) FROM transactions;

-- Transactions per account
SELECT account_id, COUNT(*) AS num_transactions
FROM transactions
GROUP BY account_id;

-- Only accounts with more than 3 transactions
SELECT account_id, COUNT(*) AS num_transactions
FROM transactions
GROUP BY account_id
HAVING COUNT(*) > 3;

-- Average spend per account (surfaces Alice's account as an outlier)
SELECT account_id, AVG(amount) AS avg_spend
FROM transactions
GROUP BY account_id;


-- ============================================================
-- SESSION 5: JOINS
-- ============================================================

-- Attach customer names to transactions
SELECT customers.full_name, accounts.account_id, transactions.amount, transactions.location
FROM transactions
JOIN accounts ON transactions.account_id = accounts.account_id
JOIN customers ON accounts.customer_id = customers.customer_id;

-- Attach merchant details too
SELECT customers.full_name, merchants.merchant_name, merchants.category, transactions.amount, transactions.location
FROM transactions
JOIN accounts ON transactions.account_id = accounts.account_id
JOIN customers ON accounts.customer_id = customers.customer_id
JOIN merchants ON transactions.merchant_id = merchants.merchant_id;

-- Full flagged report: readable names + filter + sort
SELECT customers.full_name, merchants.merchant_name, transactions.amount, transactions.location, transactions.transaction_time
FROM transactions
JOIN accounts ON transactions.account_id = accounts.account_id
JOIN customers ON accounts.customer_id = customers.customer_id
JOIN merchants ON transactions.merchant_id = merchants.merchant_id
WHERE transactions.amount > 1000
ORDER BY transactions.transaction_time;


-- ============================================================
-- SESSION 6: WINDOW FUNCTIONS
-- ============================================================

-- Time of the previous transaction on the same account
SELECT account_id, transaction_time, amount,
       LAG(transaction_time) OVER (PARTITION BY account_id ORDER BY transaction_time) AS previous_transaction_time
FROM transactions
ORDER BY account_id, transaction_time;

-- Calculate the actual time gap
SELECT account_id, transaction_time, amount,
       LAG(transaction_time) OVER (PARTITION BY account_id ORDER BY transaction_time) AS previous_transaction_time,
       transaction_time - LAG(transaction_time) OVER (PARTITION BY account_id ORDER BY transaction_time) AS time_since_last
FROM transactions
ORDER BY account_id, transaction_time;

-- Filter to only the suspiciously fast gaps (subquery, since WHERE
-- can't reference a SELECT alias directly)
SELECT * FROM (
    SELECT account_id, transaction_time, amount,
           transaction_time - LAG(transaction_time) OVER (PARTITION BY account_id ORDER BY transaction_time) AS time_since_last
    FROM transactions
) AS sub
WHERE time_since_last < INTERVAL '10 minutes'
ORDER BY account_id, transaction_time;


-- ============================================================
-- SESSION 7: FRAUD SCORING (CASE WHEN + CTEs)
-- ============================================================

-- Flag 1: unusually large amount
SELECT transactions_id, account_id, amount,
       CASE
           WHEN amount > 1000 THEN 1
           ELSE 0
       END AS high_amount_flag
FROM transactions
ORDER BY transactions_id;

-- Flag 2: rapid succession, using a CTE
WITH transaction_gaps AS (
    SELECT transactions_id, account_id, amount, transaction_time,
           transaction_time - LAG(transaction_time) OVER (PARTITION BY account_id ORDER BY transaction_time) AS time_since_last
    FROM transactions
)
SELECT transactions_id, account_id, amount, time_since_last,
       CASE
           WHEN time_since_last < INTERVAL '10 minutes' THEN 1
           ELSE 0
       END AS rapid_flag
FROM transaction_gaps
ORDER BY transactions_id;

-- Combined fraud score: both flags added together
WITH transaction_gaps AS (
    SELECT transactions_id, account_id, amount, transaction_time,
           transaction_time - LAG(transaction_time) OVER (PARTITION BY account_id ORDER BY transaction_time) AS time_since_last
    FROM transactions
)
SELECT transactions_id, account_id, amount, time_since_last,
       CASE WHEN amount > 1000 THEN 1 ELSE 0 END AS high_amount_flag,
       CASE WHEN time_since_last < INTERVAL '10 minutes' THEN 1 ELSE 0 END AS rapid_flag,
       CASE WHEN amount > 1000 THEN 1 ELSE 0 END
       + CASE WHEN time_since_last < INTERVAL '10 minutes' THEN 1 ELSE 0 END AS fraud_score
FROM transaction_gaps
ORDER BY fraud_score DESC, transactions_id;


-- ============================================================
-- SESSION 8: VIEW, INDEX, PERFORMANCE
-- ============================================================

-- Save the fraud-scoring query as a reusable view
CREATE VIEW flagged_transactions AS
WITH transaction_gaps AS (
    SELECT transactions_id, account_id, amount, transaction_time,
           transaction_time - LAG(transaction_time) OVER (PARTITION BY account_id ORDER BY transaction_time) AS time_since_last
    FROM transactions
)
SELECT transactions_id, account_id, amount, time_since_last,
       CASE WHEN amount > 1000 THEN 1 ELSE 0 END AS high_amount_flag,
       CASE WHEN time_since_last < INTERVAL '10 minutes' THEN 1 ELSE 0 END AS rapid_flag,
       CASE WHEN amount > 1000 THEN 1 ELSE 0 END
       + CASE WHEN time_since_last < INTERVAL '10 minutes' THEN 1 ELSE 0 END AS fraud_score
FROM transaction_gaps;

-- The whole fraud report, from now on, in one line:
SELECT * FROM flagged_transactions ORDER BY fraud_score DESC;

-- Speed up per-account lookups at scale
CREATE INDEX idx_transactions_account_id ON transactions (account_id);

-- Inspect the query plan / timing
EXPLAIN ANALYZE SELECT * FROM transactions WHERE account_id = 1;
