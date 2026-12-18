# Pre-Refresh CI Data-Quality Gate: Catching `Dim_Customer` Fan-Out Early

Automated pre-refresh pipeline check preventing duplicate upstream CRM `CustomerKey` records from reaching the Power BI / Fabric semantic model (`Dim_Customer` -> `Fact_Sales_Lines`), preserving strict single-direction `1:*` cardinality and `$0.00` SQL-to-DAX reconciliation variance.

## 1. Gate Assertions (`validate_customer_keys.py`)

| Gate | Assertion | Failure Condition Blocked |
| :--- | :--- | :--- |
| **Gate 1** | `Dim_Customer(CustomerKey)` Uniqueness | `COUNT(*) > COUNT(DISTINCT CustomerKey)` (catches the 142 duplicate CRM customer rows) |
| **Gate 2** | `Fact_Sales_Lines` Referential Integrity | Any `Fact_Sales_Lines.CustomerKey` missing from `Dim_Customer` (`> 0` orphan rows) |
| **Gate 3** | `1:*` Join Fan-Out Dollar Reconciliation | Joined `SUM(Qty * Unit_Price)` diverges from raw fact control total (`$1,420,487.50`) by `!= $0.00` |

When any assertion fails, `pre-refresh-key-gate` exits `1`, emits a native GitHub Actions error annotation plus `$GITHUB_STEP_SUMMARY` audit table, and automatically skips the dependent `trigger-semantic-model-refresh` job (`needs: pre-refresh-key-gate`).

## 2. Verified Failing vs. Passing GitHub Actions Runs

| Run State | Transformation View State | Measured `Dim_Customer` Grain | Joined Q3 Sales vs. `$1,420,487.50` Control | Downstream Refresh Job | GitHub Actions Run Link |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Failing Run (Blocked)** | Unpatched raw CRM pass-through (`vw_dim_customer_load_COMMIT1_FAIL.sql`) | `642` rows / `500` distinct (`142` duplicate rows) | `$1,846,633.75` (`+$426,146.25` / `+30.00%` fan-out) | **Skipped (Blocked)** | `<PASTE_FAILING_RUN_URL_HERE>` |
| **Passing Run (Unlocked)** | Deterministic `ROW_NUMBER()` dedup CTE (`vw_dim_customer_load.sql`) | `500` rows / `500` distinct (`0` duplicate rows) | `$1,420,487.50` (`$0.00` / `0.00%` variance; `CA-EAST` = `$1,053,631.25`) | **Authorized (Green)** | `<PASTE_PASSING_RUN_URL_HERE>` |

## 3. Local Reproduction Commands

```bash
# 1. Regenerate deterministic synthetic CRM + Q3 sales control fixtures
python tests/ci_fanout_gate/generate_fixtures.py

# 2. Run permanent unit test suite (verifies both fail-block and pass-allow paths)
python -m unittest discover -s tests/ci_fanout_gate -p "test_*.py" -v

# 3. Simulate unpatched duplicate-key failure (exits 1)
python tests/ci_fanout_gate/validate_customer_keys.py --view-sql tests/ci_fanout_gate/sql/vw_dim_customer_load_COMMIT1_FAIL.sql

# 4. Run active deduplicated production gate (exits 0)
python tests/ci_fanout_gate/validate_customer_keys.py
```
