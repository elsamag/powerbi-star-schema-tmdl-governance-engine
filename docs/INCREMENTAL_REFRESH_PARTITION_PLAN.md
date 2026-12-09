# Incremental Refresh Policy & Generated Partition Schedule (`Fact_Sales_Lines`)

## 1. TMDL `refreshPolicy` Specification
Configured directly inside `CommercialDistribution.SemanticModel/definition/tables/Fact_Sales_Lines.tmdl` (and mirrored on `Fact_Returns.tmdl`):

| Property | Value | Operational Effect |
| :--- | :--- | :--- |
| `policyType` | `basic` | Standard Power BI Service managed rolling-window partitioning |
| `mode` | `import` (default) | Pure VertiPaq Import partitions (zero DirectQuery hybrid partition) |
| `rollingWindowGranularity` | `year` | Historical archive bucketed at calendar-year grain |
| `rollingWindowPeriods` | `3` | Archives 3 complete prior calendar years plus current year-to-date |
| `incrementalGranularity` | `day` | Active rolling refresh window partitioned at daily grain |
| `incrementalPeriods` | `30` | Refreshes the trailing 30 complete days on each scheduled run |
| `incrementalPeriodsOffset` | `-1` | Only refresh complete days (excludes partial current UTC day) |
| `pollingExpression` | Omitted intentionally | `DetectDataChanges` requires a separate upstream `Modified_UTC` watermark column; binding it to `Order_UTC` is an anti-pattern |
| Boundary predicate | `[Order_UTC] >= RangeStart and [Order_UTC] < RangeEnd` | Strict half-open window preventing midnight `00:00:00` duplication across adjacent partitions (`EIS_CUSTOM_REFRESH_005`) |

## 2. Exact Partition List Created on Publish (`effectiveDate = 2026-12-09`)
When Power BI Service executes `ApplyRefreshPolicy` on **`2026-12-09`** (with `incrementalPeriodsOffset = -1`), the engine creates **`45` Import partitions** (`3` archive years, `3` archive quarters, `1` archive month, `8` archived early-November daily partitions awaiting monthly merge into `2026Q411`, and `30` active rolling daily partitions from `2026-11-09` through `2026-12-08`):

| Partition Name | RangeStart (Inclusive) | RangeEnd (Exclusive) | Window Tier | Daily Refresh Behavior |
| :--- | :--- | :--- | :--- | :--- |
| `2023` | `2023-01-01 00:00:00` | `2024-01-01 00:00:00` | Archive (Year) | Static after initial load |
| `2024` | `2024-01-01 00:00:00` | `2025-01-01 00:00:00` | Archive (Year) | Static after initial load |
| `2025` | `2025-01-01 00:00:00` | `2026-01-01 00:00:00` | Archive (Year) | Static after initial load |
| `2026Q1` | `2026-01-01 00:00:00` | `2026-04-01 00:00:00` | Archive (Quarter) | Static after initial load |
| `2026Q2` | `2026-04-01 00:00:00` | `2026-07-01 00:00:00` | Archive (Quarter) | Static after initial load |
| `2026Q3` | `2026-07-01 00:00:00` | `2026-10-01 00:00:00` | Archive (Quarter) | Static after initial load |
| `2026Q410` | `2026-10-01 00:00:00` | `2026-11-01 00:00:00` | Archive (Month) | Static after initial load |
| `2026Q41101` | `2026-11-01 00:00:00` | `2026-11-02 00:00:00` | Archive (Day; merges into `2026Q411` on roll) | Static |
| `2026Q41102` | `2026-11-02 00:00:00` | `2026-11-03 00:00:00` | Archive (Day; merges into `2026Q411` on roll) | Static |
| `2026Q41103` | `2026-11-03 00:00:00` | `2026-11-04 00:00:00` | Archive (Day; merges into `2026Q411` on roll) | Static |
| `2026Q41104` | `2026-11-04 00:00:00` | `2026-11-05 00:00:00` | Archive (Day; merges into `2026Q411` on roll) | Static |
| `2026Q41105` | `2026-11-05 00:00:00` | `2026-11-06 00:00:00` | Archive (Day; merges into `2026Q411` on roll) | Static |
| `2026Q41106` | `2026-11-06 00:00:00` | `2026-11-07 00:00:00` | Archive (Day; merges into `2026Q411` on roll) | Static |
| `2026Q41107` | `2026-11-07 00:00:00` | `2026-11-08 00:00:00` | Archive (Day; merges into `2026Q411` on roll) | Static |
| `2026Q41108` | `2026-11-08 00:00:00` | `2026-11-09 00:00:00` | Archive (Day; merges into `2026Q411` on roll) | Static |
| `2026Q41109` | `2026-11-09 00:00:00` | `2026-11-10 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41110` | `2026-11-10 00:00:00` | `2026-11-11 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41111` | `2026-11-11 00:00:00` | `2026-11-12 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41112` | `2026-11-12 00:00:00` | `2026-11-13 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41113` | `2026-11-13 00:00:00` | `2026-11-14 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41114` | `2026-11-14 00:00:00` | `2026-11-15 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41115` | `2026-11-15 00:00:00` | `2026-11-16 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41116` | `2026-11-16 00:00:00` | `2026-11-17 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41117` | `2026-11-17 00:00:00` | `2026-11-18 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41118` | `2026-11-18 00:00:00` | `2026-11-19 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41119` | `2026-11-19 00:00:00` | `2026-11-20 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41120` | `2026-11-20 00:00:00` | `2026-11-21 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41121` | `2026-11-21 00:00:00` | `2026-11-22 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41122` | `2026-11-22 00:00:00` | `2026-11-23 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41123` | `2026-11-23 00:00:00` | `2026-11-24 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41124` | `2026-11-24 00:00:00` | `2026-11-25 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41125` | `2026-11-25 00:00:00` | `2026-11-26 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41126` | `2026-11-26 00:00:00` | `2026-11-27 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41127` | `2026-11-27 00:00:00` | `2026-11-28 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41128` | `2026-11-28 00:00:00` | `2026-11-29 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41129` | `2026-11-29 00:00:00` | `2026-11-30 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41130` | `2026-11-30 00:00:00` | `2026-12-01 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41201` | `2026-12-01 00:00:00` | `2026-12-02 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41202` | `2026-12-02 00:00:00` | `2026-12-03 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41203` | `2026-12-03 00:00:00` | `2026-12-04 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41204` | `2026-12-04 00:00:00` | `2026-12-05 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41205` | `2026-12-05 00:00:00` | `2026-12-06 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41206` | `2026-12-06 00:00:00` | `2026-12-07 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41207` | `2026-12-07 00:00:00` | `2026-12-08 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |
| `2026Q41208` | `2026-12-08 00:00:00` | `2026-12-09 00:00:00` | Incremental (Rolling 30D) | Refreshed daily |

## 3. Out-of-Window Backfill Note
Late-arriving ERP credit memos older than 30 days (for example inside `2025` or `2026Q2`) are reloaded via targeted XMLA TMSL (`xmla/reload_single_historical_partition.tmsl.json`) against the exact affected partition name without re-running `ApplyRefreshPolicy` across historical years.
