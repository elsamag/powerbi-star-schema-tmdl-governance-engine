/*
 * File: sql/01_rpt_star_schema_views.sql
 * Author: Samuel Chinwendu Agu | Lead Technical Consultant & Solutions Architect
 * Purpose: Thin reporting schema views enforcing 1:1 dimension grain, pruning
 *          unreferenced 284.6 MB GUID blobs, and projecting integer date keys
 *          while preserving native Incremental Refresh query folding on Order_UTC.
 */

CREATE OR ALTER VIEW rpt.vw_dim_customer
AS
WITH Deduplicated_CRM AS (
    SELECT
        c.Customer_Surrogate_ID AS Customer_Key,
        UPPER(LTRIM(RTRIM(c.Customer_Natural_Code))) AS Customer_Natural_Code,
        c.Customer_Name,
        COALESCE(c.Account_Segment, 'Unassigned') AS Account_Segment,
        COALESCE(c.Credit_Tier, 'Standard') AS Credit_Tier,
        ROW_NUMBER() OVER (
            PARTITION BY UPPER(LTRIM(RTRIM(c.Customer_Natural_Code)))
            ORDER BY c.Is_Active_Master DESC, c.Modified_UTC DESC, c.Customer_Surrogate_ID DESC
        ) AS rn
    FROM dbo.stg_crm_customers AS c
    WHERE c.Customer_Natural_Code IS NOT NULL
)
SELECT
    Customer_Key,
    Customer_Natural_Code,
    Customer_Name,
    Account_Segment,
    Credit_Tier
FROM Deduplicated_CRM
WHERE rn = 1;
GO

CREATE OR ALTER VIEW rpt.vw_fact_sales_lines
AS
/* Deliberately excludes Row_Replication_GUID (284.6 MB VertiPaq waste) and raw audit JSON */
SELECT
    CAST(s.Sales_Line_ID AS BIGINT) AS Sales_Line_Key,
    CAST(CONVERT(CHAR(8), s.Order_UTC, 112) AS INT) AS Order_Date_Key,
    dc.Customer_Key,
    CAST(s.Product_Key AS INT) AS Product_Key,
    CAST(s.Branch_Key AS INT) AS Branch_Key,
    CAST(s.SalesRep_Key AS INT) AS SalesRep_Key,
    CAST(s.Channel_Key AS INT) AS Channel_Key,
    CAST(s.Order_Qty AS INT) AS Order_Qty,
    CAST(s.Unit_Sell_Price AS DECIMAL(19, 4)) AS Unit_Sell_Price,
    CAST(s.Unit_Standard_Cost AS DECIMAL(19, 4)) AS Unit_Standard_Cost,
    CAST(COALESCE(s.Line_Discount_Rate, 0.0) AS DECIMAL(9, 6)) AS Line_Discount_Rate,
    s.Order_UTC
FROM dbo.stg_erp_sales_lines AS s
INNER JOIN rpt.vw_dim_customer AS dc
    ON UPPER(LTRIM(RTRIM(s.Customer_Natural_Code))) = dc.Customer_Natural_Code
WHERE s.Record_Status = 'POSTED';
GO

CREATE OR ALTER VIEW rpt.vw_fact_returns
AS
SELECT
    CAST(r.Return_Line_ID AS BIGINT) AS Return_Line_Key,
    CAST(CONVERT(CHAR(8), r.Return_UTC, 112) AS INT) AS Return_Date_Key,
    dc.Customer_Key,
    CAST(r.Product_Key AS INT) AS Product_Key,
    CAST(r.Branch_Key AS INT) AS Branch_Key,
    CAST(r.Channel_Key AS INT) AS Channel_Key,
    CAST(r.Return_Qty AS INT) AS Return_Qty,
    CAST(r.Unit_Refund_Price AS DECIMAL(19, 4)) AS Unit_Refund_Price,
    r.Return_UTC
FROM dbo.stg_erp_credit_memos AS r
INNER JOIN rpt.vw_dim_customer AS dc
    ON UPPER(LTRIM(RTRIM(r.Customer_Natural_Code))) = dc.Customer_Natural_Code
WHERE r.Record_Status = 'POSTED';
GO
