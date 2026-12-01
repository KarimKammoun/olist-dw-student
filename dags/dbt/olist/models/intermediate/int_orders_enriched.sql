-- int_orders_enriched  (intermediate, schema staging)
-- One row per ORDER, with everything the dimensions and the fact_orders need:
-- the customer attributes, the single review, the payment summary, the ORDER LINES
-- summary and the delivery metrics.
-- is_late compares the DELIVERY DATE with the ESTIMATED DATE (day level, not timestamp):
-- doing it on the timestamp gives 7,826 late orders (8.11%) instead of the 6,534 (6.77%)
-- that the course expects.
--
-- Why sales_amount / item_count are aggregated HERE (and not joined in fact_orders):
-- a fact table must NOT be fed by a join that multiplies rows. Summing the order lines
-- per order, one row in = one row out, is the safe way to carry a line-level measure
-- into an order-level fact. Joining stg_order_items directly into fact_orders would
-- fan out again (112,650 rows instead of 99,441) - the exact trap of TP3 Part 4.
with orders as (

    select * from {{ ref('stg_orders') }}

),

lines as (

    -- one row per order: what the order is worth, and how many items it holds
    select
        order_id,
        sum(price)          as sales_amount,
        sum(total_value)    as sales_amount_with_freight,
        count(*)            as item_count,
        sum(freight_value)  as freight_amount
    from {{ ref('stg_order_items') }}
    where order_id is not null
    group by order_id

),

customers as (

    select * from {{ ref('stg_customers') }}

),

reviews as (

    select * from {{ ref('int_order_reviews') }}

),

payments as (

    select * from {{ ref('int_order_payments') }}

)

select
    o.order_id,
    o.customer_id,
    o.order_status,
    o.purchased_at,
    o.approved_at,
    o.delivered_carrier_at,
    o.delivered_customer_at,
    o.estimated_delivery_at,
    cast(o.purchased_at as date)                    as purchase_date,

    c.customer_unique_id,
    c.zip_code_prefix                               as customer_zip,
    c.city                                          as customer_city,
    c.state                                         as customer_state,

    r.review_id,
    r.review_score,

    p.payment_total,
    p.payment_count,
    p.payment_installments_max,

    -- order-line summary (zero when the order has no line at all: 775 orders)
    coalesce(l.sales_amount, 0)                     as sales_amount,
    coalesce(l.item_count, 0)                       as item_count,
    coalesce(l.freight_amount, 0)                   as freight_amount,

    -- delivery performance
    datediff(day, cast(o.purchased_at as date), cast(o.delivered_customer_at as date))
                                                    as delivery_days,
    -- delay_days is SIGNED: positive = late, negative = early, 0 = on time.
    -- NULL when the order was not delivered yet (6,534 late orders, 6.77%).
    datediff(day, cast(o.estimated_delivery_at as date), cast(o.delivered_customer_at as date))
                                                    as delay_days,
    case
        when o.order_status = 'delivered'
         and o.delivered_customer_at is not null
         and o.estimated_delivery_at is not null
         and cast(o.delivered_customer_at as date) > cast(o.estimated_delivery_at as date)
        then 1 else 0
    end                                             as is_late
from orders o
left join customers c on c.customer_id = o.customer_id
left join reviews   r on r.order_id    = o.order_id
left join payments  p on p.order_id    = o.order_id
left join lines     l on l.order_id    = o.order_id
