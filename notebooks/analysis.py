"""Rebuild the SQLite analysis database, execute SQL and publish tables/figures.

Run from any working directory: python /path/to/repo/notebooks/analysis.py
The original CSVs and banking.db are never modified.
"""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import re
import sqlite3

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.ticker as mtick
import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data"
BUILD = ROOT / "build"
OUTPUT = ROOT / "outputs"
ASSETS = ROOT / "assets"
SQL = ROOT / "sql_queries"
TABLES = ("customers", "products", "transactions", "complaints", "sla_targets")

NAVY, BLUE, TEAL, ORANGE, GRAY = "#182C43", "#4478A1", "#168477", "#B86B3B", "#718096"
plt.rcParams.update({
    "font.family": "DejaVu Sans", "font.size": 10, "axes.titlesize": 12,
    "axes.labelsize": 10, "axes.spines.top": False, "axes.spines.right": False,
    "axes.edgecolor": "#CBD5E1", "axes.labelcolor": NAVY, "text.color": NAVY,
    "xtick.color": NAVY, "ytick.color": NAVY, "figure.facecolor": "white",
    "axes.facecolor": "white", "axes.grid": True, "axes.axisbelow": True,
    "grid.color": "#E5EAF0", "grid.linewidth": 0.7,
})


def build_database() -> sqlite3.Connection:
    BUILD.mkdir(exist_ok=True)
    conn = sqlite3.connect(BUILD / "banking_analysis.db")
    for table in TABLES:
        # CSV source, not the potentially stale prebuilt database.
        pd.read_csv(DATA / f"{table}.csv").to_sql(table, conn, index=False, if_exists="replace")
    for table, key in zip(TABLES, ("customer_id", "product_id", "transaction_id", "complaint_id", "complaint_category")):
        conn.execute(f"CREATE UNIQUE INDEX IF NOT EXISTS pk_{table} ON {table}({key})")
    for table, date_col in (("transactions", "transaction_date"), ("complaints", "filed_date")):
        conn.execute(f"CREATE INDEX IF NOT EXISTS idx_{table}_customer_date ON {table}(customer_id,{date_col})")
    conn.executescript((SQL / "00_analysis_views.sql").read_text())
    return conn


def scalar(conn, query):
    return conn.execute(query).fetchone()[0]


def audit(conn: sqlite3.Connection) -> pd.DataFrame:
    """Count anomalies before exclusions; counts can overlap."""
    checks = [
        ("customers_after_cutoff", "customers", "SELECT COUNT(*) FROM customers WHERE account_open_date > '2024-12-31'", "Exclude from historical population"),
        ("transactions_before_open", "transactions", "SELECT COUNT(*) FROM transactions t JOIN customers c USING(customer_id) WHERE t.transaction_date<c.account_open_date", "Exclude from historical metrics"),
        ("complaints_before_open", "complaints", "SELECT COUNT(*) FROM complaints t JOIN customers c USING(customer_id) WHERE t.filed_date<c.account_open_date", "Exclude from historical metrics"),
        ("transaction_products_not_in_snapshot", "transactions", "SELECT COUNT(*) FROM transactions t JOIN customers c USING(customer_id) WHERE instr('|'||products_held||'|','|'||t.product_id||'|')=0", "Do not infer historical ownership from later holdings"),
        ("complaint_products_not_in_snapshot", "complaints", "SELECT COUNT(*) FROM complaints t JOIN customers c USING(customer_id) WHERE instr('|'||products_held||'|','|'||t.product_id||'|')=0", "Do not infer historical ownership"),
        ("nonresolved_with_resolved_date", "complaints", "SELECT COUNT(*) FROM complaints WHERE status<>'Resolved' AND resolved_date IS NOT NULL", "Count filings only; exclude from SLA/CSAT"),
        ("duration_date_mismatch", "complaints", "SELECT COUNT(*) FROM complaints WHERE julianday(resolved_date)-julianday(filed_date)<>resolution_days", "Exclude inconsistent cases from SLA/CSAT"),
        ("recorded_target_mismatch", "complaints", "SELECT COUNT(*) FROM complaints c JOIN sla_targets s USING(complaint_category) WHERE c.sla_target_days<>s.sla_target_days", "Exclude inconsistent cases"),
        ("recorded_breach_mismatch", "complaints", "SELECT COUNT(*) FROM complaints WHERE sla_breached<>(resolution_days>sla_target_days)", "Derive breach from validated duration and target"),
        ("transaction_customer_orphans", "transactions", "SELECT COUNT(*) FROM transactions t LEFT JOIN customers c USING(customer_id) WHERE c.customer_id IS NULL", "Structural check"),
        ("transaction_product_orphans", "transactions", "SELECT COUNT(*) FROM transactions t LEFT JOIN products p USING(product_id) WHERE p.product_id IS NULL", "Structural check"),
        ("complaint_customer_orphans", "complaints", "SELECT COUNT(*) FROM complaints t LEFT JOIN customers c USING(customer_id) WHERE c.customer_id IS NULL", "Structural check"),
        ("complaint_product_orphans", "complaints", "SELECT COUNT(*) FROM complaints t LEFT JOIN products p USING(product_id) WHERE p.product_id IS NULL", "Structural check"),
        ("complaint_category_orphans", "complaints", "SELECT COUNT(*) FROM complaints t LEFT JOIN sla_targets s USING(complaint_category) WHERE s.complaint_category IS NULL", "Structural check"),
        ("holding_count_mismatch", "customers", "SELECT COUNT(*) FROM customers WHERE num_products<>length(products_held)-length(replace(products_held,'|',''))+1", "Structural check"),
        ("transaction_month_mismatch", "transactions", "SELECT COUNT(*) FROM transactions WHERE transaction_month<>substr(transaction_date,1,7)", "Structural check"),
    ]
    rows = []
    for name, table, query, action in checks:
        n = scalar(conn, query)
        total = scalar(conn, f"SELECT COUNT(*) FROM {table}")
        rows.append((name, table, n, total, round(100*n/total, 2), action))
    return pd.DataFrame(rows, columns=["check", "source_table", "affected_rows", "source_rows", "affected_pct", "handling"])


def scope_summary(conn):
    queries = [
        ("customer_snapshot", "SELECT COUNT(*) FROM customers"),
        ("customers_at_cutoff", "SELECT COUNT(*) FROM eligible_customers"),
        ("transaction_source", "SELECT COUNT(*) FROM transactions"),
        ("eligible_transaction_attempts", "SELECT COUNT(*) FROM eligible_transactions"),
        ("eligible_successful_transactions", "SELECT COUNT(*) FROM eligible_transactions WHERE status='Successful'"),
        ("complaint_source", "SELECT COUNT(*) FROM complaints"),
        ("eligible_complaint_filings", "SELECT COUNT(*) FROM eligible_complaints"),
        ("measurable_resolved_complaints", "SELECT SUM(measurable) FROM complaint_measures"),
        ("measured_sla_breaches", "SELECT SUM(measured_breach) FROM complaint_measures"),
    ]
    return pd.DataFrame([(name, scalar(conn, q)) for name, q in queries], columns=["metric", "count"])


def scope_sensitivity(conn):
    """Contrast unfiltered and date-eligible event metrics; not causal."""
    return pd.read_sql_query("""
        SELECT 'Unfiltered source' AS scope, COUNT(*) AS attempts,
               SUM(status='Failed') AS failures,
               ROUND(100.0*AVG(status='Failed'),2) AS failure_pct,
               SUM(status='Successful') AS successes,
               ROUND(SUM(CASE WHEN status='Successful' THEN amount_myr ELSE 0 END),2) AS successful_value_myr
        FROM transactions
        UNION ALL
        SELECT 'Date-eligible', COUNT(*), SUM(status='Failed'),
               ROUND(100.0*AVG(status='Failed'),2), SUM(status='Successful'),
               ROUND(SUM(CASE WHEN status='Successful' THEN amount_myr ELSE 0 END),2)
        FROM eligible_transactions
    """, conn)


def execute_queries(conn):
    results = {}
    for path in sorted(SQL.glob("0[1-6]_*.sql")):
        sections = re.split(r"^-- @query ([a-z_0-9]+)\s*$", path.read_text(), flags=re.M)
        for i in range(1, len(sections), 2):
            name, statement = sections[i:i+2]
            if name in results:
                raise ValueError(f"Duplicate query name: {name}")
            results[name] = pd.read_sql_query(statement.strip(), conn)
    return results


def save(fig, name):
    fig.savefig(ASSETS / name, dpi=140, bbox_inches="tight", pad_inches=0.2)
    plt.close(fig)


def figure(title, subtitle, size=(10.4, 4.4)):
    fig, axes = plt.subplots(1, 2, figsize=size)
    fig.suptitle(title, x=0.05, y=1.02, ha="left", fontsize=18, fontweight="bold", color=NAVY)
    fig.text(0.05, 0.94, subtitle, fontsize=10, color=GRAY)
    fig.subplots_adjust(left=0.10, right=0.97, bottom=0.18, top=0.77, wspace=0.45)
    return fig, axes


def bars(ax, labels, values, title, unit="", color=BLUE, x_max=None):
    labels, values = list(labels), list(values)
    y = list(range(len(labels)))
    ax.barh(y, values, color=color, height=0.58)
    ax.set_yticks(y, labels)
    ax.invert_yaxis()
    ax.set_title(title, loc="left", fontweight="bold", pad=12)
    ax.grid(axis="y", visible=False)
    ax.set_xlim(0, x_max or max(values)*1.30)
    for i, val in enumerate(values):
        label = f"{val:.1f}%" if unit == "%" else f"{val:,.2f}" if unit == "decimal" else f"{val:,.0f}"
        ax.annotate(label, (val, i), xytext=(5, 0), textcoords="offset points", va="center", fontsize=9)
    if unit == "%":
        ax.xaxis.set_major_formatter(mtick.PercentFormatter(xmax=100))


def make_figures(r):
    s = r["segment_profile"]
    fig, (a,b) = figure("Customer portfolio", "2,000 customers | recorded snapshot, 16 April 2026")
    bars(a, s.customer_segment, s.share_pct, "Share of customer base", "%", x_max=68)
    bars(b, s.customer_segment, s.mean_products, "Mean products held", "decimal", TEAL, 4)
    save(fig, "01_customer_segmentation.png")

    m, c = r["monthly_transactions"], r["channel_performance"]
    fig, (a,b) = figure("Transaction behaviour", "Eligible attempts | January 2023 to December 2024", (11.2, 4.5))
    a.plot(range(len(m)), m.attempts, color=BLUE, marker="o", markersize=3, linewidth=1.8)
    a.set_xticks([0,5,11,17,23], m.month.iloc[[0,5,11,17,23]], rotation=35, ha="right")
    a.set_ylim(0, max(m.attempts)*1.15)
    a.set_title("Monthly transaction attempts", loc="left", fontweight="bold", pad=12)
    a.set_ylabel("Attempts")
    bars(b, c.channel, c.failure_pct, "Failed attempts by channel", "%", ORANGE, max(c.failure_pct)*1.32)
    save(fig, "02_transaction_analysis.png")

    c, satisfaction = r["complaint_categories"], r["csat_by_sla"]
    fig, (a,b) = figure("Complaint service performance", "SLA & CSAT: resolved cases with consistent dates and targets only", (12,5.1))
    fig.subplots_adjust(left=0.19, right=0.96, bottom=0.15, top=0.76, wspace=0.65)
    short = c.complaint_category.str.replace("Card Blocked / Lost","Card blocked / lost", regex=False)
    bars(a, [f"{cat} (n={n})" for cat,n in zip(short,c.measurable_cases)], c.breach_pct,
         "SLA breach rate by category", "%", ORANGE, max(c.breach_pct)*1.35)
    bars(b, [f"{cat} (n={n})" for cat,n in zip(satisfaction.sla_group,satisfaction.measurable_cases)],
         satisfaction.mean_csat, "Mean CSAT (scale 1–5)", "decimal", TEAL, 5.3)
    save(fig, "03_complaints_sla.png")

    cohort, v = r["early_engagement"], r["value_concentration"]
    fig, (a,b) = figure("Observed customer engagement", "Full 90-day follow-up cohorts | gross successful transaction value, not revenue", (11.4,4.8))
    for col, label, color in [("days_0_29_pct","Days 0–29",BLUE),("days_30_59_pct","Days 30–59",TEAL),("days_60_89_pct","Days 60–89",ORANGE)]:
        a.plot(range(len(cohort)),cohort[col],marker="o",markersize=4,label=label,color=color)
    a.set_xticks(range(len(cohort)),[f"{q}\n(n={n})" for q,n in zip(cohort.opening_quarter,cohort.customers)],rotation=45,ha="right")
    a.set_ylim(0,100); a.yaxis.set_major_formatter(mtick.PercentFormatter())
    a.set_title("Customers with ≥1 success per window",loc="left",fontweight="bold",pad=12)
    a.legend(frameon=False,fontsize=8,loc="upper right")
    bars(b, ["Top 20%","2nd quintile","3rd quintile","4th quintile","Bottom 20%"],v.share_pct,
         "Share of gross successful value", "%", TEAL, max(v.share_pct)*1.32)
    fig.subplots_adjust(bottom=0.26)
    save(fig,"04_cohort_retention.png")

    d = r["segment_scorecard"]
    fig, (a,b) = figure("Executive operations scorecard", "2023–2024 eligible population | illustrative, equal-weight index", (11.5,4.6))
    y = range(len(d)); left = pd.Series(0,index=d.index,dtype=float)
    for col,label,color in [("score_engagement","90-day engagement",BLUE),("score_reliability","Success",TEAL),("score_sla","SLA",ORANGE),("score_csat","CSAT",GRAY)]:
        a.barh(y,d[col],left=left,label=label,color=color,height=.56); left += d[col]
    a.set_yticks(list(y),d.customer_segment); a.invert_yaxis(); a.set_xlim(0,104)
    a.set_title("Four equally weighted dimensions",loc="left",fontweight="bold",pad=12)
    a.set_xlabel("Score out of 100")
    a.grid(axis="y",visible=False)
    for i,val in enumerate(d.composite_score): a.annotate(f"{val:.1f}",(val,i),xytext=(4,0),textcoords="offset points",va="center",fontsize=9)
    a.legend(frameon=False,fontsize=8,loc="upper center",bbox_to_anchor=(.5,-.23),ncol=2)
    b.scatter(d.composite_score,list(y),color=BLUE,s=55,label="Equal weight",zorder=3)
    b.scatter(d.service_weighted_score,list(y),color=ORANGE,s=55,label="Service weighted",zorder=3)
    for i,(x1,x2) in enumerate(zip(d.composite_score,d.service_weighted_score)):
        b.plot([x1,x2],[i,i],color="#CBD5E1",linewidth=2)
    b.set_yticks(list(y),d.customer_segment);b.invert_yaxis();b.set_xlim(min(d.composite_score.min(),d.service_weighted_score.min())-4,max(d.composite_score.max(),d.service_weighted_score.max())+4)
    b.set_title("Sensitivity to weights",loc="left",fontweight="bold",pad=12)
    b.set_xlabel("Score out of 100 (detail)")
    b.legend(frameon=False,fontsize=8,loc="upper center",bbox_to_anchor=(.5,-.23),ncol=2)
    save(fig,"05_executive_scorecard.png")

    a_data = r["product_adoption"]; q = r["product_complaint_ratio"].head(5)
    fig,(a,b)=figure("Product portfolio and service demand","Holdings snapshot vs separately recorded historical event streams", (12.2,5.3))
    fig.subplots_adjust(left=.20,right=.97,top=.77,bottom=.15,wspace=.85)
    bars(a,a_data.product_name,a_data.penetration_pct,"Snapshot product penetration","%",TEAL,max(a_data.penetration_pct)*1.4)
    bars(b,q.product_name,q.complaints_per_1000_attempts,"Top 5: complaints per 1,000 attempts","decimal",ORANGE,max(q.complaints_per_1000_attempts)*1.3)
    save(fig,"06_product_performance.png")


def main():
    OUTPUT.mkdir(exist_ok=True)
    ASSETS.mkdir(exist_ok=True)
    with build_database() as conn:
        results = execute_queries(conn)
        results["data_quality"] = audit(conn)
        results["analysis_scope"] = scope_summary(conn)
        results["scope_sensitivity"] = scope_sensitivity(conn)
        for name, df in results.items():
            df.to_csv(OUTPUT / f"{name}.csv", index=False)
        manifest = {
            "dataset": "Original synthetic CSV snapshot committed in this repository",
            "customer_snapshot_date": "2026-04-16",
            "observation_period": ["2023-01-01", "2024-12-31"],
            "source_files": {
                f"{table}.csv": {"rows": scalar(conn, f"SELECT COUNT(*) FROM {table}"),
                                "sha256": hashlib.sha256((DATA / f"{table}.csv").read_bytes()).hexdigest()}
                for table in TABLES
            },
            "sql_query_count": len(results)-3,
        }
        (OUTPUT / "source_manifest.json").write_text(json.dumps(manifest, indent=2)+"\n")
    make_figures(results)
    print(f"Published {len(results)-3} SQL results, three audit/sensitivity tables and six figures.")


if __name__ == "__main__":
    main()
