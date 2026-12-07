-- SCADA communication gaps (gaps-and-islands over missing intervals), classified:
--   forward_fill              gap <= 1 h
--   reconciled_ticket         longer gap that overlaps an EMS communication-loss ticket
--   interpolated_unexplained  longer gap with no ticket -> flagged for follow-up
with numbered as (
    select
        site_id, ts, p_actual_mw,
        row_number() over (partition by site_id order by ts) as rn
    from {{ ref('stg_scada') }}
),

missing as (
    select
        site_id, ts, rn,
        rn - row_number() over (partition by site_id order by ts) as island
    from numbered
    where p_actual_mw is null
),

gaps as (
    select
        site_id,
        min(rn)                                   as start_rn,
        max(rn)                                   as end_rn,
        min(ts)                                   as gap_start,
        max(ts) + interval 15 minute              as gap_end,
        count(*)                                  as intervals
    from missing
    group by site_id, island
)

select
    site_id || '-' || start_rn                    as gap_id,
    g.site_id,
    g.start_rn,
    g.end_rn,
    g.gap_start,
    g.gap_end,
    g.intervals,
    g.intervals / 4.0                             as hours,
    case
        when g.intervals <= {{ var('short_gap_max_intervals') }} then 'forward_fill'
        when exists (
            select 1
            from {{ ref('stg_tickets') }} t
            where t.site_id = g.site_id
              and t.component = 'EMS'
              and t.start_ts < g.gap_end
              and t.end_ts   > g.gap_start
        ) then 'reconciled_ticket'
        else 'interpolated_unexplained'
    end                                           as method
from gaps g
