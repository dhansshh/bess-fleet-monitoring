-- Contractual (LTSA) availability and liquidated damages per site and month.
--   A = (T - D_counted - D_excused) / (T - D_excused)       T = block-hours in the month
--   LD = shortfall %-points x rated MW x LD rate
with monthly as (
    select
        site_id,
        month,
        sum(is_counted::int)          / 4.0 as counted_bh,
        sum(is_excused::int)          / 4.0 as excused_bh,
        sum((state = 2)::int)         / 4.0 as unplanned_bh,
        sum((state = 1)::int)         / 4.0 as planned_bh,
        sum(is_planned_excess::int)   / 4.0 as planned_excess_bh,
        sum((state = 3)::int)         / 4.0 as grid_bh,
        count(*)                      / 4.0 as period_bh
    from {{ ref('int_block_interval_state') }}
    group by site_id, month
),

scored as (
    select
        m.*,
        100 * (period_bh - counted_bh - excused_bh) / (period_bh - excused_bh) as availability_pct,
        100 * (period_bh - counted_bh - excused_bh) / period_bh                 as technical_availability_pct,
        s.guaranteed_availability_pct                                            as guaranteed_pct,
        s.rated_mw,
        s.ld_rate_eur_per_mw_per_pct
    from monthly m
    join {{ ref('stg_sites') }} s using (site_id)
),

with_ld as (
    select
        *,
        greatest(guaranteed_pct - availability_pct, 0) as shortfall_pct
    from scored
)

select
    site_id,
    month,
    round(counted_bh, 3)                  as counted_bh,
    round(excused_bh, 3)                  as excused_bh,
    round(unplanned_bh, 3)                as unplanned_bh,
    round(planned_bh, 3)                  as planned_bh,
    round(planned_excess_bh, 3)           as planned_excess_bh,
    round(grid_bh, 3)                     as grid_bh,
    round(period_bh, 3)                   as period_bh,
    round(availability_pct, 3)            as availability_pct,
    round(technical_availability_pct, 3)  as technical_availability_pct,
    guaranteed_pct,
    round(shortfall_pct, 3)               as shortfall_pct,
    round(shortfall_pct * rated_mw * ld_rate_eur_per_mw_per_pct, 0) as ld_eur
from with_ld
