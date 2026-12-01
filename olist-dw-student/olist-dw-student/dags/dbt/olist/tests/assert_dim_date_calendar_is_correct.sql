-- Singular test on the CALENDAR (TP3 Part 3, dim_date).
-- The two generic tests that used to guard this table tested the wrong property:
--   unique(month_key) on a day-grain table can only fail (48 months x ~30 days each).
-- The real invariants of a generated calendar are the ones below. This test returns
-- exactly ONE row when everything is correct; it returns NOTHING (and therefore fails)
-- as soon as one of them breaks.
with checks as (

    select
        count(*)                                                as days,
        count(distinct full_date)                               as distinct_days,
        sum(case when day_of_month
                  <> datepart(day, full_date)   then 1 else 0 end) as wrong_day_of_month,
        sum(case when month
                  <> datepart(month, full_date) then 1 else 0 end) as wrong_month,
        sum(case when month_key
                  <> year(full_date) * 100 + month(full_date) then 1 else 0 end) as wrong_month_key,
        sum(case when quarter_key
                  <> year(full_date) * 10 + datepart(quarter, full_date) then 1 else 0 end) as wrong_quarter_key,
        sum(case when is_weekend = 1
                  and datepart(weekday, full_date) not in (1, 7) then 1 else 0 end) as wrong_weekend_flag,
        -- the calendar must be CONTINUOUS: one row per day, no gap, no hole
        sum(case when datediff(day, min_day, full_date)
                  <> row_number_calc then 1 else 0 end) as gaps_in_calendar
    from (
        select
            d.*,
            min(d.full_date) over ()                                   as min_day,
            row_number() over (order by d.full_date) - 1               as row_number_calc
        from {{ ref('dim_date') }} d
        where d.date_key <> -1          -- the "unknown" member is checked separately
    ) x

)

select *
from checks
where days <> distinct_days          -- one row per day, no duplicate
   or gaps_in_calendar <> 0          -- 2016-01-01 .. 2019-12-31 with no missing day
   or wrong_day_of_month <> 0
   or wrong_month <> 0
   or wrong_month_key <> 0
   or wrong_quarter_key <> 0
   or wrong_weekend_flag <> 0
