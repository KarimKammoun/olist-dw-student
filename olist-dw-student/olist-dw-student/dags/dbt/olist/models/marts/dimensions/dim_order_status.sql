-- dim_order_status  (mart - dimension)
-- Grain: one row per order status (8 values) + one 'unknown' member (TP3 Part 3).
-- is_valid_sale is the "valid-sale flag" asked by TP3: only a delivered order counts
-- as a realised sale (canceled / unavailable are not).
with statuses as (

    select distinct order_status
    from {{ ref('stg_orders') }}
    where order_status is not null

)

select
    {{ surrogate_key(['order_status']) }}   as order_status_key,
    order_status,
    case order_status
        when 'delivered'    then 'Delivered'
        when 'shipped'      then 'Shipped'
        when 'canceled'     then 'Canceled'
        when 'unavailable'  then 'Unavailable'
        when 'invoiced'     then 'Invoiced'
        when 'processing'   then 'Processing'
        when 'created'      then 'Created'
        when 'approved'     then 'Approved'
        else order_status
    end                                     as order_status_label,
    case when order_status = 'delivered' then 1 else 0 end as is_delivered,
    case when order_status = 'delivered' then 1 else 0 end as is_valid_sale
from statuses

union all

select
    '-1'        as order_status_key,
    'unknown'   as order_status,
    'Unknown'   as order_status_label,
    0           as is_delivered,
    0           as is_valid_sale
