{{ config(severity='warn') }}
-- Readings more than 5 % above site rating: sensor or scaling issue to investigate.
select s.site_id, s.ts, s.p_actual_mw, r.rated_mw
from {{ ref('stg_scada') }} s
join {{ ref('stg_sites') }} r using (site_id)
where abs(s.p_actual_mw) > r.rated_mw * 1.05
