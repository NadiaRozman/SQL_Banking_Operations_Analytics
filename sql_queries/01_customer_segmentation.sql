-- Customer portfolio snapshot (2026-04-16), not the 2024 observation period.
-- @query segment_profile
SELECT customer_segment, COUNT(*) AS customers,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS share_pct,
       ROUND(AVG(monthly_income_myr), 0) AS mean_income_myr,
       ROUND(AVG(num_products), 2) AS mean_products,
       SUM(is_active) AS recorded_active_customers,
       ROUND(100.0 * AVG(is_active), 2) AS recorded_active_pct
FROM customers GROUP BY customer_segment ORDER BY customers DESC;

-- @query geography
SELECT state AS location, COUNT(*) AS customers,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS share_pct,
       ROUND(AVG(num_products), 2) AS mean_products
FROM customers GROUP BY state ORDER BY customers DESC, state;

-- @query age_bands
SELECT customer_segment,
       CASE WHEN age < 30 THEN '21-29' WHEN age < 40 THEN '30-39'
            WHEN age < 50 THEN '40-49' WHEN age < 60 THEN '50-59' ELSE '60+' END AS age_band,
       COUNT(*) AS customers, ROUND(AVG(num_products), 2) AS mean_products
FROM customers GROUP BY customer_segment, age_band ORDER BY customer_segment, age_band;

-- @query holdings_distribution
SELECT num_products, COUNT(*) AS customers,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS share_pct
FROM customers GROUP BY num_products ORDER BY num_products;

-- @query snapshot_tenure
SELECT CASE WHEN account_tenure_days < 365 THEN '<1 year'
            WHEN account_tenure_days < 1095 THEN '1-<3 years'
            WHEN account_tenure_days < 1825 THEN '3-<5 years' ELSE '5+ years' END AS tenure_band,
       COUNT(*) AS customers, ROUND(AVG(num_products), 2) AS mean_products,
       ROUND(100.0 * AVG(is_active), 2) AS recorded_active_pct
FROM customers GROUP BY tenure_band
ORDER BY MIN(account_tenure_days);
