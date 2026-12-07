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
