-- vw_dim_customer_load.sql (COMMIT 1: Unpatched CRM pass-through - triggers CI gate failure)
-- Simulates raw CRM staging extract loaded directly into Dim_Customer without grain deduplication.
SELECT
    CustomerKey,
    CustomerName,
    RegionCode,
    Segment,
    CAST(IsActive AS INTEGER) AS IsActive,
    UpdatedAt,
    CrmRecordId
FROM raw_crm_customer_extract;
