-- Monthly dispatch and commercial KPIs per site from gap-filled SCADA.
-- Energy in MWh (15-min interval = 0.25 h). Positive power = discharge, negative = charge.
select
    c.site_id,
    strftime(c.ts, '%Y-%m')                                                               as month,
    round(sum(case when c.p_actual_mw > 0 then  c.p_actual_mw end) * 0.25, 1)             as discharged_mwh,
    round(sum(case when c.p_actual_mw < 0 then -c.p_actual_mw end) * 0.25, 1)             as charged_mwh,
    round(100.0 * sum(case when c.p_actual_mw > 0 then c.p_actual_mw end)
              / nullif(sum(case when c.p_actual_mw < 0 then -c.p_actual_mw end), 0), 1)   as round_trip_eff_pct,
    round(sum(case when c.p_actual_mw > 0 then c.p_actual_mw end) * 0.25 / s.rated_mwh, 1) as equiv_full_cycles,
    round(sum(c.da_price_eur_mwh * c.p_actual_mw * 0.25) / 1000.0, 1)                     as arbitrage_revenue_keur,
    -- share of active intervals where actual deviates more than 5 % of rated power from setpoint
    round(100.0 * sum(case when c.p_setpoint_mw <> 0
                            and abs(c.p_actual_mw - c.p_setpoint_mw) > 0.05 * s.rated_mw then 1 else 0 end)
              / nullif(sum(case when c.p_setpoint_mw <> 0 then 1 else 0 end), 0), 2)       as tracking_violation_pct,
    round(100.0 * avg(c.comms_ok), 2)                                                     as data_completeness_pct
from {{ ref('int_scada_clean') }} c
join {{ ref('stg_sites') }} s using (site_id)
group by c.site_id, month, s.rated_mwh, s.rated_mw
