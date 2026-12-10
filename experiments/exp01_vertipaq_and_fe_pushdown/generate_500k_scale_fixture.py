#!/usr/bin/env python3
"""
generate_500k_scale_fixture.py
Author: Samuel Chinwendu Agu
Purpose: MJ Insight Round-3 Item 6 (Reproducible Local Experiment Harness)

Generates a deterministic 500,000-row synthetic Fact_Sales_Lines_Scale CSV
(plus matching Dim_Branch and Dim_Product CSVs) in ~3 seconds using pure Python
so the experiment can be reproduced locally in Power BI Desktop + DAX Studio
without modifying Wave 1's canonical $1,420,487.50 base dataset.

Tests two production hypotheses cleanly on local hardware:
  Experiment 1A (VertiPaq Columnar Compression):
    Compare model memory footprint (.vpax) WITH vs. WITHOUT two common
    anti-pattern columns on 500,000 rows:
      (1) Row_Audit_GUID (500,000 unique UUID strings)
      (2) Raw_Event_Timestamp (high-cardinality second-level timestamp)
  Experiment 1B (DAX Storage Engine Pushdown):
    Compare cold-cache DAX Studio Server Timings (Total ms, FE ms, SE ms,
    SE Queries, CallbackDataID) for:
      - Anti-Pattern: CALCULATE(..., FILTER(Fact_Sales_Lines_Scale, ...))
      - Refactored:   CALCULATE(..., KEEPFILTERS(Dim_Branch[Region_Code] = "CA-EAST"))
"""

import csv
import datetime as dt
import os
import random
import uuid

OUTPUT_DIR = os.path.dirname(os.path.abspath(__file__))
DATA_DIR = os.path.join(OUTPUT_DIR, "generated_csv")
ROW_COUNT = 500_000
SEED = 20261210


def main() -> None:
    os.makedirs(DATA_DIR, exist_ok=True)
    rng = random.Random(SEED)

    branches = [
        ("TOR-01", "Toronto Central", "CA-EAST"),
        ("MTL-01", "Montreal Hub", "CA-EAST"),
        ("NYC-01", "New York Metro", "US-EAST"),
        ("BOS-01", "Boston Harbor", "US-EAST"),
        ("CHI-01", "Chicago Midwest", "US-CENTRAL"),
        ("DAL-01", "Dallas South", "US-CENTRAL"),
    ]
    with open(os.path.join(DATA_DIR, "Dim_Branch_Scale.csv"), "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["Branch_Code", "Branch_Name", "Region_Code"])
        w.writerows(branches)

    products = [(f"SKU-{i:04d}", f"Category_{(i % 8) + 1}", round(12.5 + (i % 45) * 3.75, 2)) for i in range(1, 201)]
    with open(os.path.join(DATA_DIR, "Dim_Product_Scale.csv"), "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["Product_Code", "Category", "List_Price"])
        w.writerows(products)

    base_dt = dt.datetime(2024, 1, 1, 0, 0, 0)
    span_seconds = 3 * 365 * 86400

    fact_bloat_path = os.path.join(DATA_DIR, "Fact_Sales_Lines_500k_Bloated.csv")
    fact_clean_path = os.path.join(DATA_DIR, "Fact_Sales_Lines_500k_Clean.csv")

    total_net_sales = 0.0
    ca_east_net_sales = 0.0
    ca_east_high_val = 0.0

    with open(fact_bloat_path, "w", newline="", encoding="utf-8") as fb,          open(fact_clean_path, "w", newline="", encoding="utf-8") as fc:
        wb = csv.writer(fb)
        wc = csv.writer(fc)

        wb.writerow([
            "Row_Audit_GUID", "Raw_Event_Timestamp", "Order_DateKey",
            "Branch_Code", "Product_Code", "Line_Type", "Qty", "Unit_Price"
        ])
        wc.writerow([
            "Order_DateKey", "Branch_Code", "Product_Code",
            "Line_Type", "Qty", "Unit_Price"
        ])

        for i in range(ROW_COUNT):
            sec_offset = rng.randint(0, span_seconds)
            ts = base_dt + dt.timedelta(seconds=sec_offset)
            date_key = ts.year * 10000 + ts.month * 100 + ts.day
            b_code, _, r_code = branches[i % len(branches)]
            p_code, _, price = products[rng.randint(0, len(products) - 1)]
            line_type = "RETURN" if (i % 20 == 0) else "INVOICE"
            qty = -rng.randint(1, 5) if line_type == "RETURN" else rng.randint(1, 25)
            ext_amt = round(qty * price, 2)

            total_net_sales += ext_amt
            if r_code == "CA-EAST":
                ca_east_net_sales += ext_amt
                if line_type == "INVOICE" and qty >= 10:
                    ca_east_high_val += ext_amt

            row_guid = str(uuid.UUID(int=rng.getrandbits(128)))
            wb.writerow([row_guid, ts.strftime("%Y-%m-%d %H:%M:%S"), date_key, b_code, p_code, line_type, qty, price])
            wc.writerow([date_key, b_code, p_code, line_type, qty, price])

    print(f"Generated {ROW_COUNT:,} synthetic rows in: {DATA_DIR}")
    print(f"  Bloated CSV size : {os.path.getsize(fact_bloat_path) / (1024*1024):.2f} MB")
    print(f"  Clean CSV size   : {os.path.getsize(fact_clean_path) / (1024*1024):.2f} MB")
    print(f"  Control Truth (All Regions Net Sales)         : ${total_net_sales:,.2f}")
    print(f"  Control Truth (CA-EAST Net Sales)             : ${ca_east_net_sales:,.2f}")
    print(f"  Control Truth (CA-EAST Invoice Qty >= 10)     : ${ca_east_high_val:,.2f}")


if __name__ == "__main__":
    main()
