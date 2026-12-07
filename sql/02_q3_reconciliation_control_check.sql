/*
 * File: sql/02_q3_reconciliation_control_check.sql
 * Author: Samuel Chinwendu Agu | Lead Technical Consultant & Solutions Architect
 * Purpose:
 *   Part A: Production T-SQL control query executed against rpt.vw_fact_sales_lines
 *           and rpt.vw_fact_returns to anchor 3-way reconciliation ($0.00 variance).
 *   Part B: Self-contained deterministic synthetic seed harness reproducing the exact
 *           +$426,146.25 (+30.00%) legacy matrix Grand Total overstatement:
 *             Legacy Non-Additive (*:* CRM join) : $1,846,633.75
 *             True SQL & Refactored SUMX Total   : $1,420,487.50
 *             Variance                           : +$426,146.25 (+30.00%)
 */

/* =========================================================================
 * PART A: PRODUCTION UPSTREAM SQL CONTROL QUERY (Q3 WINDOW)
 * ========================================================================= */
WITH Q3_Sales AS (
    SELECT
        ROUND(SUM(
            CAST(Order_Qty AS DECIMAL(19, 4))
            * Unit_Sell_Price
            * (1.0 - Line_Discount_Rate)
        ), 2) AS Sales_After_Discount,
        COUNT_BIG(*) AS Sales_Line_Rows
    FROM rpt.vw_fact_sales_lines
    WHERE Order_Date_Key BETWEEN 20260701 AND 20260930
),
Q3_Returns AS (
    SELECT
        ROUND(SUM(
            CAST(Return_Qty AS DECIMAL(19, 4)) * Unit_Refund_Price
        ), 2) AS Credit_Memo_Returns,
        COUNT_BIG(*) AS Return_Line_Rows
    FROM rpt.vw_fact_returns
    WHERE Return_Date_Key BETWEEN 20260701 AND 20260930
)
SELECT
    s.Sales_Line_Rows,
    r.Return_Line_Rows,
    s.Sales_After_Discount,
    r.Credit_Memo_Returns,
    (s.Sales_After_Discount - r.Credit_Memo_Returns) AS True_Q3_Net_Invoiced_Sales
FROM Q3_Sales AS s
CROSS JOIN Q3_Returns AS r;

/* =========================================================================
 * PART B: SELF-CONTAINED DETERMINISTIC REPRODUCTION HARNESS (T-SQL TEMPDB)
 * ========================================================================= */
DROP TABLE IF EXISTS #stg_crm_customers;
DROP TABLE IF EXISTS #stg_sales_lines;
DROP TABLE IF EXISTS #stg_returns;

CREATE TABLE #stg_crm_customers (
    CRM_Row_ID INT PRIMARY KEY,
    Customer_Natural_Code VARCHAR(20) NOT NULL,
    Customer_Name VARCHAR(100) NOT NULL,
    Is_Active_Master BIT NOT NULL,
    Updated_UTC DATETIME2(0) NOT NULL
);

INSERT INTO #stg_crm_customers VALUES
(1, 'CUST-101', 'Apex Industrial Supply', 1, '2026-09-01 08:00:00'),
(2, 'CUST-102', 'Great Lakes Mechanical', 1, '2026-09-02 09:15:00'),
(3, 'CUST-103', 'NorthStar Controls (Legacy Duplicate)', 0, '2025-11-10 12:00:00'),
(4, 'CUST-103', 'NorthStar Controls Inc.', 1, '2026-09-10 14:20:00'),
(5, 'CUST-104', 'Tri-County Electrical', 1, '2026-09-12 11:05:00');

CREATE TABLE #stg_sales_lines (
    Sales_Line_ID INT PRIMARY KEY,
    Order_Date_Key INT NOT NULL,
    Customer_Natural_Code VARCHAR(20) NOT NULL,
    Order_Qty INT NOT NULL,
    Unit_Sell_Price DECIMAL(19, 2) NOT NULL,
    Line_Discount_Rate DECIMAL(9, 4) NOT NULL
);

INSERT INTO #stg_sales_lines VALUES
(1001, 20260715, 'CUST-101', 4025, 165.25, 0.0000),
(1002, 20260804, 'CUST-102', 3000, 140.50, 0.0000),
(1003, 20260822, 'CUST-103', 1225, 279.95, 0.0000),
(1004, 20260918, 'CUST-104', 525, 84.35, 0.0000);

CREATE TABLE #stg_returns (
    Return_Line_ID INT PRIMARY KEY,
    Return_Date_Key INT NOT NULL,
    Customer_Natural_Code VARCHAR(20) NOT NULL,
    Return_Qty INT NOT NULL,
    Unit_Refund_Price DECIMAL(19, 2) NOT NULL
);

INSERT INTO #stg_returns VALUES
(501, 20260829, 'CUST-102', 200, 165.00),
(502, 20260925, 'CUST-104', 75, 271.55);

WITH Clean_Dim_Customer AS (
    SELECT
        Customer_Natural_Code,
        ROW_NUMBER() OVER (
            PARTITION BY Customer_Natural_Code
            ORDER BY Is_Active_Master DESC, Updated_UTC DESC
        ) AS rn
    FROM #stg_crm_customers
),
Returns_Control AS (
    SELECT SUM(CAST(Return_Qty AS DECIMAL(19, 2)) * Unit_Refund_Price) AS Total_Returns
    FROM #stg_returns
    WHERE Return_Date_Key BETWEEN 20260701 AND 20260930
),
Legacy_Broken_Calc AS (
    SELECT
        CAST(
            SUM(CAST(s.Order_Qty AS DECIMAL(19, 4)))
            * AVG(s.Unit_Sell_Price * (1.0 - s.Line_Discount_Rate))
            AS DECIMAL(19, 2)
        ) AS Legacy_Gross
    FROM #stg_sales_lines AS s
    INNER JOIN #stg_crm_customers AS raw_c
        ON s.Customer_Natural_Code = raw_c.Customer_Natural_Code
    WHERE s.Order_Date_Key BETWEEN 20260701 AND 20260930
),
Refactored_Star_Calc AS (
    SELECT
        CAST(
            SUM(CAST(s.Order_Qty AS DECIMAL(19, 4)) * s.Unit_Sell_Price * (1.0 - s.Line_Discount_Rate))
            AS DECIMAL(19, 2)
        ) AS True_Gross
    FROM #stg_sales_lines AS s
    INNER JOIN Clean_Dim_Customer AS dc
        ON s.Customer_Natural_Code = dc.Customer_Natural_Code AND dc.rn = 1
    WHERE s.Order_Date_Key BETWEEN 20260701 AND 20260930
)
SELECT
    (l.Legacy_Gross - r.Total_Returns) AS Legacy_Matrix_Total_USD,
    (t.True_Gross - r.Total_Returns) AS True_SQL_And_SUMX_Total_USD,
    ((l.Legacy_Gross - r.Total_Returns) - (t.True_Gross - r.Total_Returns)) AS Overstatement_USD,
    CAST(
        (((l.Legacy_Gross - r.Total_Returns) - (t.True_Gross - r.Total_Returns))
        / (t.True_Gross - r.Total_Returns)) * 100.0
        AS DECIMAL(9, 2)
    ) AS Overstatement_Pct
FROM Legacy_Broken_Calc AS l
CROSS JOIN Refactored_Star_Calc AS t
CROSS JOIN Returns_Control AS r;
