-- Hourly site profile for the dashboard drill-down (keeps the export small).
-- Hours are bucketed on absolute time, so the repeated 02:00 hour when clocks go back
-- in October stays two separate hours instead of being merged.
select
    site_id,
    to_timestamp(floor(epoch(ts) / 3600) * 3600)  as hour_ts,
    avg(da_price_eur_mwh)                         as da_price_eur_mwh,
    avg(p_setpoint_mw)                            as p_setpoint_mw,
    avg(p_actual_mw)                              as p_actual_mw,
    avg(soc_pct)                                  as soc_pct,
    avg(available_mw_reported)                    as available_mw_reported
from {{ ref('int_scada_clean') }}
group by site_id, hour_ts
