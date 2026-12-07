select
    site_id,
    ts::timestamptz                    as ts,
    da_price_eur_mwh::double           as da_price_eur_mwh,
    p_setpoint_mw::double              as p_setpoint_mw,
    p_actual_mw::double                as p_actual_mw,       -- + discharge / - charge
    soc_pct::double                    as soc_pct,
    available_mw_reported::double      as available_mw_reported,
    comms_ok::integer                  as comms_ok
from {{ source('raw', 'scada_site') }}
