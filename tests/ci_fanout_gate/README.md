# Pre-Refresh CI Gate: Catching `Dim_Customer` Fan-Out Early

GitHub Actions check blocking duplicate CRM `CustomerKey` rows before Power BI / Fabric refresh (`Dim_Customer` -> `Fact_Sales_Lines`), preserving `1:*` grain and `$0.00` SQL-to-DAX variance.

## 1. Gate Assertions (`validate_customer_keys.py`)

| Gate | Check | Condition Blocked |
| :--- | :--- | :--- |
| **Gate 1** | `Dim_Customer(CustomerKey)` Uniqueness | `COUNT(*) > COUNT(DISTINCT CustomerKey)` (`142` duplicate CRM rows) |
| **Gate 2** | `Fact_Sales_Lines` Referential Integrity | Orphan `CustomerKey` rows missing from `Dim_Customer` |
| **Gate 3** | `1:*` Fan-Out Reconciliation | Joined sales != `$1,420,487.50` control (`!= $0.00`) |

## 2. Live Failing vs. Passing GitHub Actions Runs

| State | View | Grain | Joined Q3 Sales | Refresh Job | Run Link |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Failing** | Raw CRM (`7d7738d`) | `642 / 500` (`142` dups) | `$1,846,633.75` (`+$426,146.25` / `+30.00%`) | **Skipped** | [Run 50292061628](https://github.com/elsamag/powerbi-star-schema-tmdl-governance-engine/actions/runs/50292061628) |
| **Passing** | `ROW_NUMBER()` dedup | `500 / 500` (`0` dups) | `$1,420,487.50` (`$0.00` var; `CA-EAST` `$1,053,631.25`) | **Authorized** | [Run 50293335130](https://github.com/elsamag/powerbi-star-schema-tmdl-governance-engine/actions/runs/50293335130) |

## 3. Local Run

```bash
python -m unittest discover -s tests/ci_fanout_gate -p "test_*.py" -v
python tests/ci_fanout_gate/validate_customer_keys.py
```
