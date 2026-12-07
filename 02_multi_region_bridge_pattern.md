# Multi-Region RLS and OLS Architecture Notes

## 1. Two Production Patterns for Multi-Region Row-Level Security
1. **Pattern A (Delimited Entitlement Column on `Dim_Branch` for <= 50 Users per Branch):**
    Upstream SQL view `rpt.vw_dim_branch` aggregates authorized Entra ID UPNs into a hidden, non-MDX pipe-delimited string `|user1@domain.com|user2@domain.com|`, evaluated on the small dimension table (`< 500` rows) via `CONTAINSSTRING`. Zero extra relationships and zero fact-table scan overhead.
2. **Pattern B (Dedicated Entitlement Bridge Table for Enterprise Multi-Region Hierarchies):**
    A hidden `Sec_User_Region_Entitlement` table (`User_UPN`, `Region_Code`) filters `Dim_Region` (`1:*` single-direction into `Dim_Branch` -> `1:*` into `Fact_Sales_Lines` and `Fact_Returns`), or applies `TREATAS(VALUES(Sec_User_Region_Entitlement[Region_Code]), Dim_Branch[Region_Code])` inside the TMDL `tablePermission` expression so bi-directional joins never touch the fact layer.

## 2. Critical Pre-Release Guardrails
* **Workspace Viewer Rule:** RLS and OLS only enforce for users with **Viewer** permission (or Power BI App consumers without Build/Edit workspace rights). Workspace Admins, Members, and Contributors bypass all RLS and OLS filters.
* **OLS Visual Compatibility:** Because OLS removes secured columns and dependent measures from metadata completely, any shared visual referencing `[Gross Margin $]` or `[Net Margin %]` throws a visual error for OLS-restricted roles. Separate restricted margin visuals onto a Finance-only report audience tab in the Power BI App rather than sharing one mixed visual canvas.
