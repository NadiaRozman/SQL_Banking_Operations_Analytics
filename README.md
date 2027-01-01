# Retail Banking Operations Analytics: A SQL Case Study

## Background and objective

Working in digital banking operations gave me an appreciation of how customer experience, transaction reliability and service performance are connected. A transaction failure may result in a complaint, a delayed resolution may affect a customer's experience, and recurring issues can help identify where operational processes need further investigation.

I wanted to explore how data from these different areas could be brought together to support day-to-day operational monitoring and performance reporting. For this project, I used a synthetic Malaysian retail banking dataset and SQLite to investigate customer and product portfolios, transaction activity, complaint service levels and observed customer engagement.

The focus is on using SQL to answer operational questions, defining meaningful performance indicators and interpreting the results within the limitations of the available data. Python is used to load the data, execute the SQL queries, validate the results and produce the visualisations.

## Data and analytical scope

The original simulated dataset comprises five tables:

| Table | Grain | Source records |
|---|---|---:|
| Customers | One customer profile | 2,000 |
| Products | One product in the catalogue | 10 |
| Transactions | One recorded transaction attempt | 18,000 |
| Complaints | One recorded complaint filing | 1,200 |
| SLA targets | One service target per complaint category | 8 |

The transaction and complaint observation period is **1 January 2023 to 31 December 2024**. Customer attributes, product holdings, recorded active flags and tenure refer to a separate snapshot dated **16 April 2026**, inferred from the account opening dates and the recorded tenure fields.

All data is synthetic. It contains no actual bank records and does not represent the performance of any institution, including my previous employer.

### Data quality and preparation

Before calculating KPIs, I compared the dates, identifiers, status fields and service targets across the source tables. The audit identified several important inconsistencies in the original simulation.

| Audit finding | Affected records | Treatment |
|---|---:|---|
| Accounts opened after the 2024 observation period | 309 / 2,000 | Excluded from the historical customer population |
| Transactions dated before account opening | 5,154 / 18,000 | Excluded from historical transaction metrics |
| Complaints dated before account opening | 355 / 1,200 | Excluded from historical complaint metrics |
| Transactions with a product absent from the later holdings snapshot | 14,119 / 18,000 | No historical ownership inferred |
| Non-resolved complaints with a recorded resolution date | 487 / 1,200 | Excluded from resolution, SLA and CSAT metrics |
| Recorded resolution duration inconsistent with dates | 9 / 1,200 | Excluded from service performance metrics |

These audit counts refer to the original tables and may overlap. The source data and original database are preserved. Instead of inventing corrected dates or statuses, I created analytical views with explicit eligibility rules.

This leaves **1,691 customers** eligible at the end of the observation period, **12,846 transaction attempts** and **845 complaint filings**. Of the complaint filings, **502** are recorded as resolved and have internally consistent resolution dates and targets. These form the denominator for SLA and CSAT metrics.

The later customer snapshot is used separately for portfolio analysis. When customer segments are used to group historical events, they are treated as static labels for the simulation; historical segment membership is not available.

[Full audit results](outputs/data_quality.csv) · [Analytical record counts](outputs/analysis_scope.csv) · [Methodology and KPI definitions](docs/methodology.md)

## Findings

### 1. Understanding the customer portfolio

![Customer segment distribution and average products held](assets/01_customer_segmentation.png)

The Mass segment represents 55.5% of the 2,000-customer snapshot. On average, these customers hold 1.91 products, compared with 2.96 for Affluent customers.

| Segment | Customers | Share | Average products |
|---|---:|---:|---:|
| Mass | 1,110 | 55.50% | 1.91 |
| Mass Affluent | 485 | 24.25% | 1.93 |
| Affluent | 300 | 15.00% | 2.96 |
| Private Banking | 105 | 5.25% | 2.81 |

From an operations perspective, the distribution helps place segment-level metrics in context. A greater number of complaints in the Mass segment, for example, may simply reflect its larger customer base rather than weaker service.

The difference in products held provides a starting point for examining product adoption. However, higher product holdings were explicitly built into the synthetic generator for Affluent and Private Banking customers. The pattern therefore demonstrates the analytical approach rather than independently establishing a relationship between customer income and product adoption.

The recorded active flag is also a snapshot attribute, not a measured retention outcome.

[SQL queries](sql_queries/01_customer_segmentation.sql) · [Segment profile](outputs/segment_profile.csv) · [Product holding distribution](outputs/holdings_distribution.csv)

### 2. Transaction activity and channel reliability

![Monthly transaction attempts and channel failure rates](assets/02_transaction_analysis.png)

Of 12,846 eligible attempts, 11,935 were successful, 650 failed and 261 were reversed. The failure rate was 5.06%, while the success rate was 92.91%. Successful records had a combined gross transaction amount of approximately RM5.73 million.

Mobile App and Online Banking together accounted for 8,297 attempts (64.59% of eligible records).

| Channel | Attempts | Failed | Failure rate |
|---|---:|---:|---:|
| Mobile App | 4,432 | 214 | 4.83% |
| Online Banking | 3,865 | 209 | 5.41% |
| Branch | 1,934 | 96 | 4.96% |
| Call Centre | 1,579 | 78 | 4.94% |
| ATM | 1,036 | 53 | 5.12% |

Online Banking recorded the highest failure rate, although the differences between channels are small. Mobile App had a slightly higher absolute failure count because it handled more activity. Looking at both the rate and its numerator gives a more useful view of channel performance than ranking on failure rate alone.

Monthly eligible transaction counts rise towards the end of the observation period. Part of this pattern may reflect the increasing number of accounts eligible to transact as accounts opened, rather than growth in activity per customer.

I also included an illustrative customer-level transaction amount screen for accounts with at least five successful transactions and a mean amount greater than twice the overall mean. This identifies records for exploratory review; it is not a fraud detection or anti-money-laundering model.

The unfiltered source would have produced 18,000 attempts, a failure rate of 4.98% and gross successful value of RM7.99 million. Applying the chronology rule reduces the eligible volume and value substantially but changes the failure rate only slightly. The comparison illustrates why checking metric eligibility matters, particularly for volume and amount-based reporting. See the [scope sensitivity results](outputs/scope_sensitivity.csv).

Gross successful amount is a measure of recorded transaction activity. The source contains no signed ledger, fees collected, interest income or cost of funds, so it cannot establish revenue or profitability.

[SQL queries](sql_queries/02_transaction_analysis.sql) · [Monthly activity](outputs/monthly_transactions.csv) · [Channel performance](outputs/channel_performance.csv) · [Amount review](outputs/amount_review.csv)

### 3. Complaint management and SLA performance

![SLA breach rates by category and CSAT by SLA outcome](assets/03_complaints_sla.png)

Service-level agreements (SLAs) help an operations team monitor whether complaints are resolved within their defined service targets. The simulation assigns a target of between one and ten calendar days to each category.

Among the 845 temporally eligible complaints, 507 were recorded as resolved. Five of those did not have internally consistent resolution information, leaving 502 cases suitable for SLA measurement.

Of these, 120 exceeded their category-specific target, giving a measured breach rate of **23.90%**.

Transaction Disputes had the highest measured breach rate (26 of 65 cases, or 40.00%), while Fraud Reports had the shortest simulated target (one day), with 15 of 59 cases breaching the target.

A potential next step for an operations team would be to review the workflow for Transaction Disputes, looking at escalation routes, information required for investigation and handoffs between teams. The synthetic data does not contain these details, so it would be inappropriate to attribute the breaches to a specific process failure.

#### Does meeting the SLA correspond to better satisfaction?

| Measured SLA outcome | Cases | Mean CSAT (1–5) | CSAT of 4 or 5 |
|---|---:|---:|---:|
| Within target | 382 | 3.691 | 62.57% |
| Breached target | 120 | 3.800 | 69.17% |

In this dataset, the group that breached its target recorded slightly higher mean satisfaction. The result does not support the assumption that breaching the SLA consistently reduces CSAT.

This is an important limitation of the simulation: satisfaction scores were generated independently of resolution performance. Even in real operational data, a descriptive comparison alone would not demonstrate that speed caused a change in satisfaction. Complaint complexity, resolution quality and other customer circumstances could also matter.

The analysis includes a customer-level service review queue based on repeated complaints, measured breaches, low observed CSAT and failure rates. The points and thresholds are illustrative, not a validated risk prediction model. Missing CSAT is retained as unknown rather than interpreted as perfect satisfaction.

[SQL queries](sql_queries/03_complaints_sla.sql) · [Complaint categories](outputs/complaint_categories.csv) · [CSAT comparison](outputs/csat_by_sla.csv) · [Service review queue](outputs/service_review_queue.csv)

### 4. Cohort analysis and observed customer engagement

![Early transaction engagement across acquisition cohorts and transaction value concentration](assets/04_cohort_retention.png)

Customer retention is difficult to measure from a single account snapshot. Without repeated customer status observations or account closure dates, the dataset cannot establish a churn rate or demonstrate that one cohort retained better than another.

I instead examined successful transaction activity during the first 90 days after account opening. Only customers whose accounts opened within the observation period and had the full 90-day follow-up were included. Each quarterly cohort has a fixed denominator across three consecutive 30-day windows.

The proportions with at least one successful transaction vary across cohorts. For example, the 2024 Q1 cohort recorded observed engagement of 25.0%, 32.35% and 44.12% across the three windows (68 customers). The 2024 Q4 cohort has only four eligible customers and is too small for a meaningful comparison.

I also examined the recency of successful transactions at the end of the observation period:

| Observed activity status | Customers |
|---|---:|
| At least one success in the last 180 days | 1,355 |
| Last observed success more than 179 days ago | 193 |
| No successful transaction observed in the dataset, with sufficient exposure | 3 |
| Account open for fewer than 180 observed days | 140 |

An operations team could use these categories to design a customer engagement review, recognising that a lack of recorded activity does not necessarily mean an account has closed or a customer has left.

The value concentration analysis also showed that the highest-value quintile (339 of 1,691 eligible customers) contributed **43.29%** of gross successful transaction value. This indicates concentration within the sample but does not support the assumption that the top fifth contributes 80% of value.

[SQL queries](sql_queries/04_cohort_retention.sql) · [Early engagement](outputs/early_engagement.csv) · [Activity status](outputs/dormancy.csv) · [Value concentration](outputs/value_concentration.csv)

### 5. Product adoption and service demand

![Product penetration in the customer snapshot and complaint-to-attempt ratios](assets/06_product_performance.png)

The product holdings field contains multiple product IDs in a single string. I created a logical customer-product bridge in SQLite to enable one-to-many analysis and calculate product penetration with the correct customer denominator.

The Classic Credit Card had the highest recorded penetration (455 customers, or 22.75%), although penetration was closely distributed across the ten simulated products. This is consistent with the generator's random product assignments.

Separately, the Business Current Account had the highest historical complaint-to-attempt ratio, with 108 eligible complaints and 1,300 eligible attempts (83.08 complaints per 1,000 attempts). Fixed Deposit 12M followed with 79.81 per 1,000.

The ratio helps illustrate how an analyst could account for differences in product activity when comparing service demand. However, the complaints and transactions are separate event streams, not linked records. The product IDs were independently generated, and the later holdings snapshot cannot establish which products were held at the time of an event. These ratios are not the probability that a transaction causes a complaint.

[SQL queries](sql_queries/05_product_performance.sql) · [Product adoption](outputs/product_adoption.csv) · [Complaint-to-attempt ratio](outputs/product_complaint_ratio.csv) · [Segment affinity](outputs/segment_affinity.csv)

### 6. Executive operations scorecard

![Illustrative segment scorecard and service weighting sensitivity](assets/05_executive_scorecard.png)

To bring the analyses together, I developed a segment-level operations scorecard combining four performance dimensions:

- **Observed engagement:** customers with at least one successful transaction in the final 90 days, among customers with a full 90-day exposure.
- **Transaction reliability:** successful transactions as a proportion of eligible attempts.
- **Service timeliness:** measurable resolved complaints that did not exceed their SLA.
- **Customer satisfaction:** mean CSAT, scaled from its 1–5 range.

Each dimension contributes up to 25 points, with a total score out of 100. Transaction and complaint metrics are aggregated separately before joining to the customer population to prevent duplicated counts.

| Segment | Customers | 90-day engagement | Success rate | SLA breach rate (measurable n) | Mean CSAT | Score /100 |
|---|---:|---:|---:|---:|---:|---:|
| Affluent | 245 | 66.67% | 93.58% | 26.03% (73) | 3.96 | 77.05 |
| Mass Affluent | 414 | 66.75% | 92.87% | 21.01% (119) | 3.71 | 76.56 |
| Private Banking | 91 | 61.80% | 93.44% | 28.13% (32) | 3.84 | 74.55 |
| Mass | 941 | 62.96% | 92.70% | 24.10% (278) | 3.64 | 74.41 |

The scores are close and should be interpreted alongside their component metrics and underlying sample sizes. Private Banking, for instance, has only 32 measurable complaint cases. A small change in the number of breaches could materially affect its score.

I also tested a service-weighted alternative (10% engagement, 20% reliability, 35% SLA and 35% CSAT). It preserved the ordering in this dataset, but the scores changed. The weights are analyst-selected for demonstration and not calibrated to institutional targets, so the scorecard is an illustrative monitoring framework rather than an overall bank health rating.

[SQL queries](sql_queries/06_executive_scorecard.sql) · [Segment scorecard](outputs/segment_scorecard.csv) · [Monthly KPI output](outputs/monthly_scorecard.csv)

## Applying the findings to an operations workflow

If this were a live operations review, I would start by validating the quality of the source data and confirming the KPI definitions with the relevant teams. The analysis suggests three useful follow-up questions:

| Observed pattern in the simulation | Operational follow-up |
|---|---|
| Transaction Disputes have the highest measured breach rate | Review case-level processing stages and compare the findings with complaint complexity and service targets. |
| Digital channels account for most attempts, with similar failure rates | Monitor both channel-specific rates and absolute failure volumes; investigate error codes and incident data. |
| Some customers have no observed successful transaction in the latest 180 days | Confirm account status and activity coverage before designing any re-engagement initiative. |

These are examples of how analytical results might inform investigation, rather than recommendations about a real bank.

## Technical approach and repository

The analysis uses SQLite CTEs, joins at controlled grains, conditional aggregation, date arithmetic, window functions (`LAG`, `NTILE`, `RANK`, rolling sums), null-safe denominators and a logical product bridge. All 28 analytical queries are executed programmatically and saved as CSVs; the charts are generated from those same results.

```text
data/                 Original synthetic CSVs, legacy SQLite file and generator
sql_queries/
  00_analysis_views.sql    Analytical population, event and SLA views
  01_customer_segmentation.sql
  02_transaction_analysis.sql
  03_complaints_sla.sql
  04_cohort_retention.sql
  05_product_performance.sql
  06_executive_scorecard.sql
notebooks/analysis.py Reproducible analysis and chart pipeline
outputs/              Query result CSVs, data quality audit and source manifest
assets/               Generated figures
docs/methodology.md   Data dictionary, cohort and KPI definitions, limitations
tests/test_analysis.py Integration checks and reconciliation tests
requirements.txt      Python dependencies
```

### Reproduce the analysis

The main analysis was tested with Python 3.12, SQLite 3.55, pandas 2.2.3 and Matplotlib 3.10.8. Python 3.11+ and SQLite 3.30+ are recommended. The original CSVs are the source of truth; there is no need to generate new data or download from an external service.

```bash
git clone https://github.com/NadiaRozman/SQL_Banking_Operations_Analytics.git
cd SQL_Banking_Operations_Analytics

python -m venv .venv
# macOS/Linux: source .venv/bin/activate
# Windows: .venv\Scripts\activate
pip install -r requirements.txt

python notebooks/analysis.py
python -m unittest discover -s tests -v
```

The pipeline constructs a separate `build/banking_analysis.db`, publishes query outputs in `outputs/` and updates the figures in `assets/`. To explore SQL interactively, open `build/banking_analysis.db` in DB Browser for SQLite or DBeaver and run individual statements from the query files. The original `data/banking.db` does not contain the new analytical views; it is retained for provenance.

The [source manifest](outputs/source_manifest.json) records the analysis scope, row counts and SHA-256 checksums of the input CSVs. The [methodology](docs/methodology.md) provides metric definitions and the reasoning behind the exclusions.

To regenerate an optional historical-style simulation separately, install the [generator dependencies](requirements-generator.txt) and run `python data/generate_dataset.py`. This is not required for reproducing the published outputs, which use the committed source CSVs. The generator writes to `build/generated/` by default.

## Limitations

The source is a randomly generated case study, with intentional patterns and structural limitations. It lacks historical customer attributes, account closure dates, product holding history, signed cash flows, service processing stages and transaction-to-complaint linkage. The date filters also change the analytical population and may introduce selection effects.

The project illustrates a repeatable SQL analysis and the importance of validating metric definitions before reporting performance. It does not establish actual banking performance, customer churn, profitability, fraud risk or regulatory compliance.

## Author

Nadia Rozman · [GitHub](https://github.com/NadiaRozman) · [LinkedIn](https://www.linkedin.com/in/nadia-rozman-4b4887179/)

