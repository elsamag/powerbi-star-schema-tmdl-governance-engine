#!/usr/bin/env python3
"""
Pre-Refresh Semantic Model Data-Quality Gate (MJ Insight Round-4 Item 4)
========================================================================
Blocks downstream Power BI / Fabric semantic model refresh whenever the
staged Dim_Customer load violates strict 1:* star-schema grain:

  Gate 1: Primary-Key Uniqueness on Dim_Customer(CustomerKey)
          (COUNT(*) == COUNT(DISTINCT CustomerKey); 0 duplicate keys)
  Gate 2: Referential Integrity (0 orphan CustomerKey values in Fact_Sales_Lines)
  Gate 3: 1:* Join Fan-Out Dollar Reconciliation
          (Joined SUM(Qty * Unit_Price) == Raw Fact Control Total to $0.00)

Exits 0 on PASS, 1 on FAIL, and writes a native Markdown summary table to
$GITHUB_STEP_SUMMARY when running inside GitHub Actions.
"""

from __future__ import annotations
import argparse
import csv
import os
import sqlite3
import sys
from decimal import Decimal
from pathlib import Path

HERE = Path(__file__).resolve().parent
DEFAULT_CUST_CSV = HERE / "data" / "raw_crm_customer_extract.csv"
DEFAULT_FACT_CSV = HERE / "data" / "fact_sales_lines_q3_control.csv"
DEFAULT_VIEW_SQL = HERE / "sql" / "vw_dim_customer_load.sql"


def cents_to_dec(cents: int) -> Decimal:
    return (Decimal(cents) / Decimal(100)).quantize(Decimal("0.01"))


def run_quality_gate(
    cust_csv: Path = DEFAULT_CUST_CSV,
    fact_csv: Path = DEFAULT_FACT_CSV,
    view_sql_path: Path = DEFAULT_VIEW_SQL,
) -> dict:
    conn = sqlite3.connect(":memory:")
    cur = conn.cursor()

    cur.execute(
        """
        CREATE TABLE raw_crm_customer_extract (
            CrmRecordId TEXT NOT NULL,
            CustomerKey TEXT NOT NULL,
            CustomerName TEXT NOT NULL,
            RegionCode TEXT NOT NULL,
            Segment TEXT NOT NULL,
            IsActive INTEGER NOT NULL,
            UpdatedAt TEXT NOT NULL
        );
        """
    )
    cur.execute(
        """
        CREATE TABLE fact_sales_lines (
            SalesLineId TEXT PRIMARY KEY,
            DateKey INTEGER NOT NULL,
            CustomerKey TEXT NOT NULL,
            ProductKey TEXT NOT NULL,
            BranchKey TEXT NOT NULL,
            Qty INTEGER NOT NULL,
            UnitPriceCents INTEGER NOT NULL,
            LineNetCents INTEGER NOT NULL
        );
        """
    )

    with cust_csv.open("r", encoding="utf-8") as f:
        cust_rows = [
            (
                r["CrmRecordId"],
                r["CustomerKey"],
                r["CustomerName"],
                r["RegionCode"],
                r["Segment"],
                int(r["IsActive"]),
                r["UpdatedAt"],
            )
            for r in csv.DictReader(f)
        ]
    cur.executemany(
        "INSERT INTO raw_crm_customer_extract VALUES (?, ?, ?, ?, ?, ?, ?);",
        cust_rows,
    )

    with fact_csv.open("r", encoding="utf-8") as f:
        fact_rows = []
        for r in csv.DictReader(f):
            up_cents = int((Decimal(r["Unit_Price"]) * 100).to_integral_value())
            ln_cents = int((Decimal(r["LineNetAmount"]) * 100).to_integral_value())
            qty = int(r["Qty"])
            if qty * up_cents != ln_cents:
                raise ValueError(f"Line arithmetic mismatch on {r['SalesLineId']}")
            fact_rows.append((
                r["SalesLineId"],
                int(r["DateKey"]),
                r["CustomerKey"],
                r["ProductKey"],
                r["BranchKey"],
                qty,
                up_cents,
                ln_cents,
            ))
    cur.executemany(
        "INSERT INTO fact_sales_lines VALUES (?, ?, ?, ?, ?, ?, ?, ?);",
        fact_rows,
    )

    view_select_sql = view_sql_path.read_text(encoding="utf-8").strip().rstrip(";")
    cur.execute(f"CREATE VIEW vw_dim_customer_load AS\n{view_select_sql};")

    # Gate 1: Primary-Key Uniqueness on vw_dim_customer_load
    total_dim_rows, distinct_keys = cur.execute(
        "SELECT COUNT(*), COUNT(DISTINCT CustomerKey) FROM vw_dim_customer_load;"
    ).fetchone()
    duplicate_row_count = total_dim_rows - distinct_keys

    dup_samples = cur.execute(
        """
        SELECT CustomerKey, COUNT(*) AS row_cnt
        FROM vw_dim_customer_load
        GROUP BY CustomerKey
        HAVING COUNT(*) > 1
        ORDER BY CustomerKey
        LIMIT 10;
        """
    ).fetchall()
    dup_key_count = cur.execute(
        """
        SELECT COUNT(*) FROM (
            SELECT CustomerKey
            FROM vw_dim_customer_load
            GROUP BY CustomerKey
            HAVING COUNT(*) > 1
        );
        """
    ).fetchone()[0]

    # Gate 2: Orphan Foreign Keys in Fact_Sales_Lines
    orphan_fact_rows = cur.execute(
        """
        SELECT COUNT(*)
        FROM fact_sales_lines f
        LEFT JOIN (SELECT DISTINCT CustomerKey FROM vw_dim_customer_load) d
          ON f.CustomerKey = d.CustomerKey
        WHERE d.CustomerKey IS NULL;
        """
    ).fetchone()[0]

    # Gate 3: 1:* Join Fan-Out Dollar Reconciliation (using exact integer cents)
    raw_fact_cents = cur.execute(
        "SELECT COALESCE(SUM(Qty * UnitPriceCents), 0) FROM fact_sales_lines;"
    ).fetchone()[0]

    joined_fact_cents = cur.execute(
        """
        SELECT COALESCE(SUM(f.Qty * f.UnitPriceCents), 0)
        FROM fact_sales_lines f
        INNER JOIN vw_dim_customer_load d
          ON f.CustomerKey = d.CustomerKey;
        """
    ).fetchone()[0]

    ca_east_joined_cents = cur.execute(
        """
        SELECT COALESCE(SUM(f.Qty * f.UnitPriceCents), 0)
        FROM fact_sales_lines f
        INNER JOIN vw_dim_customer_load d
          ON f.CustomerKey = d.CustomerKey
        WHERE d.RegionCode = 'CA-EAST';
        """
    ).fetchone()[0]

    raw_total = cents_to_dec(raw_fact_cents)
    joined_total = cents_to_dec(joined_fact_cents)
    ca_east_total = cents_to_dec(ca_east_joined_cents)
    variance = (joined_total - raw_total).quantize(Decimal("0.01"))
    pct_variance = (
        ((variance / raw_total) * Decimal("100")).quantize(Decimal("0.01"))
        if raw_total != Decimal("0.00")
        else Decimal("0.00")
    )

    gate1_pass = duplicate_row_count == 0 and total_dim_rows > 0
    gate2_pass = orphan_fact_rows == 0
    gate3_pass = variance == Decimal("0.00")
    overall_pass = gate1_pass and gate2_pass and gate3_pass

    conn.close()
    return {
        "overall_pass": overall_pass,
        "view_sql_path": str(view_sql_path.name),
        "total_dim_rows": total_dim_rows,
        "distinct_keys": distinct_keys,
        "duplicate_row_count": duplicate_row_count,
        "dup_key_count": dup_key_count,
        "dup_samples": dup_samples,
        "orphan_fact_rows": orphan_fact_rows,
        "raw_total": raw_total,
        "joined_total": joined_total,
        "ca_east_total": ca_east_total,
        "variance": variance,
        "pct_variance": pct_variance,
        "gate1_pass": gate1_pass,
        "gate2_pass": gate2_pass,
        "gate3_pass": gate3_pass,
    }


def format_markdown_summary(res: dict) -> str:
    status_badge = "PASS - Semantic Model Refresh Unlocked" if res["overall_pass"] else "FAIL - Semantic Model Refresh BLOCKED"
    g1 = "PASS" if res["gate1_pass"] else "FAIL"
    g2 = "PASS" if res["gate2_pass"] else "FAIL"
    g3 = "PASS" if res["gate3_pass"] else "FAIL"
    sign = "+" if res["variance"] > 0 else ""

    lines = [
        f"## Pre-Refresh Star-Schema Key & Fan-Out Gate: **{status_badge}**",
        "",
        f"- **Evaluated Transformation View:** `{res['view_sql_path']}`",
        "",
        "| Gate | Check | Expected | Measured | Verdict |",
        "| :--- | :--- | :--- | :--- | :--- |",
        f"| **Gate 1** | `Dim_Customer(CustomerKey)` Uniqueness | `0` duplicate rows (`500 / 500`) | `{res['duplicate_row_count']}` duplicate rows (`{res['total_dim_rows']}` rows / `{res['distinct_keys']}` distinct) | **{g1}** |",
        f"| **Gate 2** | `Fact_Sales_Lines` Referential Integrity | `0` orphan `CustomerKey` rows | `{res['orphan_fact_rows']}` orphan rows | **{g2}** |",
        f"| **Gate 3** | `1:*` Join Fan-Out Reconciliation | `${res['raw_total']:,.2f}` (`$0.00` variance) | `${res['joined_total']:,.2f}` (`{sign}${res['variance']:,.2f}` / `{sign}{res['pct_variance']:.2f}%`) | **{g3}** |",
        "",
        f"- **Regional Control Check (`CA-EAST` Joined Slice):** `${res['ca_east_total']:,.2f}` (clean RLS baseline: `$1,053,631.25`)",
    ]
    if res["dup_samples"]:
        sample_str = ", ".join(f"`{k}` (x{cnt})" for k, cnt in res["dup_samples"][:6])
        lines.append(f"- **Sample Offending Keys ({res['dup_key_count']} keys duplicated):** {sample_str} ...")
    return "\n".join(lines) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate Dim_Customer key uniqueness and 1:* join reconciliation.")
    parser.add_argument("--cust-csv", type=Path, default=DEFAULT_CUST_CSV)
    parser.add_argument("--fact-csv", type=Path, default=DEFAULT_FACT_CSV)
    parser.add_argument("--view-sql", type=Path, default=DEFAULT_VIEW_SQL)
    args = parser.parse_args()

    res = run_quality_gate(args.cust_csv, args.fact_csv, args.view_sql)
    md = format_markdown_summary(res)
    print(md)

    summary_file = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary_file:
        with open(summary_file, "a", encoding="utf-8") as sf:
            sf.write(md)

    if not res["overall_pass"]:
        print(
            f"::error title=Duplicate CustomerKey Fan-Out Blocked::"
            f"Detected {res['duplicate_row_count']} duplicate Dim_Customer rows causing "
            f"+${res['variance']:,.2f} (+{res['pct_variance']:.2f}%) join fan-out "
            f"(${res['joined_total']:,.2f} vs ${res['raw_total']:,.2f}). Aborting semantic model refresh.",
            file=sys.stderr,
        )
        return 1

    print("All 3 pre-refresh star-schema assertions PASSED ($0.00 variance). Proceeding to model refresh.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
