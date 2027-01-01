-- Observed transaction engagement, not contractual retention or churn.
-- @query opening_cohorts
WITH activity AS (
    SELECT customer_id, COUNT(*) AS successful_transactions
    FROM eligible_transactions WHERE status = 'Successful' GROUP BY customer_id
)
SELECT substr(c.account_open_date, 1, 4) AS opening_year, COUNT(*) AS customers_at_cutoff,
       SUM(COALESCE(a.successful_transactions, 0) > 0) AS transacting_customers,
       ROUND(100.0 * AVG(COALESCE(a.successful_transactions, 0) > 0), 2) AS observed_engagement_pct
FROM eligible_customers c LEFT JOIN activity a USING (customer_id)
GROUP BY opening_year ORDER BY opening_year;

-- @query early_engagement
-- Fixed eligible denominator: accounts opened in the observation window
-- and observed for at least 90 days (days 0–89). Quarterly acquisition cohorts.
WITH cohort AS (
    SELECT c.customer_id, c.account_open_date,
           substr(c.account_open_date, 1, 4) || '-Q' ||
           ((CAST(substr(c.account_open_date, 6, 2) AS INTEGER) - 1) / 3 + 1) AS opening_quarter
    FROM eligible_customers c CROSS JOIN analysis_period p
    WHERE c.account_open_date >= p.start_date AND c.tenure_days_at_cutoff >= 89
), flags AS (
    SELECT c.customer_id, c.opening_quarter,
           MAX(CASE WHEN julianday(t.transaction_date)-julianday(c.account_open_date) BETWEEN 0 AND 29 THEN 1 ELSE 0 END) AS days_0_29,
           MAX(CASE WHEN julianday(t.transaction_date)-julianday(c.account_open_date) BETWEEN 30 AND 59 THEN 1 ELSE 0 END) AS days_30_59,
           MAX(CASE WHEN julianday(t.transaction_date)-julianday(c.account_open_date) BETWEEN 60 AND 89 THEN 1 ELSE 0 END) AS days_60_89
    FROM cohort c LEFT JOIN eligible_transactions t ON c.customer_id=t.customer_id AND t.status='Successful'
    GROUP BY c.customer_id, c.opening_quarter
)
SELECT opening_quarter, COUNT(*) AS customers,
       ROUND(100.0*AVG(days_0_29),2) AS days_0_29_pct,
       ROUND(100.0*AVG(days_30_59),2) AS days_30_59_pct,
       ROUND(100.0*AVG(days_60_89),2) AS days_60_89_pct
FROM flags GROUP BY opening_quarter ORDER BY opening_quarter;

-- @query dormancy
-- Minimum 180-day exposure. Never observed is separate from lapsed activity.
WITH latest AS (
    SELECT customer_id, MAX(transaction_date) AS last_success_date
    FROM eligible_transactions WHERE status = 'Successful' GROUP BY customer_id
), labelled AS (
    SELECT c.customer_id, c.customer_segment, l.last_success_date,
           CASE WHEN c.tenure_days_at_cutoff < 179 THEN 'Insufficient 180-day exposure'
                WHEN l.last_success_date IS NULL THEN 'No observed success'
                WHEN julianday(p.end_date)-julianday(l.last_success_date) >= 180 THEN 'No success in last 180 days'
                ELSE 'Success in last 180 days' END AS activity_status
    FROM eligible_customers c LEFT JOIN latest l USING (customer_id) CROSS JOIN analysis_period p
)
SELECT activity_status, COUNT(*) AS customers,
       ROUND(100.0*COUNT(*)/SUM(COUNT(*)) OVER (),2) AS share_pct
FROM labelled GROUP BY activity_status ORDER BY customers DESC;

-- @query multi_product_snapshot
SELECT customer_segment, COUNT(*) AS customers,
       SUM(num_products=1) AS single_product,
       SUM(num_products>=2) AS multi_product,
       ROUND(100.0*AVG(num_products>=2),2) AS multi_product_pct
FROM customers GROUP BY customer_segment ORDER BY multi_product_pct DESC;

-- @query value_concentration
-- Include zero-value eligible customers. NTILE splits ties deterministically.
WITH value AS (
    SELECT c.customer_id, COALESCE(SUM(t.amount_myr),0) AS successful_value
    FROM eligible_customers c LEFT JOIN eligible_transactions t
        ON c.customer_id=t.customer_id AND t.status='Successful'
    GROUP BY c.customer_id
), ranked AS (
    SELECT *, NTILE(5) OVER (ORDER BY successful_value DESC, customer_id) AS value_quintile
    FROM value
)
SELECT value_quintile, COUNT(*) AS customers, ROUND(SUM(successful_value),2) AS successful_value_myr,
       ROUND(100.0*SUM(successful_value)/NULLIF(SUM(SUM(successful_value)) OVER (),0),2) AS share_pct
FROM ranked GROUP BY value_quintile ORDER BY value_quintile;
