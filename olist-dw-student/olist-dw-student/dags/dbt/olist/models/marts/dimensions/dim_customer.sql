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
-- PERFORMANCE: this model reads TABLES (fact_orders, dim_date) and one light view over
-- a table (stg_customers). It deliberately does NOT read int_orders_enriched, which is
-- a view chain over the JSON documents (OPENJSON + review dedup + payment aggregation):
-- grouping 99k rows through that chain takes minutes, while grouping the built facts
-- takes about a second. There is no cycle: nothing else depends on dim_customer.
with customers as (

    select
        customer_id,
        customer_unique_id,
        zip_code_prefix,
        city,
        state
    from {{ ref('stg_customers') }}

),

orders as (

    select
        o.customer_id,
        -- date_key = -1 is the "unknown" member of dim_date: it must not become the
        -- first order date of a person (1900-01-01)
        case when d.date_key = -1 then null else d.full_date end as purchase_date
    from {{ ref('fact_orders') }} o
    left join {{ ref('dim_date') }} d on d.date_key = o.purchase_date_key

),

per_person as (

    select
        c.customer_unique_id,
        -- a person may have several customer_ids: keep one for traceability
        max(c.customer_id)      as sample_customer_id,
        max(c.zip_code_prefix)  as zip_code_prefix,
        max(c.city)             as city,
        max(c.state)            as state,
        count(o.customer_id)    as order_count,
        min(o.purchase_date)    as first_order_date,
        max(o.purchase_date)    as last_order_date
    from customers c
    left join orders o on o.customer_id = c.customer_id
    group by c.customer_unique_id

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
