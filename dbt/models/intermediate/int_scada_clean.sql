-- Gap-filled SCADA, one row per site and 15-min interval.
-- Rules (identical to the original pandas pipeline):
--   * first {{ var('short_gap_max_intervals') }} missing intervals of any gap: carry the last value forward
--   * power beyond that: assume the EMS setpoint was followed
--   * SoC beyond that: linear interpolation to the next valid reading
--   * reported available MW: carried forward for the whole gap
{% set k = var('short_gap_max_intervals') %}
with numbered as (
    select *, row_number() over (partition by site_id order by ts) as rn
    from {{ ref('stg_scada') }}
),

with_context as (
    select
        s.*,
        g.method                                   as gap_method,
        g.intervals                                as gap_len,
        s.rn - g.start_rn + 1                      as pos_in_gap,
        last_value(s.p_actual_mw ignore nulls) over w_prev           as prev_p,
        last_value(s.soc_pct ignore nulls) over w_prev               as prev_soc,
        first_value(s.soc_pct ignore nulls) over w_next              as next_soc,
        last_value(s.available_mw_reported ignore nulls) over w_prev as prev_avail
    from numbered s
    left join {{ ref('int_scada_gaps') }} g
        on s.site_id = g.site_id and s.rn between g.start_rn and g.end_rn
    window
        w_prev as (partition by s.site_id order by s.ts rows between unbounded preceding and 1 preceding),
        w_next as (partition by s.site_id order by s.ts rows between 1 following and unbounded following)
)

select
    site_id,
    ts,
    da_price_eur_mwh,
    p_setpoint_mw,
    case
        when p_actual_mw is not null                       then p_actual_mw
        when pos_in_gap <= {{ k }} and prev_p is not null  then prev_p
        else p_setpoint_mw
    end                                                    as p_actual_mw,
    case
        when soc_pct is not null                           then soc_pct
        when pos_in_gap <= {{ k }} and prev_soc is not null then prev_soc
        when prev_soc is not null and next_soc is not null
            then prev_soc + (next_soc - prev_soc) * (pos_in_gap - {{ k }}) / (gap_len + 1 - {{ k }})
        else coalesce(prev_soc, next_soc)
    end                                                    as soc_pct,
    coalesce(available_mw_reported, prev_avail)            as available_mw_reported,
    comms_ok,
    coalesce(gap_method, 'none')                           as gap_fill
from with_context
