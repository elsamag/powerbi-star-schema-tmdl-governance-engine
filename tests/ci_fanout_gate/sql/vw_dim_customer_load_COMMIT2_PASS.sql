-- vw_dim_customer_load.sql (COMMIT 2: Deterministic 1-row-per-CustomerKey deduplication view)
-- Enforces strict 1:* Dim_Customer grain prior to Power BI / Fabric semantic model refresh.
WITH ranked_crm AS (
    SELECT
        CustomerKey,
        CustomerName,
        RegionCode,
        Segment,
        CAST(IsActive AS INTEGER) AS IsActive,
        UpdatedAt,
        CrmRecordId,
        ROW_NUMBER() OVER (
            PARTITION BY CustomerKey
            ORDER BY CAST(IsActive AS INTEGER) DESC, UpdatedAt DESC, CrmRecordId DESC
        ) AS rn
    FROM raw_crm_customer_extract
)
SELECT
    CustomerKey,
    CustomerName,
    RegionCode,
    Segment,
    IsActive,
    UpdatedAt,
    CrmRecordId
FROM ranked_crm
WHERE rn = 1;
