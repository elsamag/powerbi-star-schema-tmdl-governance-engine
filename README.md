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

4. **Dynamic Row-Level Security Validation (Page 2):** Tested Regional_Branch_Manager as 
egional.lead.ca@clientdomain.com, restricting output strictly to CA-EAST (MTL-01 at $388,500.00 and TOR-01 at $665,131.25, totaling $1,053,631.25) while blocking US branches and failing closed for unmatched logins.
   ![RLS Regional Manager View](docs/images/item4_rls_regional_view.png)

---

## Wave 2 Engineering Proofs (Databricks Cost Attribution, Fabric Direct Lake F2 Notes & 500K Local Experiment)

Added December 10, 2026 to extend the repository with upstream cloud compute cost attribution, Fabric F2 Direct Lake operational diagnostics, and a standalone `500,000`-row reproducible scaling benchmark:

1. **Databricks SQL Warehouse Cost Audit & Power BI Service Principal Attribution (`sql/databricks_powerbi_cost_audit.sql`):** Four runnable Unity Catalog System Table queries (`system.query.history`, `system.billing.usage`, and SCD Type-2 `system.billing.list_prices`) isolating Power BI refresh SPN scan bottlenecks (`SELECT *` / broken folding), exact warehouse DBU and list/net USD ground truth, hourly `total_task_duration_ms`-weighted proportional DBU/USD cost allocation Before vs. After refactor (with explicit billing caveats on no `statement_id` foreign key, `system.billing.attributed_cost` cross-check, list vs. EA rates, and Pro/Classic vs. Serverless uptime), and unattributed idle-hour reconciliation.
2. **Fabric Direct Lake on F2 (`24.8M`-Row Lab) Architecture & Diagnostic Runbook (`docs/DIRECT_LAKE_F2_TELEMETRY_NOTES.md`):** Explicit practitioner candor scoping (controlled synthetic lab architecture and client diagnostic kit; zero fabricated live screenshots), verified F2 SKU guardrails (`300M` rows/table, `1,000` Parquet files, `1,000` row groups, `10 GB` on-disk, `3 GB` resident memory eviction threshold), cold-start vs. Query 1 transcoding vs. warm Query 2 mechanics, reframing-during-load snapshot isolation and compaction order (`OPTIMIZE VORDER` before deterministic framing), plus runnable `TABLETRAITS()`, `$SYSTEM.DISCOVER_STORAGE_TABLE_COLUMN_SEGMENTS`, and `DirectLakeBehavior = DirectLakeOnly` checks.
3. **Follow-Up Experiment 01: 500K-Row VertiPaq Pruning & Cold-Cache DAX Pushdown (`experiments/exp01_vertipaq_and_fe_pushdown/EXP01_RESULTS.md`):**
   * **Part A (VertiPaq Memory):** Pruning `Row_Audit_GUID` (`25.93 MiB`) and `Raw_Event_Timestamp` (`25.08 MiB`) cut `500,000`-row fact-table memory from **`52.52 MiB` down to `1.50 MiB` (`-97.14%`, `34.92x` smaller)** and total model memory to **`1.60 MiB`**.
   * **Part B (Cold-Cache DAX Studio Server Timings, `0.0%` SE Cache Both Runs):** Refactoring `FILTER(Fact, RELATED(...))` into direct `KEEPFILTERS` predicates cut cold-cache latency from **`60 ms` (`44 ms` FE, `16 ms` SE, `2` scans, `726` datacache rows / `9 KB`)** down to **`7 ms` (`3 ms` FE, `4 ms` SE, `1` scan, `11` datacache rows / `1 KB`)**, an **`88.33%` total speedup (`8.57x` faster)** and **`93.18%` Formula Engine drop**, verified at **`$0.00` variance** across all 8 categories against the exact Python control truth (**`$161,166,746.25`**).

![Experiment 01 Bloated VertiPaq Breakdown](docs/images/exp01_vertipaq_bloated.png)
![Experiment 01 Clean VertiPaq Summary](docs/images/exp01_vertipaq_clean_summary.png)
![Experiment 01 Variant A Cold Timings](docs/images/exp01_dax_variant_a_cold.png)
![Experiment 01 Variant B Cold Timings](docs/images/exp01_dax_variant_b_cold.png)
![Experiment 01 Parity Verification Gate](docs/images/exp01_dax_parity_gate.png)
## Pre-Refresh CI Duplicate-Key & Fan-Out Gate (GitHub Actions)

Located in `.github/workflows/ci-customer-key-gate.yml` and `tests/ci_fanout_gate/`:

- **Architecture:** Two-stage gated workflow (`pre-refresh-key-gate` -> `trigger-semantic-model-refresh`) validating `Dim_Customer(CustomerKey)` uniqueness, zero orphan foreign keys, and `$0.00` joined-vs-raw sales reconciliation before authorizing a Power BI / Fabric dataset refresh.
- **Failing Run Proof (Blocked Load):** Unpatched CRM extract containing **142 duplicate `CustomerKey` rows** (`642` rows / `500` distinct) triggers **+30.00% join fan-out** (`$1,846,633.75` vs. `$1,420,487.50`, `+$426,146.25`), exiting `1` and skipping downstream semantic model refresh -> [Failing GitHub Actions Run (#50292061628)](https://github.com/elsamag/powerbi-star-schema-tmdl-governance-engine/actions/runs/50292061628)
- **Passing Run Proof (Deduplicated `1:*` Grain):** Deterministic `ROW_NUMBER() OVER (PARTITION BY CustomerKey ORDER BY IsActive DESC, UpdatedAt DESC, CrmRecordId DESC) = 1` load view restores `500 / 500` unique keys, `$1,420,487.50` total (`$0.00` variance), and `$1,053,631.25` `CA-EAST` regional slice, unlocking downstream model refresh -> [Passing GitHub Actions Run (#50293335130)](https://github.com/elsamag/powerbi-star-schema-tmdl-governance-engine/actions/runs/50293335130)

