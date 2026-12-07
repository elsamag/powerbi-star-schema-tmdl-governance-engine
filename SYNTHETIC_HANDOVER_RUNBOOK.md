# Power BI Semantic Model Sprint Handover Runbook (Synthetic Reference)

| Document Control | Specification |
| :--- | :--- |
| **Document Reference** | `EIS-PBI-SYN-2026-12-HND` (Aligned to Redacted Working Paper `EIS-PBI-2026-09-HND`) |
| **Author** | Samuel Chinwendu Agu, Lead Technical Consultant & Solutions Architect |
| **Project Format** | Power BI Project (`.pbip`) + Tabular Model Definition Language (`.tmdl`, Compatibility `1605`) |
| **Governance Ruleset** | `governance/elsamag-bpa-rules.json` (Tabular Editor 2 / 3 BPA Verified: `0` Severity-3 Violations) |

## 1. Refactored Star-Schema Summary
* **Topology:** Consolidated `19` legacy tables and `24` mixed relationships (`5` bi-directional joins including a `142`-duplicate CRM customer `*:*` join and `6` hidden `LocalDateTable` objects) into a **`9`-table star schema** (`Fact_Sales_Lines`, `Fact_Returns`, `Dim_Date`, `Dim_Customer`, `Dim_Product`, `Dim_Branch`, `Dim_SalesRep`, `Dim_Channel`, and `_Measures`) governed by **`11` strict `1`-to-many single-direction relationships**.
* **VertiPaq Footprint Benchmark:** Reduced in-memory footprint by `65.04%` (`611.8 MB` down to `213.9 MB` across `5,170,000` combined fact rows) by pruning an unreferenced `284.6 MB` row-level replication GUID in `rpt.vw_fact_sales_lines`, converting timestamps to integer `YYYYMMDD` surrogate keys, disabling Auto Date/Time, and setting `isAvailableInMdx: false` on hidden keys.

## 2. Three-Way Financial Reconciliation Baseline (`$0.00` Variance Gate)
* **Root Cause Eliminated:** Replaced legacy non-additive `SUM(Order_Qty) * AVERAGE(Unit_Sell_Price)` calculations across the duplicated CRM join (which overstated unfiltered Q3 Net Invoiced Sales at `$1,846,633.75` vs true SQL `$1,420,487.50`, a `+$426,146.25` / `+30.00%` variance) with explicit row-level `SUMX` iterators in `_Measures.tmdl`.
* **Cutover Sign-Off Procedure:** Execute `sql/02_q3_reconciliation_control_check.sql` against the reporting database and compare directly against `dax/02_dax_studio_reconciliation_and_timings.dax` in DAX Studio and the executive Power BI Matrix visual. Cutover is blocked if leaf or Grand Total delta exceeds `$0.00`.

## 3. Incremental Refresh & Historical XMLA Partition Reload SOP
* **Daily Rolling Window:** Both fact tables filter `[Order_UTC] >= RangeStart and [Order_UTC] < RangeEnd` (strict half-open boundaries preventing midnight double-counting), folding cleanly to upstream SQL indexes (`3m 18s` daily rolling `30`-day refresh vs `46m 28s` legacy full refresh).
* **Out-of-Window Backfill (XMLA Read/Write):** When late-arriving ERP credit memos or restatements land in an archived partition older than the `30`-day rolling window (for example `2025Q2`):
  1. Connect SSMS or Tabular Editor to `powerbi://api.powerbi.com/v1.0/myorg/<WorkspaceName>`.
  2. Inspect existing `Fact_Sales_Lines` partition names so `ApplyRefreshPolicy` is never re-triggered blindly.
  3. Execute `xmla/reload_single_historical_partition.tmsl.json` targeting only the affected historical partition (`type: "full"` for single-partition refresh, or `type: "dataOnly"` followed by a model-level `type: "calculate"` when patching multiple historical partitions).
  4. Re-run the SQL-vs-DAX reconciliation query for `2025Q2` to confirm `$0.00` variance.

## 4. Known Source Quirks & Out-of-Scope Caveats
* **Late-Arriving CRM Master Records:** `rpt.vw_dim_customer` deterministically selects `Is_Active_Master = 1` ordered by `Modified_UTC DESC`. Unmapped ERP customer codes landing before nightly CRM sync map to surrogate key `-1` (`Unknown Customer`) rather than dropping invoice lines.
* **OLS Report Separation:** Users assigned to `Executive_Margin_Restricted_OLS` must consume the Commercial Revenue App Audience (which omits cost and margin visuals), because Power BI renders a visual metadata error if an OLS-restricted user opens a visual bound to `[Gross Margin $]` or `[Net Margin %]`.
