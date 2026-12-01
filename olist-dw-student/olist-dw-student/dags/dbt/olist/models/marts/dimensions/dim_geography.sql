-- dim_geography  (mart - dimension)   [TP3 Part 3: one row per ZIP CODE PREFIX]
--
-- Built from stg_geolocation, which has already reduced the 1,000,163 source rows to
-- 19,015 prefixes (exact duplicates removed, coordinates averaged per prefix).
--
-- It is the CONFORMED geography dimension: a fact reaches the city/state of the
-- customer, of the seller, or of any address, without duplicating geography in every
-- fact table. dim_customers / dim_sellers keep their own city/state for convenience,
-- but this table is the single source of truth for "where".
with geo as (

    select
        zip_code_prefix,
        lat,
        lng,
        city,
        state
    from {{ ref('stg_geolocation') }}
    where zip_code_prefix is not null

)

select
    {{ surrogate_key(['zip_code_prefix']) }}    as geography_key,
    zip_code_prefix,
    city,
    state,
    lat                                         as avg_latitude,
    lng                                         as avg_longitude
from geo

union all

-- unknown member: a fact row never points to nothing (TP3 Part 4, question 15)
select
    '-1'        as geography_key,
    'unknown'   as zip_code_prefix,
    'unknown'   as city,
    'unknown'   as state,
    null        as avg_latitude,
    null        as avg_longitude
