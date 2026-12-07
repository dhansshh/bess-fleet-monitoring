select
    site_id,
    site_name,
    country,
    n_blocks::integer                     as n_blocks,
    block_mw::double                      as block_mw,
    block_mwh::double                     as block_mwh,
    rated_mw::double                      as rated_mw,
    rated_mwh::double                     as rated_mwh,
    guaranteed_availability_pct::double   as guaranteed_availability_pct,
    ld_rate_eur_per_mw_per_pct::double    as ld_rate_eur_per_mw_per_pct,
    planned_maint_allowance_h::double     as planned_maint_allowance_h
from {{ source('raw', 'sites') }}
