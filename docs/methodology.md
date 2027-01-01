# Methodology and data dictionary

## Source and grain

This case study analyses the five committed synthetic CSV files, rather than treating the legacy SQLite file as authoritative. The source manifest records their checksums and counts. The historical generator sampled transaction dates, customers and products independently, and assigned complaint status and satisfaction separately from duration. The generator is retained for provenance; its date anchor is fixed at 16 April 2026. Regeneration is optional and writes to a separate directory by default. Exact CSV reproduction across dependency versions is not guaranteed.

| Table | Logical primary key | Other fields and units |
|---|---|---|
| customers | customer_id | full_name (synthetic), age (years), gender, state (including Kuala Lumpur), customer_segment, products_held (pipe-separated IDs), num_products, account_open_date, account_tenure_days (at 2026 snapshot), is_active (0/1, snapshot), monthly_income_myr |
| products | product_id | product_name, product_category, min_balance (MYR), interest_rate (simulated percentage), annual_fee (MYR) |
| transactions | transaction_id | customer_id, product_id, transaction_date, transaction_month, transaction_type, amount_myr (unsigned recorded amount), channel, status (Successful, Failed, Reversed) |
| complaints | complaint_id | customer_id, product_id, complaint_category, filed_date, resolved_date, resolution_days (calendar days), sla_target_days, sla_breached (recorded flag), channel, status (Resolved, Pending, Escalated), csat_score (1–5) |
| sla_targets | complaint_category | sla_target_days (calendar days), priority (simulated label) |

Logical relationships: customers and products each have one-to-many relationships with transactions and complaints; complaint categories map to one SLA target. The analysis database creates unique indexes on the logical keys and customer/date indexes on the event tables. Source CSVs and the legacy SQLite database remain unchanged.

The view `customer_product_holdings` creates one row per customer-product pair by exact delimiter-boundary matching. It is a snapshot bridge, not a historical holding history.

## Observation windows and exclusions

- Historical event window: 2023-01-01 to 2024-12-31 inclusive.
- Customer snapshot: 2026-04-16, inferred from opening date plus recorded tenure; age, income, product holdings, active flag and segment are recorded snapshot attributes.
- Historical customer population: opening date on or before 2024-12-31 (1,691). Segment is treated as an available static label; it may not describe the historical segment.
- Historical transactions and complaint filings: within the event window and on or after the corresponding account opening date. Product ID mismatch against the later holdings snapshot is flagged, not excluded: the dataset cannot establish historical holdings.
- Measurable complaint: an eligible filing recorded as Resolved, with resolution date on/after filing and on/before the cutoff, duration matching the difference of calendar dates, and recorded target matching the category target. Recalculate breach from validated duration and target. Pending and Escalated rows with resolution dates are counted in volume only; status timing is unknown, so no genuine as-of backlog is reported.
- The audit counts are evaluated on raw inputs, before scope filtering, and may overlap. Checks with zero affected rows are reported as well. Exclusions are rules for analysis, not corrections to known true values.

The views in `sql_queries/00_analysis_views.sql` implement these rules. The Python pipeline loads each CSV into a separate local database and runs that file before the analysis queries.

## KPI definitions

| Metric | Numerator / definition | Denominator or window |
|---|---|---|
| Customer share | Customers in a segment | All 2,000 snapshot customers |
| Product penetration | Unique customers holding a product | All snapshot customers, or snapshot customers in the specified segment/location; products need not sum to 100% |
| Eligible attempts | Number of eligible transaction rows | 2023–2024; Successful, Failed, Reversed |
| Success rate | Successful attempts | All eligible attempts |
| Failure rate | Failed attempts only | All eligible attempts; Reversed reported separately |
| Gross successful transaction value | Sum of amount_myr on Successful records | Not net flows, fees or revenue; refunds and other transaction types are unsigned |
| Complaint volume | Eligible complaint filings | All eligible statuses |
| Measurable SLA breach rate | Measurable complaints with resolution days > category target | Measurable resolved cases only; an absent denominator is NULL |
| Mean resolution time | Mean calendar-day duration | Measurable resolved cases |
| Mean CSAT | Mean recorded score | Measurable resolved cases only |
| Satisfaction rate | Measurable complaints scoring 4 or 5 | Measurable resolved cases only |
| Rolling three-month breach rate | Sum of measured breaches over the current and prior two observed months | Sum of measurable cases over those months (weighted, not mean of monthly percentages); first two months have partial windows. All 24 months are present in the source. |
| Complaint-to-attempt ratio | Eligible complaint filings × 1,000 | Eligible attempts recorded against the same product, not matched transactions |
| Observed opening-cohort engagement | Customers with at least one successful transaction in the observation window | Eligible customers in each account opening year; exposure duration varies |
| Early engagement | Customer with at least one success in days 0–29, 30–59, or 60–89 after their opening date | Customers opening within the event window with all 90 calendar days observable, fixed denominator within quarterly cohort |
| 180-day activity | Most recent observed successful transaction; dates 0–179 days before cutoff are within the window | Accounts with at least 180 calendar days of possible exposure; no observed success distinguished from lapsed activity |
| Value concentration | Sum of gross successful amount within a quintile | All eligible customers including zero-value accounts, divided by NTILE(5) with customer ID tie-break |
| Amount review | Mean amount > twice the mean of all eligible successful amounts | Only customers with five or more successful transactions; illustrative threshold only |

### Executive scorecard

Metrics are independently aggregated by customer/segment before joining; complaint and transaction rows must never be directly joined on customer ID (which would multiply events). Let E be the fraction of customers with a success within days 0–89 before the cutoff, among accounts open for the whole 90-day window; R the success fraction among attempts; S the fraction of measurable complaints resolved within SLA; and C the mean measurable CSAT scaled from 1–5 to 0–1 as (mean CSAT − 1) / 4.

Equal-weight score = 25 × E + 25 × R + 25 × S + 25 × C.

Service-weighted sensitivity score = 10 × E + 20 × R + 35 × S + 35 × C.

A missing required component propagates NULL, rather than silently rewarding missing service evidence. Scores are calculated before rounding and ranks use the unrounded scores. No industry benchmark or calibrated risk threshold is implied by the numerical rating.

The separate service review queue uses 2 points per eligible complaint, 3 per measured SLA breach, 5 for observed mean CSAT <3, and 3 for a failure rate above 10% with at least five attempts. Unknown values are not assumed to be positive or negative; they do not trigger those points. The queue ranks customers with complaints for illustrative operational review, not automated decision-making.

## Query execution and verification

The query files use named `-- @query` markers so the Python script can execute each SQL statement independently and export the resulting CSV. The script builds all visualisations from those exported result sets. The source manifest identifies input checksums and the number of analytical queries.

Run `python -m unittest discover -s tests -v` from the repository root. The integration tests check logical keys and referential integrity, verify the customer-product bridge against recorded counts, reconcile the analytical scope and status totals, verify SLA eligibility, validate cohort denominators, and check that scorecard joins do not multiply transactions or complaint filings.

## Interpretation limits

- Relationships in the simulated data arise predominantly from the generator's parameters and random draws; they are not estimates for any bank or population.
- Chronological exclusions and incomplete follow-up can change metric comparisons. Older accounts are observed for a longer period.
- No causal inference is supported. In particular, CSAT was generated independently of breach outcomes.
- Status and product holdings are not historical time series. Observed transaction activity is not customer retention, and no credit-risk, AML, fraud-risk or churn prediction claim is made.
- Service targets are synthetic and expressed in calendar days. They are not regulatory deadlines or an assessment of compliance.
- Product IDs, balances and fees do not provide transaction-level revenue. Gross amounts cannot be used as revenue or profitability measures.
- The scorecard is an example of transparent metric aggregation and weighting, not a tested measure of bank health. Review score differences alongside counts, coverage, and sensitivity to weighting.
