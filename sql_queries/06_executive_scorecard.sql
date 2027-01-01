-- Illustrative operations score; no external benchmarks or validated weights.
-- At-cutoff population, customer segments from later snapshot (assumed static).
-- @query segment_scorecard
WITH activity AS (
    SELECT customer_id, COUNT(*) AS attempts, SUM(status='Failed') AS failures,
           SUM(status='Reversed') AS reversals,
           SUM(status='Successful') AS successes,
           SUM(CASE WHEN status='Successful' THEN amount_myr ELSE 0 END) AS successful_value,
           MAX(CASE WHEN status='Successful' THEN transaction_date END) AS last_success
    FROM eligible_transactions GROUP BY customer_id
), population AS (
    SELECT c.customer_segment, COUNT(*) AS customers,
           SUM(c.tenure_days_at_cutoff>=89) AS exposed_90d,
           SUM(CASE WHEN c.tenure_days_at_cutoff>=89
                     AND julianday(p.end_date)-julianday(a.last_success) BETWEEN 0 AND 89
                    THEN 1 ELSE 0 END) AS engaged_90d,
           SUM(COALESCE(a.attempts,0)) AS attempts,
           SUM(COALESCE(a.failures,0)) AS failures,
           SUM(COALESCE(a.reversals,0)) AS reversals,
           SUM(COALESCE(a.successes,0)) AS successes,
           SUM(COALESCE(a.successful_value,0)) AS successful_value
    FROM eligible_customers c LEFT JOIN activity a USING (customer_id)
    CROSS JOIN analysis_period p GROUP BY c.customer_segment
), service AS (
    SELECT c.customer_segment, COUNT(*) AS complaints,
           SUM(m.measurable) AS measurable_cases,SUM(m.measured_breach) AS breaches,
           AVG(CASE WHEN m.measurable=1 THEN m.csat_score END) AS mean_csat
    FROM complaint_measures m JOIN customers c USING (customer_id) GROUP BY c.customer_segment
), rates AS (
    SELECT p.*,COALESCE(s.complaints,0) AS complaints,COALESCE(s.measurable_cases,0) AS measurable_cases,
           s.breaches,s.mean_csat,
           1.0*p.engaged_90d/NULLIF(p.exposed_90d,0) AS engagement,
           1.0*p.successes/NULLIF(p.attempts,0) AS reliability,
           1.0*s.breaches/NULLIF(s.measurable_cases,0) AS breach_fraction
    FROM population p LEFT JOIN service s USING (customer_segment)
), scores AS (
    SELECT *,25*engagement AS score_engagement,25*reliability AS score_reliability,
           25*(1-breach_fraction) AS score_sla,25*(mean_csat-1)/4 AS score_csat
    FROM rates
), totals AS (
    SELECT *,score_engagement+score_reliability+score_sla+score_csat AS composite
    FROM scores
)
SELECT customer_segment,customers,exposed_90d,engaged_90d,attempts,failures,reversals,successes,
       ROUND(successful_value,2) AS successful_value_myr,complaints,measurable_cases,breaches,
       ROUND(100*engagement,2) AS engagement_90d_pct,ROUND(100*reliability,2) AS success_pct,
       ROUND(100*failures/NULLIF(attempts,0.0),2) AS failure_pct,
       ROUND(100*breach_fraction,2) AS breach_pct,ROUND(mean_csat,3) AS mean_csat,
       ROUND(score_engagement,2) AS score_engagement,ROUND(score_reliability,2) AS score_reliability,
       ROUND(score_sla,2) AS score_sla,ROUND(score_csat,2) AS score_csat,
       ROUND(composite,2) AS composite_score,
       CASE WHEN composite IS NOT NULL THEN RANK() OVER (ORDER BY composite DESC NULLS LAST) END AS segment_rank,
       -- Sensitivity: service-weighted scenario (10/20/35/35%).
       ROUND(0.4*score_engagement+0.8*score_reliability+1.4*score_sla+1.4*score_csat,2) AS service_weighted_score
FROM totals ORDER BY composite DESC NULLS LAST,customer_segment;

-- @query monthly_scorecard
WITH RECURSIVE calendar(month) AS (
    SELECT date(start_date,'start of month') FROM analysis_period
    UNION ALL SELECT date(month,'+1 month') FROM calendar CROSS JOIN analysis_period
    WHERE month < date(end_date,'start of month')
), txn AS (
    SELECT transaction_month AS month,COUNT(*) AS attempts,SUM(status='Successful') AS successes,
           SUM(status='Failed') AS failures,
           SUM(CASE WHEN status='Successful' THEN amount_myr ELSE 0 END) AS successful_value
    FROM eligible_transactions GROUP BY month
), service AS (
    SELECT substr(filed_date,1,7) AS month,COUNT(*) AS complaints,SUM(measurable) AS measurable_cases,
           SUM(measured_breach) AS breaches
    FROM complaint_measures GROUP BY month
)
SELECT substr(c.month,1,7) AS month,COALESCE(t.attempts,0) AS attempts,
       COALESCE(t.successes,0) AS successes,ROUND(COALESCE(t.successful_value,0),2) AS successful_value_myr,
       ROUND(100.0*t.failures/NULLIF(t.attempts,0),2) AS failure_pct,
       COALESCE(s.complaints,0) AS complaints,COALESCE(s.measurable_cases,0) AS measurable_cases,
       s.breaches,ROUND(100.0*s.breaches/NULLIF(s.measurable_cases,0),2) AS breach_pct
FROM calendar c LEFT JOIN txn t ON substr(c.month,1,7)=t.month
LEFT JOIN service s ON substr(c.month,1,7)=s.month ORDER BY c.month;
