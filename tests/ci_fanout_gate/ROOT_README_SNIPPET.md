## Pre-Refresh CI Duplicate-Key & Fan-Out Gate (GitHub Actions)

Located in `.github/workflows/ci-customer-key-gate.yml` and `tests/ci_fanout_gate/`:

- **Architecture:** Two-stage gated workflow (`pre-refresh-key-gate` -> `trigger-semantic-model-refresh`) validating `Dim_Customer(CustomerKey)` uniqueness, zero orphan foreign keys, and `$0.00` joined-vs-raw sales reconciliation before authorizing a Power BI / Fabric dataset refresh.
- **Failing Run Proof (Blocked Load):** Unpatched CRM extract containing **142 duplicate `CustomerKey` rows** (`642` rows / `500` distinct) triggers **+30.00% join fan-out** (`$1,846,633.75` vs. `$1,420,487.50`, `+$426,146.25`), exiting `1` and skipping the downstream semantic model refresh -> [Failing GitHub Actions Run](<PASTE_FAILING_RUN_URL_HERE>)
- **Passing Run Proof (Deduplicated `1:*` Grain):** Deterministic `ROW_NUMBER() OVER (PARTITION BY CustomerKey ORDER BY IsActive DESC, UpdatedAt DESC, CrmRecordId DESC) = 1` load view restores `500 / 500` unique keys, `$1,420,487.50` total (`$0.00` variance), and `$1,053,631.25` `CA-EAST` regional slice, unlocking downstream model refresh -> [Passing GitHub Actions Run](<PASTE_PASSING_RUN_URL_HERE>)
