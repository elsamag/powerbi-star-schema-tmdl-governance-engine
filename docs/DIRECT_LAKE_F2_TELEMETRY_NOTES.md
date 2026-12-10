# Direct Lake on Fabric F2 (24.8M-Row Lab): Memory, Query Timing & Reframing Notes

Document Control: EIS-PBI-2026-12-DLF2 | Author: Samuel Chinwendu Agu | Classification: Synthetic Lab Architecture & Diagnostic Runbook

## 1. Explicit Scope & Practitioner Candor Disclosure

Consistent with my initial technical disclosure (December 4, 2026) and Round-2 notes:

* My highest daily production consulting volume sits in upstream SQL views (Azure SQL, PostgreSQL, Databricks SQL), Import star schemas, rolling Incremental Refresh, and Dual/Composite semantic models.
* The Direct Lake F2 notes below reflect controlled synthetic lab testing and official Microsoft Fabric Direct Lake architecture mechanics (24.8M-row synthetic Delta fact table), NOT a paid enterprise client Direct Lake cutover.
* Because this local public repository runs in Power BI Desktop (.pbip Import mode) without an active persistent Fabric F2 capacity attached, exact live F2 millisecond and GB screenshots are not fabricated here. Instead, this runbook documents the verified F2 resource guardrails, exact memory/transcoding behavior, reframing-during-load mechanics, and the runnable DMV/DAX diagnostic scripts I execute inside a client's Fabric tenant during a Diagnostic Sprint.

## 2. Official Microsoft Fabric F2 Direct Lake Guardrails

Before benchmarking any Direct Lake model on an F2 SKU, validate all five SKU boundaries (verified against Microsoft Fabric Direct Lake documentation):

| Guardrail Metric | Fabric F2 Limit | Operational Behavior When Exceeded |
| :--- | :--- | :--- |
| Max rows per table | 300,000,000 (300M) | Direct Lake on SQL endpoint falls back to DirectQuery; Direct Lake on OneLake fails refresh (`DirectLakeOnly`). |
| Max Parquet files per table | 1,000 | Framing succeeds with fallback on SQL endpoint (or fails framing outright above 10,000 files). Fix via Delta `OPTIMIZE`. |
| Max row groups per table | 1,000 | Triggers DirectQuery fallback on SQL endpoint or query failure on OneLake. Fix via Delta compaction + `V-Order`. |
| Max model size on OneLake disk | 10 GB | Evaluated at full-model level; triggers fallback/failure if exceeded. |
| Max resident memory (RAM) | 3 GB | **Not a hard fallback guardrail:** exceeding 3 GB triggers on-demand column eviction (paging columns in and out of memory), which degrades query latency rather than immediately falling back. |

A 24.8M-row single fact table sits comfortably below the 300M-row F2 ceiling (8.27% of row limit), meaning F2 bottlenecks at 24.8M rows almost always come from two causes: (1) uncompacted Delta small files/row groups crossing the 1,000 limit, or (2) wide fact tables with high-cardinality string/GUID columns pushing active resident columns above the 3 GB eviction threshold.

## 3. Cold-Start vs. First-Load Memory & Query 1 vs. Query 2 Mechanics

Direct Lake loads data through **on-demand column transcoding** rather than full Import refresh copies:

1. **Cold-Start (Post-Framing, Zero Queries Fired):**
   * Framing is a metadata-only operation that records the Delta Lake transaction log version for each table (typically 1 to 3 seconds).
   * At cold start, resident RAM consists strictly of model metadata and relationship structures; fact-table data columns are **not** loaded into VertiPaq memory yet.
2. **Query 1 (Cold Transcode + First-Load Memory Jump):**
   * The first visual or DAX query touching `Fact_Sales_Lines[Net_Amount]`, `Fact_Sales_Lines[OrderDateKey]`, and `Dim_Branch[Region_Code]` forces the engine to read only those Parquet column chunks from OneLake and transcode them into VertiPaq in-memory segments.
   * Query 1 latency = OneLake Parquet I/O + V-Order/column transcoding time + VertiPaq Storage Engine evaluation.
   * Resident memory rises strictly by the compressed size of the **referenced columns only**; unused columns (such as wide audit strings or unreferenced notes) stay at 0 MB in RAM as long as no visual or measure touches them.
3. **Query 2 (Warm Resident VertiPaq Execution):**
   * Subsequent queries over the same resident columns skip OneLake I/O and transcoding completely, running at native in-memory VertiPaq Storage Engine speed (typically an order-of-magnitude drop relative to Query 1 cold transcode, matching Import mode SE timings).
   * If concurrent visuals query enough wide, high-cardinality columns to cross the **3 GB F2 resident memory ceiling**, VertiPaq evicts cold columns (`TEMPERATURE` drops), forcing re-transcoding on the next request and creating erratic latency spikes.

## 4. Reframing-During-Load Behavior & Production Mitigations

A frequent production trap on small F-SKUs (F2/F4) is leaving **"Keep your Direct Lake data up to date"** (automatic framing) enabled while ETL pipelines execute multi-step Delta writes:

* **What Happens During Reframing:**
  * Framing atomically advances the semantic model's Delta log pointer to the latest committed version.
  * **In-flight queries** finish cleanly against the previously framed snapshot (point-in-time isolation).
  * **Post-frame queries** invalidate cached/transcoded segments for modified Parquet files and must re-transcode updated column segments on the next query (re-introducing cold Query 1 latency).
* **Hidden Trap on Mid-Load Auto-Framing:**
  * If a Spark notebook or Copy pipeline writes 40 incremental Parquet files and then runs `OPTIMIZE` + `V-Order` 3 minutes later, automatic framing can fire *between* the write and the compaction. That temporarily exposes uncompacted small files (risking the 1,000-file F2 guardrail) and forces two consecutive cache-eviction / re-transcode cycles instead of one.
* **Production Remediation Pattern:**
  1. Disable automatic Direct Lake updates (`Keep your Direct Lake data up to date = Off`) on batch-loaded Lakehouses.
  2. Run Delta compaction (`OPTIMIZE table_name VORDER`) and controlled `VACUUM` inside the ETL pipeline first.
  3. Trigger a single deterministic framing call via Semantic Link (`sempy.fabric.refresh_dataset(refresh_type="automatic")`) or Fabric REST API as the final pipeline step.

## 5. Runnable Diagnostic Queries (Client Fabric Tenant Audit Kit)

Run these three checks in DAX Studio connected to the Fabric XMLA endpoint before signing off any Direct Lake model:

### Check A: Detect Exact Fallback Reason Per Table
```dax
EVALUATE
TABLETRAITS()
```
Inspect `[DirectLakeFallbackInfo]`: any value other than `None` identifies the exact fallback trigger (SQL view reference, SQL-endpoint RLS/OLS/DDM, Parquet file/row-group guardrail breach, or capacity pressure).

### Check B: Audit Resident Memory & Column Eviction (`TEMPERATURE` / `IS_RESIDENT`)
```sql
SELECT
    DIMENSION_NAME                           AS TableName,
    ATTRIBUTE_NAME                           AS ColumnName,
    COUNT(*)                                 AS SegmentCount,
    SUM(USED_SIZE) / 1048576.0               AS UsedSizeMB,
    AVG(TEMPERATURE)                         AS AvgTemperature,
    SUM(CASE WHEN IS_RESIDENT THEN 1 ELSE 0 END) AS ResidentSegments
FROM $SYSTEM.DISCOVER_STORAGE_TABLE_COLUMN_SEGMENTS
WHERE RIGHT(LEFT(TABLE_ID, 2), 1) <> '$'
GROUP BY DIMENSION_NAME, ATTRIBUTE_NAME
ORDER BY UsedSizeMB DESC;
```

### Check C: Force Fail-Fast Fallback Detection During Development
In Tabular Editor (TMDL `model.tmdl`), temporarily set `DirectLakeBehavior = DirectLakeOnly` in Dev/UAT (for Direct Lake on SQL analytics endpoint) so any query that would silently fall back to DirectQuery raises an explicit error immediately during pre-release testing. Revert to `Automatic` only if controlled fallback is intentionally approved by the client.
