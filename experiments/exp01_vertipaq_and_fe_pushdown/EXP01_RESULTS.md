# Follow-Up Experiment 01: High-Cardinality Column Pruning & DAX Storage Engine Pushdown (500K Synthetic Rows)

Document Control: EIS-PBI-2026-12-EXP01 | Author: Samuel Chinwendu Agu | Executed: December 10, 2026 | Environment: Windows 11 64-bit, Power BI Desktop (Compatibility 1606), DAX Studio 3.6.2

## 1. Experiment Hypothesis

To complement Wave 1's reconciliation and RLS proofs without mutating the canonical `$1,420,487.50` base fixture, this standalone experiment tests two frequent enterprise bottlenecks on a deterministic `500,000`-row synthetic commercial distribution model (`SEED = 20261210`):

1. **Part A (VertiPaq Columnar Compression):** Quantify exact in-memory RAM savings (`VertiPaq Analyzer`) when pruning two common ingestion anti-patterns from `500,000` fact rows: an unreferenced `500,000`-unique `Row_Audit_GUID` string column and an unsplit second-level `Raw_Event_Timestamp` (`498,653` unique values), keeping integer `Order_DateKey` (`1,095` unique dates).
2. **Part B (DAX Formula Engine vs. Storage Engine Pushdown):** Measure exact cold-cache Server Timings (`Clear on Run = ON`, `SE Cache = 0 / 0.0%` on both runs) and verify `$0.00` numerical parity when refactoring `CALCULATE([Net Sales Base], FILTER(Fact, RELATED(...) && ...))` into `KEEPFILTERS` dimension and column predicates.

## 2. Deterministic Control Truth (`generate_500k_scale_fixture.py`, `SEED = 20261210`)

* **Total Fact Rows:** `500,000` (`0` Referential Integrity violations across all relationships)
* **Raw CSV Disk Footprint:** `47.45 MB` (Bloated) vs. `20.27 MB` (Clean, `-57.28%` before VertiPaq encoding)
* **All Regions Net Sales Control Truth:** `$553,304,063.75`
* **CA-EAST Net Sales Control Truth:** `$184,627,728.75`
* **CA-EAST Bulk Invoice Control Truth (`Line_Type = "INVOICE"` and `Qty >= 10`):** `$161,166,746.25`

## 3. Part A: Measured VertiPaq Memory Delta (DAX Studio 3.6.2 View Metrics)

| Model Variant (500,000 Rows) | Total Model RAM (MiB) | Fact Table RAM (MiB / Bytes) | `Row_Audit_GUID` RAM | `Raw_Event_Timestamp` RAM | Fact Table Delta |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Bloated Baseline** (GUID + Timestamp) | `55.61 MiB` (`14` cols)* | `52.52 MiB` (`55,067,190 B`) | `25.93 MiB` (`27,192,896 B`) | `25.08 MiB` (`26,297,208 B`) | Baseline |
| **Clean Refactored** (Integer `Order_DateKey`) | `1.60 MiB` (`12` cols) | `1.50 MiB` (`1,577,086 B`) | `0.00 MiB` (Pruned) | `0.00 MiB` (Pruned) | **`-97.14%` (`34.92x` smaller)** |

*Methodological Note on Total Model RAM:* On the initial CSV import, `Dim_Branch_Scale` (`3` text columns) required explicit Power Query header promotion (`7` rows down to `6` clean rows), which also removed `3.05 MiB` of temporary dimension dictionary overhead. Even isolating pure fact-table column pruning on an apples-to-apples clean dimension baseline (`52.61 MiB` to `1.60 MiB`), dropping those two unreferenced columns cut total model memory by **`-96.96%` (`32.88x` smaller)**, because `Row_Audit_GUID` (`49.38%`) and `Raw_Event_Timestamp` (`47.75%`) alone consumed **`97.14%`** (`51.01 MiB`) of the bloated fact table.

![Part A Bloated VertiPaq Breakdown](../../docs/images/exp01_vertipaq_bloated.png)
![Part A Clean VertiPaq Summary](../../docs/images/exp01_vertipaq_clean_summary.png)

## 4. Part B: Measured Cold-Cache DAX Studio Server Timings (`0.0%` SE Cache on Both)

| Benchmark Variant (`Clear on Run = ON`) | Total (ms) | FE (ms / %) | SE (ms / %) | SE Queries | SE Cache Hits | Datacache Rows / KB | Variance vs. Python Truth |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Variant A:** `FILTER(Fact, RELATED(...))` | `60 ms` | `44 ms` (`73.3%`) | `16 ms` (`26.7%`) | `2` | `0` (`0.0%`) | `726` rows (`9 KB`) | `$0.00` |
| **Variant B:** `KEEPFILTERS` Pushdown | `7 ms` | `3 ms` (`42.9%`) | `4 ms` (`57.1%`) | `1` | `0` (`0.0%`) | `11` rows (`1 KB`) | `$0.00` |
| **Refactored Delta (B vs. A)** | **`-88.33%` (`8.57x` faster)** | **`-93.18%`** | **`-75.00%`** | **`-1` scan** | **Both 100% Cold** | **`-98.48%` rows / `-88.89%` KB** | **`$0.00` Exact Parity** |

![Part B Variant A Cold-Cache Timings](../../docs/images/exp01_dax_variant_a_cold.png)
![Part B Variant B Cold-Cache Timings](../../docs/images/exp01_dax_variant_b_cold.png)

## 5. Parity Verification Gate Output (`$0.00` Across All 8 Categories)

| Category | Variant A (`AntiPattern_USD`) | Variant B (`Refactored_USD`) | `Variance_USD` |
| :--- | :--- | :--- | :--- |
| `Category_1` | `$20,147,801.25` | `$20,147,801.25` | `$0.00` |
| `Category_2` | `$20,722,251.25` | `$20,722,251.25` | `$0.00` |
| `Category_3` | `$19,729,005.00` | `$19,729,005.00` | `$0.00` |
| `Category_4` | `$20,605,517.50` | `$20,605,517.50` | `$0.00` |
| `Category_5` | `$20,385,143.75` | `$20,385,143.75` | `$0.00` |
| `Category_6` | `$19,304,007.50` | `$19,304,007.50` | `$0.00` |
| `Category_7` | `$20,450,816.25` | `$20,450,816.25` | `$0.00` |
| `Category_8` | `$19,822,203.75` | `$19,822,203.75` | `$0.00` |
| **Grand Total** | **`$161,166,746.25`** | **`$161,166,746.25`** | **`$0.00` (Matches Python Control Truth)** |

![Part B Parity Verification Gate](../../docs/images/exp01_dax_parity_gate.png)

## 6. Key Engineering Takeaway

Even on a modest `500,000`-row synthetic fact table, two unreferenced high-cardinality columns accounted for **`97.14%`** of fact-table memory (`51.01 MiB` out of `52.52 MiB`). Pruning them shrunk the fact table `34.92x` to `1.50 MiB`, and refactoring `FILTER(Fact, RELATED(...))` into direct `KEEPFILTERS` predicates cut cold-cache query latency by **`88.33%`** (`60 ms` to `7 ms`), slashed Formula Engine time by **`93.18%`** (`44 ms` to `3 ms`), and collapsed Storage Engine datacache materialization from `726` rows (`9 KB`, `2` scans) down to `11` rows (`1 KB`, `1` scan) with **`$0.00`** variance across every category.
