-- Filed complaints remain in volume. SLA, duration and CSAT use the
-- measurable subset defined in 00_analysis_views.sql.
-- @query complaint_categories
SELECT complaint_category, category_target_days AS target_days,
       COUNT(*) AS complaints, SUM(measurable) AS measurable_cases,
       SUM(status <> 'Resolved') AS recorded_nonresolved,
       SUM(measured_breach) AS breaches,
       ROUND(100.0 * AVG(measured_breach), 2) AS breach_pct,
       ROUND(AVG(CASE WHEN measurable = 1 THEN resolution_days END), 2) AS mean_resolution_days,
       ROUND(AVG(CASE WHEN measurable = 1 THEN csat_score END), 2) AS mean_csat
FROM complaint_measures GROUP BY complaint_category, category_target_days
ORDER BY breach_pct DESC, complaint_category;

-- @query monthly_complaints
WITH monthly AS (
    SELECT substr(filed_date, 1, 7) AS month, COUNT(*) AS complaints,
           SUM(measurable) AS measurable_cases, SUM(measured_breach) AS breaches
    FROM complaint_measures GROUP BY month
)
SELECT month, complaints, measurable_cases, breaches,
       ROUND(100.0 * breaches / NULLIF(measurable_cases, 0), 2) AS breach_pct,
       ROUND(100.0 * SUM(breaches) OVER w / NULLIF(SUM(measurable_cases) OVER w, 0), 2) AS rolling_3m_breach_pct
FROM monthly WINDOW w AS (ORDER BY month ROWS BETWEEN 2 PRECEDING AND CURRENT ROW)
ORDER BY month;

-- @query complaint_channels
SELECT channel, COUNT(*) AS complaints, SUM(measurable) AS measurable_cases,
       SUM(measured_breach) AS breaches, ROUND(100.0 * AVG(measured_breach), 2) AS breach_pct,
       ROUND(AVG(CASE WHEN measurable = 1 THEN resolution_days END), 2) AS mean_resolution_days
FROM complaint_measures GROUP BY channel ORDER BY complaints DESC;

-- @query repeat_complaints
SELECT c.customer_id, c.customer_segment, COUNT(*) AS complaints,
       SUM(m.measurable) AS measurable_cases, COALESCE(SUM(m.measured_breach), 0) AS measured_breaches,
       MAX(m.filed_date) AS most_recent_filing
FROM complaint_measures m JOIN customers c USING (customer_id)
GROUP BY c.customer_id, c.customer_segment HAVING COUNT(*) >= 2
ORDER BY complaints DESC, measured_breaches DESC, c.customer_id;

-- @query csat_by_sla
-- Descriptive comparison only; no causal relationship is implied.
SELECT CASE measured_breach WHEN 0 THEN 'Within target' ELSE 'Breached target' END AS sla_group,
       COUNT(*) AS measurable_cases, ROUND(AVG(csat_score), 3) AS mean_csat,
       ROUND(100.0 * AVG(csat_score >= 4), 2) AS satisfied_pct
FROM complaint_measures WHERE measurable = 1 GROUP BY measured_breach ORDER BY measured_breach;

-- @query service_review_queue
-- Illustrative case-prioritisation rule, not a fitted risk model.
-- Unknown CSAT/failure remains NULL; absence of complaints is not satisfaction.
WITH service AS (
    SELECT customer_id, COUNT(*) AS complaints, SUM(measurable) AS measurable_cases,
           COALESCE(SUM(measured_breach), 0) AS measured_breaches,
           AVG(CASE WHEN measurable = 1 THEN csat_score END) AS mean_csat
    FROM complaint_measures GROUP BY customer_id
), attempts AS (
    SELECT customer_id, COUNT(*) AS attempts, AVG(status = 'Failed') AS failure_fraction
    FROM eligible_transactions GROUP BY customer_id
), scored AS (
    SELECT s.customer_id, c.customer_segment, s.complaints, s.measurable_cases,
           s.measured_breaches, ROUND(s.mean_csat, 2) AS mean_csat,
           COALESCE(a.attempts, 0) AS attempts,
           ROUND(100.0 * a.failure_fraction, 2) AS failure_pct,
           2*s.complaints + 3*s.measured_breaches
               + CASE WHEN s.mean_csat < 3 THEN 5 ELSE 0 END
               + CASE WHEN a.attempts >= 5 AND a.failure_fraction > 0.10 THEN 3 ELSE 0 END AS review_score
    FROM service s JOIN customers c USING (customer_id) LEFT JOIN attempts a USING (customer_id)
)
SELECT *, DENSE_RANK() OVER (ORDER BY review_score DESC) AS review_rank
FROM scored ORDER BY review_score DESC, customer_id LIMIT 30;
