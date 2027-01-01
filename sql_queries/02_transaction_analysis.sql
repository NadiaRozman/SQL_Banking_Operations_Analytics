-- Event period: 2023–2024, excluding events predating account opening.
-- Volume = all attempts, failure = Failed only, successful value = gross
-- unsigned amount of Successful records (not revenue, balances or net cash flow).
-- @query monthly_transactions
WITH monthly AS (
    SELECT transaction_month AS month, COUNT(*) AS attempts,
           SUM(status = 'Successful') AS successful,
           SUM(status = 'Failed') AS failed,
           SUM(status = 'Reversed') AS reversed,
           SUM(CASE WHEN status = 'Successful' THEN amount_myr ELSE 0 END) AS successful_value
    FROM eligible_transactions GROUP BY transaction_month
), prior AS (
    SELECT *, LAG(attempts) OVER (ORDER BY month) AS previous_attempts FROM monthly
)
SELECT month, attempts, successful, failed, reversed,
       ROUND(successful_value, 2) AS successful_value_myr,
       ROUND(100.0 * failed / NULLIF(attempts, 0), 2) AS failure_pct,
       ROUND(100.0 * (attempts - previous_attempts) / NULLIF(previous_attempts, 0), 2) AS mom_change_pct
FROM prior ORDER BY month;

-- @query channel_performance
SELECT channel, COUNT(*) AS attempts, SUM(status = 'Successful') AS successful,
       SUM(status = 'Failed') AS failed, SUM(status = 'Reversed') AS reversed,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS attempt_share_pct,
       ROUND(100.0 * SUM(status = 'Failed') / COUNT(*), 2) AS failure_pct,
       ROUND(SUM(CASE WHEN status = 'Successful' THEN amount_myr ELSE 0 END), 2) AS successful_value_myr
FROM eligible_transactions GROUP BY channel ORDER BY attempts DESC;

-- @query transaction_types
SELECT transaction_type, COUNT(*) AS attempts,
       SUM(status = 'Successful') AS successful,
       ROUND(100.0 * SUM(status = 'Successful') / COUNT(*), 2) AS success_pct,
       ROUND(SUM(CASE WHEN status = 'Successful' THEN amount_myr ELSE 0 END), 2) AS successful_value_myr
FROM eligible_transactions GROUP BY transaction_type ORDER BY attempts DESC;

-- @query customer_activity
WITH activity AS (
    SELECT t.customer_id, c.customer_segment, COUNT(*) AS attempts,
           SUM(t.status = 'Successful') AS successful,
           COUNT(DISTINCT t.channel) AS channels_used,
           SUM(CASE WHEN t.status = 'Successful' THEN t.amount_myr ELSE 0 END) AS successful_value
    FROM eligible_transactions t JOIN customers c USING (customer_id)
    GROUP BY t.customer_id, c.customer_segment
)
SELECT customer_id, customer_segment, attempts, successful, channels_used,
       ROUND(successful_value, 2) AS successful_value_myr,
       RANK() OVER (ORDER BY successful DESC) AS activity_rank
FROM activity ORDER BY successful DESC, customer_id LIMIT 20;

-- @query amount_review
-- Illustrative amount outlier screen, not fraud/AML or credit-risk classification.
-- A minimum of five successful transactions reduces very small sample flags.
WITH benchmark AS (
    SELECT AVG(amount_myr) AS mean_value FROM eligible_transactions WHERE status = 'Successful'
), customer_average AS (
    SELECT customer_id, COUNT(*) AS observations, AVG(amount_myr) AS mean_value,
           MAX(amount_myr) AS max_value
    FROM eligible_transactions WHERE status = 'Successful'
    GROUP BY customer_id HAVING COUNT(*) >= 5
)
SELECT a.customer_id, observations, ROUND(a.mean_value, 2) AS mean_myr,
       ROUND(max_value, 2) AS max_myr, ROUND(b.mean_value, 2) AS benchmark_myr,
       ROUND(a.mean_value / NULLIF(b.mean_value, 0), 2) AS ratio_to_mean
FROM customer_average a CROSS JOIN benchmark b
WHERE a.mean_value > 2 * b.mean_value
ORDER BY a.mean_value DESC, a.customer_id;
