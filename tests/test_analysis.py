"""Integration checks against the committed synthetic CSV snapshot."""
import unittest

from notebooks.analysis import audit, build_database, execute_queries, scalar, scope_summary


class BankingAnalysisTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.conn = build_database()
        cls.results = execute_queries(cls.conn)
        cls.scope = scope_summary(cls.conn).set_index("metric")["count"]

    @classmethod
    def tearDownClass(cls):
        cls.conn.close()

    def test_source_grain_and_bridge(self):
        for name, expected in {"customers": 2000, "products": 10,
                               "transactions": 18000, "complaints": 1200,
                               "sla_targets": 8}.items():
            self.assertEqual(scalar(self.conn, f"SELECT COUNT(*) FROM {name}"), expected)
        checks = audit(self.conn).set_index("check")["affected_rows"]
        for check in checks.index:
            if check.endswith("orphans") or check in ("holding_count_mismatch", "transaction_month_mismatch"):
                self.assertEqual(checks[check], 0, check)
        self.assertEqual(scalar(self.conn, "SELECT COUNT(*) FROM customer_product_holdings"),
                         scalar(self.conn, "SELECT SUM(num_products) FROM customers"))

    def test_scope_reconciles(self):
        self.assertEqual(self.scope["customers_at_cutoff"], 1691)
        self.assertEqual(self.scope["eligible_transaction_attempts"], 12846)
        self.assertEqual(self.scope["eligible_complaint_filings"], 845)
        self.assertEqual(self.scope["measurable_resolved_complaints"], 502)
        self.assertEqual(self.scope["measured_sla_breaches"], 120)
        for view, date in (("eligible_transactions", "transaction_date"), ("eligible_complaints", "filed_date")):
            self.assertEqual(scalar(self.conn, f"""
                SELECT COUNT(*) FROM {view} e JOIN customers c USING(customer_id)
                WHERE e.{date}<c.account_open_date OR e.{date}>'2024-12-31'
            """), 0)

    def test_complaint_eligibility(self):
        self.assertEqual(scalar(self.conn, """
            SELECT COUNT(*) FROM complaint_measures WHERE measurable=1 AND
              (status<>'Resolved' OR resolved_date> '2024-12-31' OR
               julianday(resolved_date)-julianday(filed_date)<>resolution_days)
        """), 0)
        self.assertEqual(scalar(self.conn, """
            SELECT COUNT(*) FROM complaint_measures WHERE measurable=0 AND measured_breach IS NOT NULL
        """), 0)
        self.assertEqual(scalar(self.conn, """
            SELECT COUNT(*) FROM complaint_measures
            WHERE measurable=1 AND measured_breach<>(resolution_days>category_target_days)
        """), 0)
        cat = self.results["complaint_categories"]
        self.assertEqual(cat["complaints"].sum(), self.scope["eligible_complaint_filings"])
        self.assertEqual(cat["measurable_cases"].sum(), self.scope["measurable_resolved_complaints"])
        self.assertEqual(self.results["csat_by_sla"]["measurable_cases"].sum(), cat["measurable_cases"].sum())

    def test_monthly_and_status_reconciliation(self):
        txn = self.results["monthly_transactions"]
        report = self.results["monthly_scorecard"]
        self.assertEqual(len(txn), 24)
        self.assertEqual(txn.month.tolist(), report.month.tolist())
        self.assertTrue((txn.attempts == txn.successful+txn.failed+txn.reversed).all())
        self.assertEqual(txn.attempts.sum(), self.scope["eligible_transaction_attempts"])
        self.assertEqual(txn.successful.sum(), self.scope["eligible_successful_transactions"])
        self.assertAlmostEqual(txn.successful_value_myr.sum(),
                               scalar(self.conn, "SELECT SUM(amount_myr) FROM eligible_transactions WHERE status='Successful'"), places=2)
        self.assertTrue((txn.attempts == report.attempts).all())
        self.assertEqual(report.complaints.sum(), self.scope["eligible_complaint_filings"])

    def test_cohort_and_product_denominators(self):
        early = self.results["early_engagement"]
        self.assertEqual(early.customers.sum(), scalar(self.conn, """
            SELECT COUNT(*) FROM eligible_customers
            WHERE account_open_date>='2023-01-01' AND tenure_days_at_cutoff>=89
        """))
        for col in ("days_0_29_pct","days_30_59_pct","days_60_89_pct"):
            self.assertTrue(early[col].between(0,100).all())
        self.assertEqual(self.results["dormancy"].customers.sum(), self.scope["customers_at_cutoff"])
        v = self.results["value_concentration"]
        self.assertEqual(v.customers.sum(), self.scope["customers_at_cutoff"])
        self.assertAlmostEqual(v.share_pct.sum(), 100, places=1)
        affinity = self.results["segment_affinity"]
        self.assertTrue(affinity.penetration_pct.between(0,100).all())
        self.assertTrue(((100*affinity.holders/affinity.segment_customers-affinity.penetration_pct).abs()<0.011).all())

    def test_scorecard_no_fanout_and_bounds(self):
        s = self.results["segment_scorecard"]
        self.assertEqual(len(s), 4)
        self.assertEqual(s.customers.sum(), self.scope["customers_at_cutoff"])
        self.assertEqual(s.attempts.sum(), self.scope["eligible_transaction_attempts"])
        self.assertEqual(s.complaints.sum(), self.scope["eligible_complaint_filings"])
        self.assertEqual(s.measurable_cases.sum(), self.scope["measurable_resolved_complaints"])
        for column in ("score_engagement","score_reliability","score_sla","score_csat"):
            self.assertTrue(s[column].between(0,25).all())
        self.assertTrue(s.composite_score.between(0,100).all())
        self.assertTrue(s.service_weighted_score.between(0,100).all())
        self.assertTrue(((s.score_engagement+s.score_reliability+s.score_sla+s.score_csat-s.composite_score).abs()<0.03).all())
        self.assertTrue((s.engaged_90d<=s.exposed_90d).all())

    def test_all_named_queries_execute(self):
        self.assertEqual(len(self.results), 28)
        for name, data in self.results.items():
            self.assertFalse(data.empty, name)


if __name__ == "__main__":
    unittest.main()
