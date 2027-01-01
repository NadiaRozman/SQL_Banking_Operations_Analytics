-- Canonical analytical scope. Source tables are left unchanged.
-- Run once in a copy of the database before running files 01–06.
DROP VIEW IF EXISTS customer_product_holdings;
DROP VIEW IF EXISTS complaint_measures;
DROP VIEW IF EXISTS eligible_complaints;
DROP VIEW IF EXISTS eligible_transactions;
DROP VIEW IF EXISTS eligible_customers;
DROP VIEW IF EXISTS analysis_period;

CREATE VIEW analysis_period AS
SELECT '2023-01-01' AS start_date, '2024-12-31' AS end_date,
       '2026-04-16' AS customer_snapshot_date;

CREATE VIEW eligible_customers AS
SELECT c.*, CAST(julianday(p.end_date) - julianday(c.account_open_date) AS INTEGER) AS tenure_days_at_cutoff
FROM customers c CROSS JOIN analysis_period p
WHERE date(c.account_open_date) <= p.end_date;

CREATE VIEW eligible_transactions AS
SELECT t.*
FROM transactions t
JOIN eligible_customers c USING (customer_id)
CROSS JOIN analysis_period p
WHERE t.transaction_date BETWEEN p.start_date AND p.end_date
  AND t.transaction_date >= c.account_open_date;

CREATE VIEW eligible_complaints AS
SELECT co.*, s.sla_target_days AS category_target_days
FROM complaints co
JOIN eligible_customers c USING (customer_id)
JOIN sla_targets s USING (complaint_category)
CROSS JOIN analysis_period p
WHERE co.filed_date BETWEEN p.start_date AND p.end_date
  AND co.filed_date >= c.account_open_date;

-- Only resolved records with internally consistent dates and target are
-- eligible for duration, SLA and CSAT metrics. Other cases remain in volume.
CREATE VIEW complaint_measures AS
SELECT co.*,
       CASE WHEN status = 'Resolved'
                  AND resolved_date BETWEEN filed_date AND p.end_date
                  AND julianday(resolved_date) - julianday(filed_date) = resolution_days
                  AND sla_target_days = category_target_days
            THEN 1 ELSE 0 END AS measurable,
       CASE WHEN status = 'Resolved'
                  AND resolved_date BETWEEN filed_date AND p.end_date
                  AND julianday(resolved_date) - julianday(filed_date) = resolution_days
                  AND sla_target_days = category_target_days
            THEN CAST(resolution_days > category_target_days AS INTEGER) END AS measured_breach
FROM eligible_complaints co CROSS JOIN analysis_period p;


-- Logical bridge: one row per customer and product held in the snapshot.
-- Delimiter boundaries avoid partial ID matches; this is not a history table.
CREATE VIEW customer_product_holdings AS
SELECT c.customer_id, p.product_id
FROM customers c JOIN products p
    ON instr('|' || c.products_held || '|', '|' || p.product_id || '|') > 0;
