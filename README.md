# Retail Banking Operations Analysis: Customer Activity and Service Performance

## Background and objective

One of the challenges in banking operations is understanding where recurring operational issues originate and how they affect the customer experience. Transaction activity, complaint volumes and service-level performance provide different perspectives on the same operation, but their value depends on how the underlying data and performance indicators are defined.

Having worked in digital banking operations, I wanted to explore how customer, transaction and complaint data could be analysed together to support operational monitoring, customer engagement analysis and service performance reporting.

Through this project, I applied the data analysis and SQL skills I learnt during my data science bootcamp to a practical question within retail banking.

## Data source and scope

I analysed a synthetic Malaysian retail banking dataset generated using Python. The dataset consists of five tables:

- 2,000 customer records
- 10 banking products
- 18,000 transaction attempts
- 1,200 complaint filings
- 8 complaint category-specific service-level agreement (SLA) targets

Transactions and complaints cover the period from 1 January 2023 to 31 December 2024. Customer characteristics and product holdings originate from a separate simulated snapshot dated 16 April 2026, inferred from the account opening dates and recorded tenure.

The dataset contains no actual bank or customer records. It was designed to demonstrate an analytical workflow within a simulated banking environment, and the findings should not be interpreted as representative of any financial institution.

### Data validation and analytical population

Before examining operational performance, I assessed the consistency of customer, transaction and complaint records.

The validation identified several discrepancies, including transactions occurring before account opening and complaints recorded as unresolved despite containing resolution dates.

| Data quality finding | Affected records |
|---|---:|
| Accounts opened after the observation period | 309 |
| Transactions dated before account opening | 5,154 |
| Complaints dated before account opening | 355 |
| Transactions associated with products absent from the later holdings snapshot | 14,119 |
| Non-resolved complaints containing a resolution date | 487 |
| Complaint resolution durations inconsistent with recorded dates | 9 |

These counts refer to the original source tables and may overlap.

Rather than adjusting the source records, I used SQL views to define which observations could be included in each analysis.

This resulted in a historical analytical population of 1,691 customers, 12,846 eligible transaction attempts and 845 eligible complaint filings. Of these complaint filings, 502 were recorded as resolved and contained consistent resolution information suitable for measuring SLA performance and customer satisfaction.

The separate customer snapshot remains useful for examining the product portfolio, but it cannot establish historical product ownership or account status.

## Findings

### 1. Understanding the customer portfolio

![Customer distribution and average product holdings by segment](assets/01_customer_segmentation.png)

The Mass segment accounted for the largest proportion of the customer snapshot, representing 55.5% of the 2,000 customers.

| Customer segment | Customers | Share | Average products held |
|---|---:|---:|---:|
| Mass | 1,110 | 55.50% | 1.91 |
| Mass Affluent | 485 | 24.25% | 1.93 |
| Affluent | 300 | 15.00% | 2.96 |
| Private Banking | 105 | 5.25% | 2.81 |

Understanding the distribution of the customer population is important when interpreting operational volumes. A segment generating more transactions or complaints may simply have a larger customer base, rather than exhibiting disproportionately high activity or service issues.

Affluent customers held more products on average than Mass customers. However, higher product holdings among Affluent and Private Banking customers were built into the simulation. The result illustrates how portfolio characteristics can be examined using SQL, rather than independently establishing a relationship between customer segment and product adoption.

### 2. Transaction activity and channel reliability

![Monthly eligible transaction attempts and channel failure rates](assets/02_transaction_analysis.png)

Of the 12,846 eligible transaction attempts, 11,935 were successful, 650 failed and 261 were reversed. Successful transactions represented 92.91% of eligible attempts and had a combined gross recorded value of approximately RM5.73 million.

Mobile App and Online Banking together accounted for 8,297 attempts, representing 64.59% of the eligible transaction activity.

| Channel | Attempts | Failed | Failure rate |
|---|---:|---:|---:|
| Mobile App | 4,432 | 214 | 4.83% |
| Online Banking | 3,865 | 209 | 5.41% |
| Branch | 1,934 | 96 | 4.96% |
| Call Centre | 1,579 | 78 | 4.94% |
| ATM | 1,036 | 53 | 5.12% |

Online Banking recorded the highest failure rate, although differences between channels were relatively small. Mobile App had the highest absolute number of failures because it handled more activity.

From an operational perspective, both the number and proportion of failed transactions are relevant when assessing the scale of an issue. A heavily used channel may require more investigation even when its failure rate is comparatively low.

I also compared transaction metrics before and after applying the account-opening eligibility rule.

| Metric | Original transaction records | Eligible transaction records |
|---|---:|---:|
| Attempts | 18,000 | 12,846 |
| Failure rate | 4.98% | 5.06% |
| Gross successful transaction value | RM7.99 million | RM5.73 million |

The eligibility rule materially reduced the observed transaction volume and value while having a relatively small effect on the failure rate. This highlights why data validation is especially important when reporting operational volumes and transaction amounts.

Gross successful transaction value describes recorded activity, not revenue or profitability. The source does not include signed cash flows, collected fees, interest income or associated costs. Monthly changes in eligible volume may also reflect a growing eligible account population rather than increased activity per customer.

### 3. Case study: Identifying complaint categories for operational review

![SLA breach rates by complaint category and customer satisfaction by SLA outcome](assets/03_complaints_sla.png)

To explore how complaint records could inform a service performance review, I examined resolution against the category-specific SLA targets.

Of the 845 eligible complaint filings, 507 were recorded as resolved. Five had inconsistent resolution information, leaving 502 measurable resolved cases. Among those cases, 120 exceeded their target, giving an overall measured breach rate of 23.90%.

Transaction Disputes recorded the highest measured breach rate.

| Complaint category | Measurable cases | SLA breaches | Breach rate |
|---|---:|---:|---:|
| Transaction Dispute | 65 | 26 | 40.00% |
| Fraud Report | 59 | 15 | 25.42% |
| Loan Statement Error | 67 | 16 | 23.88% |
| Account Access | 48 | 11 | 22.92% |
| Incorrect Charges | 70 | 16 | 22.86% |
| Card Blocked / Lost | 66 | 15 | 22.73% |
| Online Banking Issue | 66 | 11 | 16.67% |
| Poor Service | 61 | 10 | 16.39% |

Based on these observations, Transaction Disputes would be an appropriate starting point for a simulated operational review. I would explore whether delayed cases required additional information, involved complex investigations or passed through multiple operational teams.

The dataset does not contain case processing histories or escalation details, so it cannot establish the reasons for individual delays. Its SLA targets are also simulated service targets, not regulatory deadlines.

I subsequently examined whether meeting the SLA corresponded to higher recorded customer satisfaction (CSAT).

| SLA outcome | Measurable cases | Mean CSAT (1–5) | CSAT of 4 or 5 |
|---|---:|---:|---:|
| Within target | 382 | 3.691 | 62.57% |
| Breached target | 120 | 3.800 | 69.17% |

Interestingly, the group that breached its target had a slightly higher mean CSAT score. The results do not support the expectation that SLA breaches consistently correspond to lower satisfaction.

This reflects an important limitation of the synthetic dataset: satisfaction scores were generated independently of resolution performance. Even with real operational data, complaint complexity, resolution quality and customer circumstances would need to be considered before attributing changes in satisfaction to resolution speed.

### 4. Examining customer engagement over time

![Observed transaction engagement by account-opening cohort and transaction value concentration](assets/04_cohort_retention.png)

Customer retention is difficult to establish from a single account snapshot. Without historical account status or closure dates, I could not determine whether customers had remained with or left the bank.

I therefore examined successful transaction activity in the first 90 days following account opening. Customers were grouped by acquisition quarter, with only accounts having the full 90-day observation period included in the cohort comparison.

For example, among the 68 customers who opened accounts during the first quarter of 2024, 25.00% recorded at least one successful transaction in days 0–29, 32.35% in days 30–59 and 44.12% in days 60–89.

The cohort for the fourth quarter of 2024 contained only four eligible customers and was too small for a meaningful comparison.

I also examined the recency of successful transactions at the end of the observation window.

| Observed transaction activity | Customers |
|---|---:|
| Successful transaction within the last 180 days | 1,355 |
| Last observed success more than 179 days ago | 193 |
| No successful transaction observed, with sufficient exposure | 3 |
| Fewer than 180 observable days | 140 |

These distinctions are relevant when investigating potentially inactive accounts. Customers without recent recorded activity may warrant further review, although account status and the completeness of transaction data would need to be confirmed before considering any customer engagement initiative.

The analysis also examined transaction value concentration. The highest-value customer quintile contributed 43.29% of gross successful transaction value, illustrating that an assumed 80/20 distribution should be checked against the underlying data.

### 5. Exploring product adoption and service demand

![Product penetration and historical complaint-to-transaction attempt ratios](assets/06_product_performance.png)

The customer data recorded multiple product holdings within a single field. I developed a logical customer-product relationship in SQLite to analyse product adoption using the appropriate customer denominator.

The Classic Credit Card had the highest recorded penetration, held by 455 customers (22.75%). However, recorded penetration was relatively similar across the ten products, consistent with the simulation's random product assignments.

I separately examined historical complaint volumes relative to transaction activity.

The Business Current Account had the highest recorded ratio, with 108 eligible complaints and 1,300 eligible transaction attempts (83.08 complaints per 1,000 attempts). Fixed Deposit 12M followed at 79.81 complaints per 1,000 attempts.

In practice, comparing service demand relative to product activity could help identify products for further operational investigation. However, the complaint and transaction records are not linked to individual events, and the later customer holdings snapshot cannot establish historical ownership.

These ratios describe the relative volume of two recorded event streams. They do not establish the likelihood of a transaction generating a complaint.

## Additional exploratory analysis: Executive operations scorecard

As an extension of the operational analysis, I explored how several performance indicators could be summarised at customer-segment level.

The illustrative scorecard considers four equally weighted dimensions:

- Observed transaction engagement in the final 90 days, among customers with sufficient exposure.
- Transaction success rate.
- Resolution within the defined SLA among measurable cases.
- Mean customer satisfaction, scaled from its 1–5 range.

![Comparison of segment operations scores and weighting sensitivity](assets/05_executive_scorecard.png)

| Customer segment | 90-day engagement | Success rate | SLA breach rate | Measurable complaints | Score /100 |
|---|---:|---:|---:|---:|---:|
| Affluent | 66.67% | 93.58% | 26.03% | 73 | 77.05 |
| Mass Affluent | 66.75% | 92.87% | 21.01% | 119 | 76.56 |
| Private Banking | 61.80% | 93.44% | 28.13% | 32 | 74.55 |
| Mass | 62.96% | 92.70% | 24.10% | 278 | 74.41 |

I aggregated transaction and complaint metrics separately before bringing them together at segment level to avoid duplicating events when joining tables.

The differences between the composite scores were small. Private Banking, for example, had only 32 measurable complaint cases, so a small change in the number of breaches could affect its score.

I also examined an alternative service-weighted scorecard, allocating 10% to engagement, 20% to transaction reliability, 35% to SLA performance and 35% to CSAT. The ranking remained the same, although the scores changed.

The scorecard demonstrates how performance indicators could be combined for operational reporting. Its weights are illustrative and are not calibrated against real institutional objectives or validated as a measure of bank health.

## Relevance to banking operations and operational performance

The main contribution of this project is developing a structured and repeatable approach to assessing operational performance across several related areas of banking.

The findings demonstrate how customer, transaction and complaint information could support the following activities:

| Operational activity | Application of the analysis |
|---|---|
| Customer portfolio assessment | Understanding customer distribution and recorded product holdings |
| Transaction monitoring | Examining activity, failure rates and reliability across channels |
| Service performance monitoring | Comparing complaint resolution against category-specific SLA targets |
| Complaint investigation | Identifying categories and customer cases for further operational review |
| Customer engagement analysis | Examining transaction activity and periods of inactivity |
| Performance reporting | Bringing multiple operational KPIs into a segment-level scorecard |

For an actual operational review, I would use validated transaction and complaint records alongside incident logs, account status histories, case processing details and feedback from the relevant operational teams.

These additional sources would help distinguish potential process issues from changes in customer activity, account coverage or the quality of the recorded data.

## Future analysis

With access to more comprehensive and longitudinal operational data, I would be interested in investigating the following questions:

- Which transaction failure reasons contribute most to recurring operational incidents?
- Which stages of the complaint resolution process account for delays?
- How do complaint complexity and resolution quality relate to customer satisfaction?
- How does transaction engagement develop over time following account opening?
- Which indicators precede actual account inactivity or closure?

These investigations would require additional information, including transaction error codes, historical account and product status, complaint handling stages, customer feedback and documented account closure events.

## Project files

| File | Description |
|---|---|
| [00 - Analytical Views](sql_queries/00_analysis_views.sql) | Data eligibility, transaction and complaint scope, and customer-product relationships |
| [01 - Customer Segmentation](sql_queries/01_customer_segmentation.sql) | Customer profiles, geographic distribution and product holdings |
| [02 - Transaction Analysis](sql_queries/02_transaction_analysis.sql) | Transaction trends, channel reliability and exploratory transaction amount screening |
| [03 - Complaints and SLA Analysis](sql_queries/03_complaints_sla.sql) | Complaint categories, resolution targets, CSAT and service review queue |
| [04 - Cohort and Engagement Analysis](sql_queries/04_cohort_retention.sql) | Observed acquisition-cohort engagement, recency and value concentration |
| [05 - Product Performance](sql_queries/05_product_performance.sql) | Product penetration, customer-product relationships and relative service demand |
| [06 - Executive Operations Scorecard](sql_queries/06_executive_scorecard.sql) | Segment-level KPI reporting and sensitivity to alternative weighting |
| [Analysis Pipeline](notebooks/analysis.py) | SQLite database preparation, query execution, CSV exports and figure generation |
| [Methodology and KPI Definitions](docs/methodology.md) | Data dictionary, analytical scope, metric definitions and interpretation limitations |
| [Validation Tests](tests/test_analysis.py) | Integration tests and reconciliation of analytical results |

Selected analytical results are available in the [outputs](outputs/) directory, while the visualisations are available in the [assets](assets/) directory.

The input data checksums and analytical scope are recorded in the [source manifest](outputs/source_manifest.json).

### Reproducing the analysis

The workflow was tested using Python 3.12, pandas 2.2.3, SQLite 3.55 and Matplotlib 3.10.8.

Install the required dependencies:

```bash
python -m pip install -r requirements.txt
```

Run the analysis and validation tests from the repository root:

```bash
python notebooks/analysis.py
python -m unittest discover -s tests -v
```

The analysis pipeline loads the committed synthetic CSV files, creates a local SQLite analytical database in `build/banking_analysis.db`, executes the SQL queries and regenerates the result tables and figures.

The original synthetic data generator is retained in [data/generate_dataset.py](data/generate_dataset.py) for reference. Regenerating the source data is not required to reproduce the published analysis.

---

**Nadia Rozman** | Independent portfolio project, originally developed April 2026

[GitHub](https://github.com/NadiaRozman) · [LinkedIn](https://www.linkedin.com/in/nadia-rozman-4b4887179/)
