#!/usr/bin/env python3
"""
Deterministic synthetic fixture generator for Round-4 Item 4:
Pre-refresh CI Data-Quality Gate catching duplicate CRM CustomerKey rows
before reaching the Power BI / Fabric semantic model.

Immutable Reconciliation Anchors (Case Study 1 & Round-3 Wave 1):
- Distinct Dim_Customer keys:              500 (CUST-1001 .. CUST-1500)
- Injected duplicate CRM staging rows:     142 (642 raw rows total)
- True unfiltered Q3 Net Invoiced Sales:   $1,420,487.50
- Un-deduplicated *:* fan-out total:       $1,846,633.75 (+$426,146.25 / +30.00%)
- Clean CA-EAST regional RLS slice:        $1,053,631.25
"""

from __future__ import annotations
import csv
from decimal import Decimal
from pathlib import Path

HERE = Path(__file__).resolve().parent
DATA_DIR = HERE / "data"

TARGET_TRUE_TOTAL = Decimal("1420487.50")
TARGET_DUP_SLICE = Decimal("426146.25")       # +30.00% fan-out across 142 duplicate keys
TARGET_CA_EAST = Decimal("1053631.25")        # Matches PBIR Page 2 CA-EAST RLS total
TARGET_NON_CA_EAST = TARGET_TRUE_TOTAL - TARGET_CA_EAST  # $366,856.25


def build_customers() -> list[dict[str, str]]:
    """
    Build 642 raw CRM customer rows:
      - CUST-1001 .. CUST-1350 -> CA-EAST (350 distinct customers; includes 142 dup keys CUST-1001..CUST-1142)
      - CUST-1351 .. CUST-1440 -> CA-WEST (90 distinct customers)
      - CUST-1441 .. CUST-1500 -> US-NORTH (60 distinct customers)
    """
    segments = ["Commercial Wholesale", "Industrial MRO", "Regional Retail", "Contract Distribution"]
    rows: list[dict[str, str]] = []
    crm_id = 90001

    for idx in range(1, 501):
        ckey = f"CUST-{1000 + idx}"
        if idx <= 350:
            region = "CA-EAST"
        elif idx <= 440:
            region = "CA-WEST"
        else:
            region = "US-NORTH"
        seg = segments[(idx - 1) % len(segments)]

        rows.append({
            "CrmRecordId": f"CRM-{crm_id}",
            "CustomerKey": ckey,
            "CustomerName": f"Account {1000 + idx} ({region})",
            "RegionCode": region,
            "Segment": seg,
            "IsActive": "1",
            "UpdatedAt": f"2026-09-{(idx % 28) + 1:02d}T14:30:00Z",
        })
        crm_id += 1

        if idx <= 142:
            rows.append({
                "CrmRecordId": f"CRM-{crm_id}",
                "CustomerKey": ckey,
                "CustomerName": f"Account {1000 + idx} ({region}) - Legacy Sync",
                "RegionCode": region,
                "Segment": seg,
                "IsActive": "0",
                "UpdatedAt": f"2026-08-{(idx % 28) + 1:02d}T08:15:00Z",
            })
            crm_id += 1

    return rows


def _allocate_bucket_lines(
    customer_indices: list[int],
    bucket_target: Decimal,
    start_line_id: int,
    base_unit_price: Decimal,
) -> tuple[list[dict[str, str]], int]:
    lines: list[dict[str, str]] = []
    running = Decimal("0.00")
    line_id = start_line_id

    for pos, idx in enumerate(customer_indices[:-1]):
        ckey = f"CUST-{1000 + idx}"
        qty = 8 + (pos % 7)
        unit_price = base_unit_price + Decimal(pos % 5) * Decimal("12.50")
        amt = (Decimal(qty) * unit_price).quantize(Decimal("0.01"))
        running += amt
        lines.append({
            "SalesLineId": f"SL-{line_id:06d}",
            "DateKey": f"202609{(pos % 28) + 1:02d}",
            "CustomerKey": ckey,
            "ProductKey": f"PROD-{200 + (pos % 25):03d}",
            "BranchKey": f"BR-{(pos % 6) + 1:02d}",
            "Qty": str(qty),
            "Unit_Price": f"{unit_price:.2f}",
            "LineNetAmount": f"{amt:.2f}",
        })
        line_id += 1

    remainder = (bucket_target - running).quantize(Decimal("0.01"))
    if remainder <= Decimal("0.00"):
        raise ValueError(f"Bucket overrun: running={running}, target={bucket_target}")

    last_ckey = f"CUST-{1000 + customer_indices[-1]}"
    if (int((remainder * 100).to_integral_value())) % 5 == 0:
        qty_last = 5
        up_last = (remainder / Decimal(5)).quantize(Decimal("0.01"))
    else:
        qty_last = 1
        up_last = remainder

    lines.append({
        "SalesLineId": f"SL-{line_id:06d}",
        "DateKey": "20260930",
        "CustomerKey": last_ckey,
        "ProductKey": "PROD-225",
        "BranchKey": "BR-01",
        "Qty": str(qty_last),
        "Unit_Price": f"{up_last:.2f}",
        "LineNetAmount": f"{remainder:.2f}",
    })
    line_id += 1
    return lines, line_id


def build_fact_sales() -> list[dict[str, str]]:
    ca_east_clean_target = TARGET_CA_EAST - TARGET_DUP_SLICE  # $627,485.00
    b1, next_id = _allocate_bucket_lines(list(range(1, 143)), TARGET_DUP_SLICE, 1, Decimal("245.00"))
    b2, next_id = _allocate_bucket_lines(list(range(143, 351)), ca_east_clean_target, next_id, Decimal("220.00"))
    b3, next_id = _allocate_bucket_lines(list(range(351, 501)), TARGET_NON_CA_EAST, next_id, Decimal("180.00"))
    return b1 + b2 + b3


def main() -> None:
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    customers = build_customers()
    sales = build_fact_sales()

    cust_path = DATA_DIR / "raw_crm_customer_extract.csv"
    with cust_path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(
            f,
            fieldnames=["CrmRecordId", "CustomerKey", "CustomerName", "RegionCode", "Segment", "IsActive", "UpdatedAt"],
        )
        writer.writeheader()
        writer.writerows(customers)

    fact_path = DATA_DIR / "fact_sales_lines_q3_control.csv"
    with fact_path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(
            f,
            fieldnames=["SalesLineId", "DateKey", "CustomerKey", "ProductKey", "BranchKey", "Qty", "Unit_Price", "LineNetAmount"],
        )
        writer.writeheader()
        writer.writerows(sales)

    print(f"Wrote {len(customers)} rows -> {cust_path}")
    print(f"Wrote {len(sales)} rows -> {fact_path}")


if __name__ == "__main__":
    main()
