-- fact_orders  (mart - FACT)
-- Grain: one row = ONE ORDER (99,441 rows). Never more, never less:
-- tests/assert_fact_orders_matches_staging.sql proves it against stg_orders.
--
-- FOUR date keys on purpose: the cube relates this fact to dim_date four times
-- (purchase, approved, delivered to carrier, delivered to customer). This is the
-- "role-playing dimension" question of TP3 Part 4.
--
-- Type: ACCUMULATING SNAPSHOT - the order moves through milestones (purchase ->
-- approved -> carrier -> customer) and the row is updated as it advances.
--
-- Measures (TP3 Part 4 table):
--   item_count     how many order lines the order holds            (additive)
--   sales_amount   what the order is worth, freight excluded        (additive)
--   payment_value  what was actually paid                           (additive)
--   delivery_days  purchase -> customer delivery                    (semi-additive: no sense summed)
--   delay_days     SIGNED: positive = late, negative = early        (non-additive)
--   is_late        0/1 flag of a late delivery                      (additive, it is a count)
--   review_score   1 to 5                                           (non-additive)
--
-- is_late is computed on the DATE (day level): 6,534 of 96,478 delivered orders = 6.77%.
-- On the timestamp it would be 7,826 (8.11%), which is not what the course expects.
with orders as (

    select * from {{ ref('int_orders_enriched') }}

),

customers as (

    select customer_key, customer_id from {{ ref('dim_customers') }}

),

statuses as (

    select order_status_key, order_status from {{ ref('dim_order_status') }}

)

select
    o.order_id,

    -- foreign keys
    {{ date_key('o.purchased_at') }}            as purchase_date_key,
    {{ date_key('o.approved_at') }}             as approved_date_key,
    {{ date_key('o.delivered_carrier_at') }}    as delivered_carrier_date_key,
    {{ date_key('o.delivered_customer_at') }}   as delivered_customer_date_key,
    c.customer_key,
    st.order_status_key,

    -- measures
    o.item_count,
    o.sales_amount,
    -- coalesce: an order with no payment row must still be NOT NULL (0 paid)
    coalesce(o.payment_total, 0)                as payment_value,
    o.delivery_days,
    o.delay_days,
    o.is_late,
    o.review_score,
    1                                           as orders_count
from orders o
left join customers c  on c.customer_id     = o.customer_id
left join statuses  st on st.order_status   = o.order_status
