-- Holdings are a later customer snapshot; ledger product IDs are independently
-- generated. Do not infer historical ownership or product revenue from them.
-- @query product_adoption
SELECT p.product_id, p.product_name, p.product_category,
       COUNT(c.customer_id) AS holders,
       ROUND(100.0*COUNT(c.customer_id)/(SELECT COUNT(*) FROM customers),2) AS penetration_pct
FROM products p LEFT JOIN customer_product_holdings c USING (product_id)
GROUP BY p.product_id,p.product_name,p.product_category ORDER BY holders DESC,p.product_id;

-- @query product_transactions
SELECT p.product_id, p.product_name, COUNT(t.transaction_id) AS attempts,
       SUM(CASE WHEN t.status='Successful' THEN 1 ELSE 0 END) AS successful,
       ROUND(SUM(CASE WHEN t.status='Successful' THEN t.amount_myr ELSE 0 END),2) AS successful_value_myr,
       ROUND(100.0*SUM(CASE WHEN t.status='Failed' THEN 1 ELSE 0 END)/NULLIF(COUNT(t.transaction_id),0),2) AS failure_pct
FROM products p LEFT JOIN eligible_transactions t USING (product_id)
GROUP BY p.product_id,p.product_name ORDER BY successful_value_myr DESC,p.product_id;

-- @query product_complaint_ratio
-- Separate event streams, not linked complaint/transaction pairs.
WITH complaint_counts AS (
    SELECT product_id, COUNT(*) AS complaints, SUM(measurable) AS measurable_cases,
           SUM(measured_breach) AS breaches
    FROM complaint_measures GROUP BY product_id
), transaction_counts AS (
    SELECT product_id, COUNT(*) AS attempts FROM eligible_transactions GROUP BY product_id
)
SELECT p.product_id,p.product_name,COALESCE(c.complaints,0) AS complaints,
       COALESCE(t.attempts,0) AS attempts,
       ROUND(1000.0*COALESCE(c.complaints,0)/NULLIF(t.attempts,0),2) AS complaints_per_1000_attempts,
       COALESCE(c.measurable_cases,0) AS measurable_cases,
       ROUND(100.0*c.breaches/NULLIF(c.measurable_cases,0),2) AS breach_pct
FROM products p LEFT JOIN complaint_counts c USING (product_id)
LEFT JOIN transaction_counts t USING (product_id)
ORDER BY complaints_per_1000_attempts DESC,p.product_id;

-- @query segment_affinity
-- Denominator is customers in each segment, not total product holdings.
WITH segments AS (
    SELECT customer_segment,COUNT(*) AS customers FROM customers GROUP BY customer_segment
)
SELECT s.customer_segment,p.product_id,p.product_name,s.customers AS segment_customers,
       COUNT(c.customer_id) AS holders,
       ROUND(100.0*COUNT(c.customer_id)/s.customers,2) AS penetration_pct
FROM segments s CROSS JOIN products p
LEFT JOIN (customer_product_holdings h JOIN customers c USING (customer_id))
    ON c.customer_segment=s.customer_segment AND h.product_id=p.product_id
GROUP BY s.customer_segment,p.product_id,p.product_name,s.customers
ORDER BY s.customer_segment,penetration_pct DESC,p.product_id;

-- @query digital_wallet_snapshot
SELECT state AS location,COUNT(*) AS customers,
       COUNT(h.product_id) AS wallet_holders,
       ROUND(100.0*COUNT(h.product_id)/COUNT(*),2) AS wallet_penetration_pct
FROM customers c LEFT JOIN customer_product_holdings h ON c.customer_id=h.customer_id AND h.product_id='P010'
GROUP BY state ORDER BY wallet_penetration_pct DESC,state;
