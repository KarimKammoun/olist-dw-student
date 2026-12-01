-- dim_customer  (mart - dimension)   [TP3 Part 3: one row per PERSON]
--
-- Why a new dimension next to dim_customers?
--   The course (TP3, Part 3) asks for one row per CUSTOMER = one row per PERSON, with
--   customer_unique_id as the natural key, and the checkpoint says:
--       96,096 people + 1 unknown member
--   dim_customers (one row per customer_id, 99,441) stays as it is: it is the dimension
--   the facts join, because a fact row only carries a customer_id. This model is the
--   person-level view used to count real customers (and loaded in the cube, TP8).
--
-- Built from int_orders_enriched (one row per order, already carrying the person key and
-- the geolocation), so there is no dependency on the facts: no circular reference.
with orders as (

    select
        customer_unique_id,
        customer_id,
        customer_zip,
        customer_city,
        customer_state,
        purchase_date
    from {{ ref('int_orders_enriched') }}
    where customer_unique_id is not null

),

per_person as (

    select
        customer_unique_id,
        -- the person may have several customer_ids: keep one for traceability
        max(customer_id)        as sample_customer_id,
        max(customer_zip)       as zip_code_prefix,
        max(customer_city)      as city,
        max(customer_state)     as state,
        count(*)                as order_count,
        min(purchase_date)      as first_order_date,
        max(purchase_date)      as last_order_date
    from orders
    group by customer_unique_id

)

select
    {{ surrogate_key(['customer_unique_id']) }} as customer_person_key,
    customer_unique_id,
    sample_customer_id,
    zip_code_prefix,
    city,
    state,
    order_count,
    first_order_date,
    last_order_date
from per_person

union all

-- unknown member: a fact row never points to nothing (TP3 Part 4, question 15)
select
    '-1'                        as customer_person_key,
    'unknown'                   as customer_unique_id,
    'unknown'                   as sample_customer_id,
    null                        as zip_code_prefix,
    'unknown'                   as city,
    'unknown'                   as state,
    0                           as order_count,
    cast('1900-01-01' as date)  as first_order_date,
    cast('1900-01-01' as date)  as last_order_date
