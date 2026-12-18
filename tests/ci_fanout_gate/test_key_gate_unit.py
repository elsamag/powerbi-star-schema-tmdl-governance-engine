#!/usr/bin/env python3
"""
Permanent regression unit tests verifying BOTH failure blocking on raw CRM
duplicates (142 dup keys / +30.00% fan-out) AND clean passage on the
deduplicated Dim_Customer load view ($0.00 variance).
"""

from __future__ import annotations
from decimal import Decimal
from pathlib import Path
import unittest

from validate_customer_keys import run_quality_gate

HERE = Path(__file__).resolve().parent


class TestCustomerKeyFanoutGate(unittest.TestCase):
    def test_unpatched_view_blocks_142_duplicates_and_30pct_fanout(self) -> None:
        res = run_quality_gate(
            view_sql_path=HERE / "sql" / "vw_dim_customer_load_COMMIT1_FAIL.sql"
        )
        self.assertFalse(res["overall_pass"])
        self.assertFalse(res["gate1_pass"])
        self.assertTrue(res["gate2_pass"])
        self.assertFalse(res["gate3_pass"])
        self.assertEqual(res["total_dim_rows"], 642)
        self.assertEqual(res["distinct_keys"], 500)
        self.assertEqual(res["duplicate_row_count"], 142)
        self.assertEqual(res["raw_total"], Decimal("1420487.50"))
        self.assertEqual(res["joined_total"], Decimal("1846633.75"))
        self.assertEqual(res["variance"], Decimal("426146.25"))
        self.assertEqual(res["pct_variance"], Decimal("30.00"))

    def test_deduplicated_view_passes_with_zero_variance(self) -> None:
        res = run_quality_gate(
            view_sql_path=HERE / "sql" / "vw_dim_customer_load_COMMIT2_PASS.sql"
        )
        self.assertTrue(res["overall_pass"])
        self.assertTrue(res["gate1_pass"])
        self.assertTrue(res["gate2_pass"])
        self.assertTrue(res["gate3_pass"])
        self.assertEqual(res["total_dim_rows"], 500)
        self.assertEqual(res["distinct_keys"], 500)
        self.assertEqual(res["duplicate_row_count"], 0)
        self.assertEqual(res["raw_total"], Decimal("1420487.50"))
        self.assertEqual(res["joined_total"], Decimal("1420487.50"))
        self.assertEqual(res["ca_east_total"], Decimal("1053631.25"))
        self.assertEqual(res["variance"], Decimal("0.00"))
        self.assertEqual(res["pct_variance"], Decimal("0.00"))


if __name__ == "__main__":
    unittest.main(verbosity=2)
