/*
 * File: sql/03_flatten_nested_ai_subqueries.sql
 * Author: Samuel Chinwendu Agu | Lead Technical Consultant & Solutions Architect
 * Purpose: Demonstrates rewriting an AI-generated 5-pass nested subquery over a
 *          multi-hundred-million-row fact table into a single-pass predicate-bounded
 *          CTE using conditional aggregation and window ranking, followed by a
 *          4-gate set-equivalence verification harness.
 */

CREATE OR ALTER VIEW rpt.vw_customer_q3_benchmark_legacy
AS
SELECT
    curr.Customer_Key,
    curr.Q3_2026_Sales,
    COALESCE((
        SELECT SUM(py.Extended_Net_Amount)
        FROM dbo.Fact_Orders_Large AS py
        WHERE py.Customer_Key = curr.Customer_Key
          AND py.Order_Status = 'INVOICED'
          AND py.Order_Date >= '2025-07-01' AND py.Order_Date < '2025-10-01'
    ), 0.00) AS Q3_2025_Sales,
    (
        SELECT MAX(lat.Order_Date)
        FROM dbo.Fact_Orders_Large AS lat
        WHERE lat.Customer_Key = curr.Customer_Key
          AND lat.Order_Status = 'INVOICED'
          AND lat.Order_Date < '2026-10-01'
    ) AS Latest_Invoiced_Date,
    (
        SELECT TOP (1) l2.Branch_Key
        FROM dbo.Fact_Orders_Large AS l2
        WHERE l2.Customer_Key = curr.Customer_Key
          AND l2.Order_Status = 'INVOICED'
          AND l2.Order_Date = (
              SELECT MAX(l3.Order_Date)
              FROM dbo.Fact_Orders_Large AS l3
              WHERE l3.Customer_Key = curr.Customer_Key
                AND l3.Order_Status = 'INVOICED'
                AND l3.Order_Date < '2026-10-01'
          )
        ORDER BY l2.Order_Line_ID DESC
    ) AS Latest_Branch_Key
FROM (
    SELECT
        Customer_Key,
        SUM(Extended_Net_Amount) AS Q3_2026_Sales
    FROM dbo.Fact_Orders_Large
    WHERE Order_Status = 'INVOICED'
      AND Order_Date >= '2026-07-01' AND Order_Date < '2026-10-01'
    GROUP BY Customer_Key
) AS curr;
GO

CREATE OR ALTER VIEW rpt.vw_customer_q3_benchmark_refactored
AS
WITH Single_Pass_Scan AS (
    SELECT
        f.Customer_Key,
        f.Branch_Key,
        f.Order_Date,
        CASE
            WHEN f.Order_Date >= '2026-07-01' AND f.Order_Date < '2026-10-01'
            THEN f.Extended_Net_Amount ELSE CAST(0.00 AS DECIMAL(19, 2))
        END AS Curr_Q3_Amt,
        CASE
            WHEN f.Order_Date >= '2025-07-01' AND f.Order_Date < '2025-10-01'
            THEN f.Extended_Net_Amount ELSE CAST(0.00 AS DECIMAL(19, 2))
        END AS Prior_Q3_Amt,
        ROW_NUMBER() OVER (
            PARTITION BY f.Customer_Key
            ORDER BY f.Order_Date DESC, f.Order_Line_ID DESC
        ) AS rn_latest
    FROM dbo.Fact_Orders_Large AS f
    WHERE f.Order_Status = 'INVOICED'
      AND f.Order_Date >= '2025-07-01'
      AND f.Order_Date <  '2026-10-01'
)
SELECT
    Customer_Key,
    SUM(Curr_Q3_Amt) AS Q3_2026_Sales,
    SUM(Prior_Q3_Amt) AS Q3_2025_Sales,
    MAX(CASE WHEN rn_latest = 1 THEN Order_Date END) AS Latest_Invoiced_Date,
    MAX(CASE WHEN rn_latest = 1 THEN Branch_Key END) AS Latest_Branch_Key
FROM Single_Pass_Scan
GROUP BY Customer_Key
HAVING SUM(Curr_Q3_Amt) > 0.00;
GO

SELECT
    'Legacy' AS Version_Tag,
    COUNT_BIG(*) AS Row_Cnt,
    COUNT_BIG(DISTINCT Customer_Key) AS Distinct_Grain_Cnt,
    SUM(Q3_2026_Sales) AS Sum_Q3_2026,
    SUM(Q3_2025_Sales) AS Sum_Q3_2025,
    CHECKSUM_AGG(BINARY_CHECKSUM(Customer_Key, Q3_2026_Sales, Q3_2025_Sales, Latest_Invoiced_Date, Latest_Branch_Key)) AS Set_Checksum
FROM rpt.vw_customer_q3_benchmark_legacy
UNION ALL
SELECT
    'Refactored' AS Version_Tag,
    COUNT_BIG(*) AS Row_Cnt,
    COUNT_BIG(DISTINCT Customer_Key) AS Distinct_Grain_Cnt,
    SUM(Q3_2026_Sales) AS Sum_Q3_2026,
    SUM(Q3_2025_Sales) AS Sum_Q3_2025,
    CHECKSUM_AGG(BINARY_CHECKSUM(Customer_Key, Q3_2026_Sales, Q3_2025_Sales, Latest_Invoiced_Date, Latest_Branch_Key)) AS Set_Checksum
FROM rpt.vw_customer_q3_benchmark_refactored;

SELECT 'IN_LEGACY_NOT_REFACTORED' AS Diff_Direction, *
FROM (
    SELECT * FROM rpt.vw_customer_q3_benchmark_legacy
    EXCEPT
    SELECT * FROM rpt.vw_customer_q3_benchmark_refactored
) AS d1
UNION ALL
SELECT 'IN_REFACTORED_NOT_LEGACY' AS Diff_Direction, *
FROM (
    SELECT * FROM rpt.vw_customer_q3_benchmark_refactored
    EXCEPT
    SELECT * FROM rpt.vw_customer_q3_benchmark_legacy
) AS d2;
