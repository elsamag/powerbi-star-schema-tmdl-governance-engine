/* ============================================================================
   File:        sql/databricks_powerbi_cost_audit.sql
   Author:      Samuel Chinwendu Agu (Lead Solutions Architect)
   Purpose:     MJ Insight Round-3 Item 4: Databricks SQL Warehouse Cost Audit
                & Power BI Service Principal Attribution (Before vs. After)
   Dialect:     Databricks SQL (Unity Catalog System Tables)
   Tables Used: system.query.history
                system.billing.usage
                system.billing.list_prices
                (Optional Beta Check: system.billing.attributed_cost)
   ============================================================================
   METHODOLOGY & BILLING CAVEATS (EXPLICIT PRACTITIONER DISCLOSURE):
   1. system.billing.usage meters compute in DBUs at warehouse + hourly bucket
      granularity (usage_metadata.warehouse_id + usage_start_time/usage_end_time).
      It does NOT contain a statement_id foreign key.
   2. system.query.history captures per-statement telemetry (statement_id,
      executed_by, compute.warehouse_id, read_bytes, total_task_duration_ms)
      but does NOT contain a DBU or USD cost column.
   3. Therefore, Query 3 performs proportional cost allocation inside each
      (workspace_id, warehouse_id, usage_hour) bucket weighted by
      total_task_duration_ms (actual distributed CPU time across worker slots,
      far more accurate than wall-clock duration which includes queue wait).
   4. List Cost vs. Invoice Cost: system.billing.list_prices is an SCD Type 2
      table of published list rates (pricing.default). Apply a contractual
      discount multiplier (e.g., 1 - discount_pct) if reconciling to invoice.
   5. Classic/Pro vs. Serverless Warehouses: Pro/Classic warehouses bill for
      cluster uptime including idle auto-stop windows (cloud VM/storage costs
      appear in Azure/AWS bills, not system.billing.usage). A lightweight query
      running alone on an otherwise idle warehouse absorbs that hour's uptime
      under proportional allocation, so always review Query 2 (warehouse totals)
      alongside Query 3 (SPN share).
   ============================================================================ */

/* ----------------------------------------------------------------------------
   PARAMETERS (Replace literals or bind as Databricks SQL widgets)
   ---------------------------------------------------------------------------- */
DECLARE OR REPLACE VARIABLE p_pbi_spn        STRING    DEFAULT 'spn-powerbi-prod-refresh@clientdomain.com';
DECLARE OR REPLACE VARIABLE p_warehouse_id   STRING    DEFAULT 'wh_prod_bi_01';
DECLARE OR REPLACE VARIABLE p_before_start   TIMESTAMP DEFAULT TIMESTAMP '2026-10-01 00:00:00';
DECLARE OR REPLACE VARIABLE p_before_end     TIMESTAMP DEFAULT TIMESTAMP '2026-10-31 23:59:59';
DECLARE OR REPLACE VARIABLE p_after_start    TIMESTAMP DEFAULT TIMESTAMP '2026-11-01 00:00:00';
DECLARE OR REPLACE VARIABLE p_after_end      TIMESTAMP DEFAULT TIMESTAMP '2026-11-30 23:59:59';
DECLARE OR REPLACE VARIABLE p_discount_rate  DOUBLE    DEFAULT 0.00; /* Set e.g. 0.15 for 15% EA discount */


/* ============================================================================
   QUERY 1: ISOLATE POWER BI SERVICE PRINCIPAL SCAN & FOLDING BOTTLENECKS
   Purpose: Rank the top TB-scanning queries fired by the Power BI refresh SPN
            to catch broken Power Query folding, SELECT *, and unpruned scans.
   ============================================================================ */
WITH spn_queries AS (
    SELECT
        workspace_id,
        compute.warehouse_id                             AS warehouse_id,
        statement_id,
        executed_by,
        client_application,
        execution_status,
        start_time,
        end_time,
        COALESCE(read_bytes, 0)                          AS read_bytes,
        COALESCE(read_rows, 0)                           AS read_rows,
        COALESCE(total_duration_ms, 0)                   AS wall_duration_ms,
        COALESCE(total_task_duration_ms, execution_duration_ms, 0) AS cpu_task_ms,
        LEFT(REGEXP_REPLACE(statement_text, '\\s+', ' '), 180)   AS query_fingerprint,
        CASE
            WHEN UPPER(statement_text) LIKE '%SELECT *%' THEN 'LIKELY_WIDE_SELECT_STAR'
            WHEN UPPER(statement_text) NOT LIKE '%WHERE%' THEN 'UNFILTERED_FULL_SCAN'
            ELSE 'FILTERED_QUERY'
        END                                              AS scan_pattern_flag
    FROM system.query.history
    WHERE compute.warehouse_id = p_warehouse_id
      AND (
            LOWER(executed_by) = LOWER(p_pbi_spn)
            OR LOWER(COALESCE(client_application, '')) LIKE '%power%bi%'
          )
      AND start_time >= p_before_start
      AND start_time <  p_after_end
      AND execution_status IN ('FINISHED', 'FAILED', 'CANCELED')
)
SELECT
    CASE
        WHEN start_time < p_after_start THEN '1_BEFORE_REFACTOR'
        ELSE '2_AFTER_REFACTOR'
    END                                                  AS audit_window,
    scan_pattern_flag,
    query_fingerprint,
    COUNT(*)                                             AS execution_count,
    ROUND(SUM(read_bytes) / POWER(1024.0, 4), 4)         AS total_tb_read,
    ROUND(AVG(read_bytes) / POWER(1024.0, 3), 2)         AS avg_gb_per_run,
    ROUND(SUM(cpu_task_ms) / 3600000.0, 2)               AS total_task_cpu_hours,
    ROUND(PERCENTILE_APPROX(wall_duration_ms, 0.95) / 1000.0, 1) AS p95_wall_sec
FROM spn_queries
GROUP BY 1, 2, 3
ORDER BY audit_window, total_tb_read DESC
LIMIT 50;


/* ============================================================================
   QUERY 2: WAREHOUSE-LEVEL DBU & LIST-PRICE USD SPEND (SCD TYPE-2 PRICE JOIN)
   Purpose: Establish exact billed DBU and USD ground truth on the target SQL
            warehouse before attributing query-level shares.
   ============================================================================ */
WITH warehouse_hourly_cost AS (
    SELECT
        u.workspace_id,
        u.usage_metadata.warehouse_id                    AS warehouse_id,
        DATE_TRUNC('hour', u.usage_start_time)           AS usage_hour,
        u.sku_name,
        u.usage_unit,
        SUM(u.usage_quantity)                            AS total_dbus,
        SUM(u.usage_quantity * lp.pricing.default)       AS list_cost_usd,
        SUM(u.usage_quantity * lp.pricing.default * (1.0 - p_discount_rate)) AS est_net_cost_usd
    FROM system.billing.usage u
    INNER JOIN system.billing.list_prices lp
        ON  u.cloud            = lp.cloud
        AND u.sku_name         = lp.sku_name
        AND u.usage_unit       = lp.usage_unit
        AND u.usage_start_time >= lp.price_start_time
        AND (u.usage_end_time  <= lp.price_end_time OR lp.price_end_time IS NULL)
    WHERE u.usage_metadata.warehouse_id = p_warehouse_id
      AND u.usage_start_time >= p_before_start
      AND u.usage_start_time <  p_after_end
    GROUP BY 1, 2, 3, 4, 5
)
SELECT
    CASE
        WHEN usage_hour < p_after_start THEN '1_BEFORE_REFACTOR'
        ELSE '2_AFTER_REFACTOR'
    END                                                  AS audit_window,
    sku_name,
    COUNT(DISTINCT DATE(usage_hour))                     AS active_days,
    ROUND(SUM(total_dbus), 2)                            AS total_warehouse_dbus,
    ROUND(SUM(list_cost_usd), 2)                         AS total_list_usd,
    ROUND(SUM(est_net_cost_usd), 2)                      AS total_est_net_usd
FROM warehouse_hourly_cost
GROUP BY 1, 2
ORDER BY 1, 2;


/* ============================================================================
   QUERY 3: PROPORTIONAL BYTES / CPU-TIME TO USD ALLOCATION FOR POWER BI SPN
   Purpose: Convert Power BI service principal query telemetry (TB scanned and
            task CPU time) into allocated DBUs and USD per hourly billing slice,
            then compare Before vs. After windows side by side.
   Note:    Where system.billing.attributed_cost (Beta) is enabled in the
            account, cross-check Query 3 against Databricks native query-share
            estimates for validation.
   ============================================================================ */
WITH warehouse_hourly_billing AS (
    SELECT
        u.workspace_id,
        u.usage_metadata.warehouse_id                    AS warehouse_id,
        DATE_TRUNC('hour', u.usage_start_time)           AS usage_hour,
        SUM(u.usage_quantity)                            AS wh_hour_dbus,
        SUM(u.usage_quantity * lp.pricing.default * (1.0 - p_discount_rate)) AS wh_hour_usd
    FROM system.billing.usage u
    INNER JOIN system.billing.list_prices lp
        ON  u.cloud            = lp.cloud
        AND u.sku_name         = lp.sku_name
        AND u.usage_unit       = lp.usage_unit
        AND u.usage_start_time >= lp.price_start_time
        AND (u.usage_end_time  <= lp.price_end_time OR lp.price_end_time IS NULL)
    WHERE u.usage_metadata.warehouse_id = p_warehouse_id
      AND u.usage_start_time >= p_before_start
      AND u.usage_start_time <  p_after_end
    GROUP BY 1, 2, 3
),
hourly_query_activity AS (
    SELECT
        workspace_id,
        compute.warehouse_id                             AS warehouse_id,
        DATE_TRUNC('hour', start_time)                   AS usage_hour,
        CASE
            WHEN LOWER(executed_by) = LOWER(p_pbi_spn)
              OR LOWER(COALESCE(client_application, '')) LIKE '%power%bi%'
            THEN 'POWER_BI_SPN'
            ELSE 'OTHER_WORKLOADS'
        END                                              AS workload_group,
        COUNT(*)                                         AS query_count,
        SUM(COALESCE(read_bytes, 0))                     AS group_read_bytes,
        SUM(COALESCE(total_task_duration_ms, execution_duration_ms, 0)) AS group_task_ms
    FROM system.query.history
    WHERE compute.warehouse_id = p_warehouse_id
      AND start_time >= p_before_start
      AND start_time <  p_after_end
    GROUP BY 1, 2, 3, 4
),
hourly_shares AS (
    SELECT
        q.workspace_id,
        q.warehouse_id,
        q.usage_hour,
        q.workload_group,
        q.query_count,
        q.group_read_bytes,
        q.group_task_ms,
        SUM(q.group_task_ms) OVER (
            PARTITION BY q.workspace_id, q.warehouse_id, q.usage_hour
        )                                                AS wh_hour_total_task_ms,
        b.wh_hour_dbus,
        b.wh_hour_usd
    FROM hourly_query_activity q
    INNER JOIN warehouse_hourly_billing b
        ON  q.workspace_id = b.workspace_id
        AND q.warehouse_id = b.warehouse_id
        AND q.usage_hour   = b.usage_hour
),
allocated_by_window AS (
    SELECT
        CASE
            WHEN usage_hour < p_after_start THEN 'BEFORE'
            ELSE 'AFTER'
        END                                              AS window_tag,
        workload_group,
        SUM(query_count)                                 AS total_queries,
        SUM(group_read_bytes) / POWER(1024.0, 4)         AS tb_scanned,
        SUM(group_task_ms) / 3600000.0                   AS task_cpu_hours,
        SUM(
            CASE
                WHEN wh_hour_total_task_ms > 0
                THEN wh_hour_dbus * (group_task_ms / CAST(wh_hour_total_task_ms AS DOUBLE))
                ELSE 0.0
            END
        )                                                AS allocated_dbus,
        SUM(
            CASE
                WHEN wh_hour_total_task_ms > 0
                THEN wh_hour_usd * (group_task_ms / CAST(wh_hour_total_task_ms AS DOUBLE))
                ELSE 0.0
            END
        )                                                AS allocated_usd
    FROM hourly_shares
    GROUP BY 1, 2
),
pivoted AS (
    SELECT
        workload_group,
        MAX(CASE WHEN window_tag = 'BEFORE' THEN total_queries  END) AS queries_before,
        MAX(CASE WHEN window_tag = 'AFTER'  THEN total_queries  END) AS queries_after,
        MAX(CASE WHEN window_tag = 'BEFORE' THEN tb_scanned     END) AS tb_before,
        MAX(CASE WHEN window_tag = 'AFTER'  THEN tb_scanned     END) AS tb_after,
        MAX(CASE WHEN window_tag = 'BEFORE' THEN task_cpu_hours END) AS cpu_hrs_before,
        MAX(CASE WHEN window_tag = 'AFTER'  THEN task_cpu_hours END) AS cpu_hrs_after,
        MAX(CASE WHEN window_tag = 'BEFORE' THEN allocated_dbus END) AS dbus_before,
        MAX(CASE WHEN window_tag = 'AFTER'  THEN allocated_dbus END) AS dbus_after,
        MAX(CASE WHEN window_tag = 'BEFORE' THEN allocated_usd  END) AS usd_before,
        MAX(CASE WHEN window_tag = 'AFTER'  THEN allocated_usd  END) AS usd_after
    FROM allocated_by_window
    GROUP BY workload_group
)
SELECT
    workload_group,
    queries_before,
    queries_after,
    ROUND(tb_before, 3)                                  AS tb_scanned_before,
    ROUND(tb_after, 3)                                   AS tb_scanned_after,
    ROUND((tb_after - tb_before) / NULLIF(tb_before, 0) * 100.0, 2) AS tb_delta_pct,
    ROUND(cpu_hrs_before, 2)                             AS cpu_hrs_before,
    ROUND(cpu_hrs_after, 2)                              AS cpu_hrs_after,
    ROUND(dbus_before, 2)                                AS allocated_dbus_before,
    ROUND(dbus_after, 2)                                 AS allocated_dbus_after,
    ROUND(usd_before, 2)                                 AS est_usd_before,
    ROUND(usd_after, 2)                                  AS est_usd_after,
    ROUND(usd_after - usd_before, 2)                     AS est_usd_savings,
    ROUND((usd_after - usd_before) / NULLIF(usd_before, 0) * 100.0, 2) AS usd_delta_pct,
    ROUND(usd_before / NULLIF(tb_before, 0), 2)          AS est_usd_per_tb_before,
    ROUND(usd_after  / NULLIF(tb_after, 0), 2)           AS est_usd_per_tb_after
FROM pivoted
ORDER BY workload_group;


/* ============================================================================
   QUERY 4: UNATTRIBUTED IDLE-TIME RECONCILIATION CHECK
   Purpose: Quantify warehouse hours billed with zero SQL queries (idle burn
            before auto-stop) so finance sees the split between active Power BI
            query cost and pure warehouse auto-stop waste.
   ============================================================================ */
WITH wh_billing AS (
    SELECT
        u.workspace_id,
        u.usage_metadata.warehouse_id                    AS warehouse_id,
        DATE_TRUNC('hour', u.usage_start_time)           AS usage_hour,
        SUM(u.usage_quantity)                            AS wh_dbus,
        SUM(u.usage_quantity * lp.pricing.default * (1.0 - p_discount_rate)) AS wh_usd
    FROM system.billing.usage u
    INNER JOIN system.billing.list_prices lp
        ON  u.cloud            = lp.cloud
        AND u.sku_name         = lp.sku_name
        AND u.usage_unit       = lp.usage_unit
        AND u.usage_start_time >= lp.price_start_time
        AND (u.usage_end_time  <= lp.price_end_time OR lp.price_end_time IS NULL)
    WHERE u.usage_metadata.warehouse_id = p_warehouse_id
      AND u.usage_start_time >= p_before_start
      AND u.usage_start_time <  p_after_end
    GROUP BY 1, 2, 3
),
active_hours AS (
    SELECT DISTINCT
        workspace_id,
        compute.warehouse_id                             AS warehouse_id,
        DATE_TRUNC('hour', start_time)                   AS usage_hour
    FROM system.query.history
    WHERE compute.warehouse_id = p_warehouse_id
      AND start_time >= p_before_start
      AND start_time <  p_after_end
)
SELECT
    CASE
        WHEN b.usage_hour < p_after_start THEN '1_BEFORE_REFACTOR'
        ELSE '2_AFTER_REFACTOR'
    END                                                  AS audit_window,
    CASE
        WHEN a.usage_hour IS NULL THEN 'IDLE_ZERO_QUERY_HOURS'
        ELSE 'ACTIVE_QUERY_HOURS'
    END                                                  AS hour_classification,
    COUNT(*)                                             AS billed_hours,
    ROUND(SUM(b.wh_dbus), 2)                             AS total_dbus,
    ROUND(SUM(b.wh_usd), 2)                              AS total_est_usd
FROM wh_billing b
LEFT JOIN active_hours a
    ON  b.workspace_id = a.workspace_id
    AND b.warehouse_id = a.warehouse_id
    AND b.usage_hour   = a.usage_hour
GROUP BY 1, 2
ORDER BY 1, 2;
