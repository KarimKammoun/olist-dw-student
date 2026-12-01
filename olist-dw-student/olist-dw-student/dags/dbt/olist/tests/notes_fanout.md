# TP3 Part 4 - the two totals (fan-out demonstration)

The handout asks to compute the total payment value twice and to record both numbers.

| Computation | Rows | Total payment value |
|---|---|---|
| from the payment records alone | 103,886 | **16,008,872.12** (the real total) |
| after joining the payments to the order items | 111,612 | **11,905,760.79** (wrong) |

Why they differ: **the grain**. One order has several lines *and* several payments, so
joining the two tables multiplies the payment rows; and the 775 orders that have no line
disappear from the join. The joined number is therefore not even larger: it is meaningless.

Reproduce it in SSMS with `include/sql/08_fanout_demo.sql`.

Consequence in the dbt project: `fact_sales` is built from the order items and
`fact_payments` from the payments. **They are never joined to each other.** The singular
test `tests/assert_fact_sales_matches_staging.sql` proves that no money is created or lost
between staging and `fact_sales`.
