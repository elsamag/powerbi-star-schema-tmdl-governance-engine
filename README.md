# Power BI Star-Schema, TMDL & Best-Practice Governance Engine

**Author:** Samuel Chinwendu Agu | Lead Technical Consultant & Solutions Architect  
**Format:** Power BI Project (`.pbip`) + Tabular Model Definition Language (`.tmdl`) + Tabular Editor BPA + T-SQL Reconciliation Harness

## Overview
This synthetic reference repository demonstrates the source-controlled Power BI semantic modeling, upstream SQL view governance, Tabular Editor Best Practice Analyzer (BPA) automation, XMLA partition maintenance, and three-way financial reconciliation workflow used during diagnostic and core refactor sprints.

## Repository Structure
* `CommercialDistribution.pbip` & `CommercialDistribution.Report/`: Source-controlled Power BI Project entry point and thin report pointer (`definition.pbir`).
* `CommercialDistribution.SemanticModel/definition/`: Human-readable `.tmdl` semantic model (`Compatibility Level 1605`, Auto Date/Time disabled):
  * `tables/`: **9-table star schema** (`Fact_Sales_Lines`, `Fact_Returns`, `Dim_Date`, `Dim_Customer`, `Dim_Product`, `Dim_Branch`, `Dim_SalesRep`, `Dim_Channel`, and `_Measures`).
  * `relationships.tmdl`: **11 strict `1`-to-many single-direction joins** (`crossFilteringBehavior: oneDirection`).
  * `expressions.tmdl`: Parameterized SQL connection hosts and half-open Incremental Refresh boundaries (`>= RangeStart` and `< RangeEnd`).
  * `roles/`: Multi-region dynamic Row-Level Security (`Regional_Branch_Manager.tmdl`) and Object-Level Security (`Executive_Margin_Restricted_OLS.tmdl`).
* `governance/elsamag-bpa-rules.json`: Loadable Tabular Editor 2 / 3 BPA ruleset combining core VertiPaq performance checks with 6 custom production governance rules (`EIS_CUSTOM_*`).
* `sql/`:
  * `01_rpt_star_schema_views.sql`: Deterministic `ROW_NUMBER()` CRM customer deduplication and narrow fact projection views.
  * `02_q3_reconciliation_control_check.sql`: Production T-SQL control query plus a self-contained tempdb reproduction of the `+$426,146.25` (`+30.00%`) non-additive matrix total bug (`$1,846,633.75` legacy vs `$1,420,487.50` reconciled `SUMX`).
  * `03_flatten_nested_ai_subqueries.sql`: Single-pass CTE + window-function rewrite of a 5-scan nested AI subquery with a 4-gate `EXCEPT` and checksum equivalence proof.
* `dax/`: Before/after `SUMX` measures and DAX Studio `SUMMARIZECOLUMNS` leaf-to-Grand-Total reconciliation + Server Timings benchmark queries.
* `security/`: Pre-release `EffectiveUserName` RLS/OLS DAX Studio test harness and multi-region bridge design notes.
* `xmla/reload_single_historical_partition.tmsl.json`: Targeted TMSL payload to reload a single historical partition outside the rolling Incremental Refresh window via XMLA Read/Write.
* `docs/SYNTHETIC_HANDOVER_RUNBOOK.md`: Operations handover runbook covering schema benchmarks, reconciliation sign-off, XMLA backfills, and known source caveats.

## Wave 1 Verification Artifacts

1. **DAX Studio Reconciliation & Cold-Cache Timings:** Verified $1,420,487.50 Net Invoiced Sales vs $1,409,896.56 Legacy Broken (($10,590.94) VertiPaq skew) and $1,846,633.75 Legacy Upstream Fanout (+30.00% overstatement). Exported results to dax/outputs/item1_dax_studio_results.csv and dax/outputs/item1_dax_studio_results_2.csv.
   ![DAX Studio Timings](docs/images/item1_dax_studio_timings.png)

2. **Incremental Refresh Policy (Fact_Sales_Lines):** Configured with a 3-year archive window, 30-day rolling refresh window, and complete-days-only enforcement.
   ![Incremental Refresh Policy](docs/images/item2_incremental_refresh.png)

3. **Executive Reconciliation Audit (Page 1):** Three KPI cards and an expanded Region/Customer matrix reconciling all 3 regions (CA-EAST, US-CENTRAL, US-EAST) and 4 customers to the exact total.
   ![Reconciliation Audit Matrix](docs/images/item3_reconciliation_matrix.png)

4. **Dynamic Row-Level Security Validation (Page 2):** Tested Regional_Branch_Manager as egional.lead.ca@clientdomain.com, restricting output strictly to CA-EAST (MTL-01 at $388,500.00 and TOR-01 at $665,131.25, totaling $1,053,631.25) while blocking US branches and failing closed for unmatched logins.
   ![RLS Regional Manager View](docs/images/item4_rls_regional_view.png)
