-- dim_customer  (mart - dimension)   [TP3 Part 3: one row per PERSON]
--
-- Why a new dimension next to dim_customers?
--   The course (TP3, Part 3) asks for one row per CUSTOMER = one row per PERSON, with
--   customer_unique_id as the natural key, and the checkpoint says:
--       96,096 people + 1 unknown member
--   dim_customers (one row per customer_id, 99,441) stays as it is: it is the dimension
--   the facts join, because a fact row only carries a customer_id. This model is the
--   person-level view used to count real customers.
--
-- HOW THE TWO GRAINS ARE BRIDGED (and the mistake to avoid):
--   a fact table only stores SURROGATE keys, never natural keys: fact_orders has
--   customer_key, not customer_id. Joining it on customer_id fails with
--   "Invalid column name 'customer_id'". dim_customers is the bridge, because it holds
--   BOTH columns: customer_key (-> fact_orders) and customer_id (-> stg_customers,
--   hence customer_unique_id, the person).
--
-- PERFORMANCE: this model reads TABLES (dim_customers, fact_orders, dim_date) and one
-- light view over a table (stg_customers). It deliberately does NOT read
-- int_orders_enriched, which is a view chain over the JSON documents (OPENJSON + review
-- dedup + payment aggregation): grouping 99k rows through that chain takes minutes,
-- while grouping the built facts takes about a second.
-- There is no cycle: nothing else depends on dim_customer.
with customers as (

    -- dim_customers is the bridge between the two grains:
    --   customer_key  -> the fact (fact_orders carries customer_key, not customer_id)
    --   customer_id   -> the customer_unique_id of the person
    select
        customer_key,
        customer_id,
        city,
        state
    from {{ ref('dim_customers') }}

),

person_keys as (

    select
        customer_id,
        customer_unique_id
    from {{ ref('stg_customers') }}
    where customer_unique_id is not null

),

orders as (

    select
        o.customer_key,
        -- date_key = -1 is the "unknown" member of dim_date: it must not become the
        -- first order date of a person (1900-01-01)
        case when d.date_key = -1 then null else d.full_date end as purchase_date
    from {{ ref('fact_orders') }} o
    left join {{ ref('dim_date') }} d on d.date_key = o.purchase_date_key

),

joined as (

    select
        p.customer_unique_id,
        c.customer_key,
        c.customer_id,
        c.city,
        c.state,
        o.purchase_date
    from customers c
    join person_keys p on p.customer_id = c.customer_id
    left join orders  o on o.customer_key = c.customer_key

),

per_person as (

    select
        customer_unique_id,
        -- a person may have several customer_ids: keep one for traceability
        max(customer_id)        as sample_customer_id,
        max(customer_key)       as sample_customer_key,
        max(city)               as city,
        max(state)              as state,
        count(distinct customer_id) as customer_id_count,
        count(purchase_date)    as order_count,
        min(purchase_date)      as first_order_date,
        max(purchase_date)      as last_order_date
    from joined
    group by customer_unique_id

)

select
    {{ surrogate_key(['customer_unique_id']) }} as customer_person_key,
    customer_unique_id,
    sample_customer_id,
    sample_customer_key,
    city,
    state,
    customer_id_count,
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
    'unknown'                   as sample_customer_key,
    'unknown'                   as city,
    'unknown'                   as state,
    0                           as customer_id_count,
    0                           as order_count,
    cast('1900-01-01' as date)  as first_order_date,
    cast('1900-01-01' as date)  as last_order_date
