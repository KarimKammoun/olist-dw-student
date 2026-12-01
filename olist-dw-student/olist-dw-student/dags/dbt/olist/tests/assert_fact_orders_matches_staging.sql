-- Singular test (TP3 Part 5, second view of "the fact total equals the staging total").
-- fact_orders must contain ONE row per order and nothing else: no order lost by a
-- join, no order duplicated by a fan-out. This is the check that catches the classic
-- mistake of joining the payments (several rows per order) into the orders fact.
--
-- Fails (returns rows) when the two counts differ.
with staging_orders as (

    select count(*) as orders_in_staging
    from {{ ref('stg_orders') }}
    where order_id is not null

),

fact as (

    select
        count(*)                    as orders_in_fact,
        count(distinct order_id)    as distinct_orders_in_fact
    from {{ ref('fact_orders') }}

)

select
    s.orders_in_staging,
    f.orders_in_fact,
    f.distinct_orders_in_fact,
    f.orders_in_fact - s.orders_in_staging as difference
from staging_orders s cross join fact f
where f.orders_in_fact        <> s.orders_in_staging
   or f.distinct_orders_in_fact <> s.orders_in_staging
