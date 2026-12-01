-- Singular test (TP3 Part 5): "the fact total equals the staging total".
-- No money is created or lost between staging and the star schema: the sum over the
-- order lines must be the same on both sides. A fan-out (a wrong join duplicating rows)
-- makes fact_sales bigger and this test fails: exactly the trap of Part 4.
--
-- A singular test FAILS when it returns rows. Here it returns one row per measure that
-- does not match, with the difference, so the failure message is explicit.
with from_staging as (

    select
        cast(round(sum(price), 2)         as decimal(14, 2)) as sales_amount,
        cast(round(sum(freight_value), 2) as decimal(14, 2)) as freight_amount,
        count(*)                                            as item_count
    from {{ ref('stg_order_items') }}

),

from_fact as (

    select
        cast(round(sum(price), 2)         as decimal(14, 2)) as sales_amount,
        cast(round(sum(freight_value), 2) as decimal(14, 2)) as freight_amount,
        count(*)                                            as item_count
    from {{ ref('fact_sales') }}

)

select 'sales_amount' as measure, s.sales_amount as staging_value, f.sales_amount as fact_value,
       f.sales_amount - s.sales_amount as difference
from from_staging s cross join from_fact f
where s.sales_amount <> f.sales_amount

union all

select 'freight_amount', s.freight_amount, f.freight_amount, f.freight_amount - s.freight_amount
from from_staging s cross join from_fact f
where s.freight_amount <> f.freight_amount

union all

select 'item_count', cast(s.item_count as decimal(14, 2)), cast(f.item_count as decimal(14, 2)),
       cast(f.item_count - s.item_count as decimal(14, 2))
from from_staging s cross join from_fact f
where s.item_count <> f.item_count
