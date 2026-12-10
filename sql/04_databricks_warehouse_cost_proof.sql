/*
 * File: sql/04_databricks_warehouse_cost_proof.sql
 * Author: Samuel Chinwendu Agu | Lead Technical Consultant & Solutions Architect
 * Purpose: Pre- vs Post-Refactor Databricks SQL Warehouse Cost Proof for Power BI Refreshes
 *          using Unity Catalog system.query.history, system.billing.usage, and
 *          system.billing.list_prices.
 *
 * Architectural Billing Note (Converting Bytes Read and Warehouse Time into Dollars):
 *   1. Databricks SQL Warehouses do NOT bill per byte scanned (unlike BigQuery). They bill
 *      in DBUs per active warehouse uptime hour (usage_quantity * unit_price_usd), determined
 *      by warehouse T-shirt size, autoscaled cluster count, and SKU (Serverless / Pro / Classic).
 *   2. system.billing.usage records warehouse-level DBU consumption per hourly window keyed
 *      by usage_metadata.warehouse_id and has NO statement_id column.
 *   3. Therefore, rigorous cost proof requires TWO complementary layers:
 *      - Layer A (Exact Invoice Ground Truth): Total daily/period warehouse DBUs and USD from
 *        system.billing.usage joined temporally to system.billing.list_prices (pre vs post cutover).
 *      - Layer B (Shared-Warehouse SPN Attribution): Bucketing system.query.history and
 *        system.billing.usage by (warehouse_id, hour) and allocating each hour's warehouse USD
 *        to the Power BI Service Principal strictly by its share of total_task_duration_ms
 *        (CPU-seconds across worker cores, avoiding wall-clock queue distortion).
 *   4. How cutting read_bytes by 85% to 95% lowers actual dollars: fewer Parquet/Delta files
 *      scanned shrinks total_task_duration_ms and wall-clock refresh duration, stops autoscaling
 *      to extra clusters, allows warehouse right-sizing (e.g. Large -> Small), and stops
 *      overlapping refresh schedules from continuously resetting the 5-minute auto-stop timer.
 *   5. Replace list_prices.pricing.default with your contracted DBU rate if an Enterprise
 *      discount applies; note that idle auto-stop tail minutes and cold-start overhead are
 *      shared warehouse-hour costs rather than per-statement charges.
 */

/* =========================================================================
 * PARAMETERS (Databricks SQL Widgets / Session Variables)
 * ========================================================================= */
/* Example values:
 *   :warehouse_id        = 'a1b2c3d4e5f67890'
 *   :pbi_spn_id          = '00000000-1111-2222-3333-444444444444'  (Entra ID App ID / executed_by)
 *   :pre_start_ts        = TIMESTAMP '2026-10-01 00:00:00'
 *   :cutover_ts          = TIMESTAMP '2026-11-01 00:00:00'
 *   :post_end_ts         = TIMESTAMP '2026-12-01 00:00:00'
 */

/* =========================================================================
 * LAYER A: PRE- vs POST-CHANGE POWER BI SPN SCAN & CPU PROFILE
 * Source: system.query.history
 * ========================================================================= */
WITH spn_queries AS (
    SELECT
        CASE
            WHEN start_time >= :pre_start_ts AND start_time < :cutover_ts THEN '01_PRE_REFACTOR'
            WHEN start_time >= :cutover_ts   AND start_time < :post_end_ts THEN '02_POST_REFACTOR'
        END AS benchmark_period,
        statement_id,
        DATE_TRUNC('HOUR', start_time) AS usage_hour_utc,
        DATE(start_time) AS query_date,
        executed_by,
        client_application,
        compute.warehouse_id AS warehouse_id,
        COALESCE(read_bytes, 0) AS read_bytes,
        COALESCE(read_rows, 0) AS read_rows,
        COALESCE(produced_rows, 0) AS produced_rows,
        COALESCE(total_duration_ms, 0) AS total_duration_ms,
        COALESCE(execution_duration_ms, 0) AS execution_duration_ms,
        COALESCE(total_task_duration_ms, 0) AS total_task_duration_ms
    FROM system.query.history
    WHERE compute.warehouse_id = :warehouse_id
      AND LOWER(executed_by) = LOWER(:pbi_spn_id)
      AND statement_type = 'SELECT'
      AND execution_status = 'FINISHED'
      AND start_time >= :pre_start_ts
      AND start_time <  :post_end_ts
)
SELECT
    benchmark_period,
    COUNT(DISTINCT query_date) AS active_days,
    COUNT(*) AS pbi_select_queries,
    ROUND(SUM(read_bytes) / POWER(1024.0, 3), 2) AS total_read_gb,
    ROUND(AVG(read_bytes) / POWER(1024.0, 2), 2) AS avg_read_mb_per_query,
    ROUND(SUM(total_duration_ms) / 3600000.0, 2) AS total_wall_clock_hours,
    ROUND(SUM(total_task_duration_ms) / 3600000.0, 2) AS total_cpu_task_hours,
    ROUND(AVG(execution_duration_ms) / 1000.0, 2) AS avg_exec_seconds
FROM spn_queries
GROUP BY benchmark_period
ORDER BY benchmark_period;


/* =========================================================================
 * LAYER B: EXACT WAREHOUSE BILLED DBUs + HOURLY SPN DOLLAR ATTRIBUTION
 * Sources: system.billing.usage + system.billing.list_prices + system.query.history
 * ========================================================================= */
WITH warehouse_hourly_billing AS (
    SELECT
        CASE
            WHEN u.usage_start_time >= :pre_start_ts AND u.usage_start_time < :cutover_ts THEN '01_PRE_REFACTOR'
            WHEN u.usage_start_time >= :cutover_ts   AND u.usage_start_time < :post_end_ts THEN '02_POST_REFACTOR'
        END AS benchmark_period,
        u.usage_metadata.warehouse_id AS warehouse_id,
        DATE_TRUNC('HOUR', u.usage_start_time) AS usage_hour_utc,
        u.sku_name,
        SUM(u.usage_quantity) AS warehouse_dbus,
        SUM(u.usage_quantity * CAST(lp.pricing.default AS DECIMAL(18, 6))) AS warehouse_list_usd
    FROM system.billing.usage AS u
    INNER JOIN system.billing.list_prices AS lp
        ON u.sku_name = lp.sku_name
       AND u.cloud = lp.cloud
       AND u.usage_end_time >= lp.price_start_time
       AND (lp.price_end_time IS NULL OR u.usage_end_time < lp.price_end_time)
    WHERE u.usage_metadata.warehouse_id = :warehouse_id
      AND u.usage_start_time >= :pre_start_ts
      AND u.usage_start_time <  :post_end_ts
    GROUP BY
        CASE
            WHEN u.usage_start_time >= :pre_start_ts AND u.usage_start_time < :cutover_ts THEN '01_PRE_REFACTOR'
            WHEN u.usage_start_time >= :cutover_ts   AND u.usage_start_time < :post_end_ts THEN '02_POST_REFACTOR'
        END,
        u.usage_metadata.warehouse_id,
        DATE_TRUNC('HOUR', u.usage_start_time),
        u.sku_name
),
hourly_query_cpu_share AS (
    SELECT
        compute.warehouse_id AS warehouse_id,
        DATE_TRUNC('HOUR', start_time) AS usage_hour_utc,
        SUM(COALESCE(total_task_duration_ms, 0)) AS all_users_task_ms,
        SUM(
            CASE
                WHEN LOWER(executed_by) = LOWER(:pbi_spn_id)
                THEN COALESCE(total_task_duration_ms, 0)
                ELSE 0
            END
        ) AS pbi_spn_task_ms,
        SUM(
            CASE
                WHEN LOWER(executed_by) = LOWER(:pbi_spn_id)
                THEN COALESCE(read_bytes, 0)
                ELSE 0
            END
        ) AS pbi_spn_read_bytes
    FROM system.query.history
    WHERE compute.warehouse_id = :warehouse_id
      AND execution_status = 'FINISHED'
      AND start_time >= :pre_start_ts
      AND start_time <  :post_end_ts
    GROUP BY
        compute.warehouse_id,
        DATE_TRUNC('HOUR', start_time)
),
hourly_attributed AS (
    SELECT
        b.benchmark_period,
        b.usage_hour_utc,
        b.sku_name,
        b.warehouse_dbus,
        b.warehouse_list_usd,
        COALESCE(q.pbi_spn_read_bytes, 0) AS pbi_spn_read_bytes,
        CASE
            WHEN COALESCE(q.all_users_task_ms, 0) > 0
            THEN CAST(q.pbi_spn_task_ms AS DOUBLE) / CAST(q.all_users_task_ms AS DOUBLE)
            ELSE 0.0
        END AS pbi_cpu_share_ratio
    FROM warehouse_hourly_billing AS b
    LEFT JOIN hourly_query_cpu_share AS q
        ON b.warehouse_id = q.warehouse_id
       AND b.usage_hour_utc = q.usage_hour_utc
)
SELECT
    benchmark_period,
    sku_name,
    COUNT(DISTINCT usage_hour_utc) AS billed_active_hours,
    ROUND(SUM(warehouse_dbus), 2) AS total_warehouse_dbus,
    ROUND(SUM(warehouse_list_usd), 2) AS total_warehouse_list_usd,
    ROUND(SUM(pbi_spn_read_bytes) / POWER(1024.0, 3), 2) AS pbi_spn_read_gb,
    ROUND(SUM(warehouse_dbus * pbi_cpu_share_ratio), 2) AS estimated_pbi_spn_dbus,
    ROUND(SUM(warehouse_list_usd * pbi_cpu_share_ratio), 2) AS estimated_pbi_spn_list_usd,
    ROUND(
        CASE
            WHEN SUM(pbi_spn_read_bytes) > 0
            THEN SUM(warehouse_list_usd * pbi_cpu_share_ratio) / (SUM(pbi_spn_read_bytes) / POWER(1024.0, 4))
            ELSE 0.0
        END,
        2
    ) AS effective_usd_per_tb_scanned
FROM hourly_attributed
GROUP BY benchmark_period, sku_name
ORDER BY benchmark_period, sku_name;
