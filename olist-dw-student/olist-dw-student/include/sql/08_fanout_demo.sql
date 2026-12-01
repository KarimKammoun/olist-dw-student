/* ============================================================================
   TP3 Part 4 - the grain trap (fan-out), to run BEFORE building the facts
   ============================================================================
   The handout asks to compute the total payment value twice and record both numbers:
     (1) from the payments alone;
     (2) after joining the payments to the order items.
   The two numbers differ because of the GRAIN: an order can have several lines and
   several payments, so joining the two tables multiplies the payment rows.

   Run in SSMS on OlistDW (raw tables loaded; the marts are not needed).
   ============================================================================ */

USE OlistDW;
GO

PRINT '--- (1) real total, from the payments alone ----------------------------';
SELECT COUNT(*)                            AS payment_records,
       CAST(SUM(TRY_CAST(payment_value AS FLOAT)) AS DECIMAL(14, 2)) AS total_payment_value
FROM raw.payments;
GO

PRINT '--- (2) same total AFTER joining the payments to the order items --------';
SELECT COUNT(*)                            AS duplicated_payment_rows,
       CAST(SUM(TRY_CAST(p.payment_value AS FLOAT)) AS DECIMAL(14, 2)) AS total_after_join,
       COUNT(DISTINCT p.order_id)           AS distinct_orders
FROM raw.payments p
JOIN raw.order_items i ON i.order_id = p.order_id;
GO

PRINT '--- (3) how many lines per order? (the cause of the fan-out) -----------';
SELECT lines_per_order, COUNT(*) AS orders
FROM (
        SELECT order_id, COUNT(*) AS lines_per_order
        FROM raw.order_items
        GROUP BY order_id
     ) x
GROUP BY lines_per_order
ORDER BY lines_per_order;
GO

/* ----------------------------------------------------------------------------
   Expected (source files):
     (1) 103,886 payment records  -> 16,008,872.12      <-- the real total
     (2) 111,612 rows after join  -> 11,905,760.79      <-- WRONG

   The join both DUPLICATES (an order with 3 lines triples its payments) and DROPS
   (the 775 orders without any line disappear), so the joined number is not even
   "bigger": it is simply meaningless.

   Conclusion: fact_sales is built from the order items, fact_payments from the
   payments, and the two are NEVER joined to each other. The additivity of the
   measures (summing sales_amount is fine, summing a review_score is not) is another
   consequence of the grain.
   ---------------------------------------------------------------------------- */
