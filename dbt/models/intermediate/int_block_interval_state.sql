-- One row per block and 15-min interval of the contract year, with a single outage state.
-- Overlapping tickets are resolved by priority, so downtime is never double counted:
--   grid curtailment (3, excused) > unplanned fault (2, counted) > planned maintenance (1)
-- Planned maintenance is excused only up to the annual allowance per block; beyond it, it counts.
with spine as (
    select unnest(generate_series(
        timestamptz '{{ var("period_start") }}',
        timestamptz '{{ var("period_end") }}' - interval 15 minute,
        interval 15 minute)) as ts
),

blocks as (
    select site_id, unnest(range(1, n_blocks + 1)) as block_no, planned_maint_allowance_h
    from {{ ref('stg_sites') }}
),

grid as (
    select b.site_id, b.block_no, b.planned_maint_allowance_h, s.ts
    from blocks b cross join spine s
),

outages as (
    select
        site_id, block_no, start_ts, end_ts,
        case event_class when 'grid' then 3 when 'unplanned' then 2 when 'planned' then 1 end as priority
    from {{ ref('stg_tickets') }}
    where is_physical_outage
),

state as (
    select
        g.site_id, g.block_no, g.ts, g.planned_maint_allowance_h,
        coalesce(max(o.priority), 0) as state
    from grid g
    left join outages o
        on  o.site_id  = g.site_id
        and o.block_no = g.block_no
        and g.ts >= o.start_ts
        and g.ts <  o.end_ts
    group by all
),

with_allowance as (
    select
        *,
        sum(case when state = 1 then 1 else 0 end)
            over (partition by site_id, block_no order by ts rows unbounded preceding) as planned_intervals_ytd
    from state
)

select
    site_id,
    block_no,
    ts,
    strftime(ts, '%Y-%m')                                                     as month,
    state,
    state = 1 and planned_intervals_ytd > planned_maint_allowance_h * 4       as is_planned_excess,
    state = 2 or (state = 1 and planned_intervals_ytd > planned_maint_allowance_h * 4) as is_counted,
    state = 3 or (state = 1 and planned_intervals_ytd <= planned_maint_allowance_h * 4) as is_excused
from with_allowance
