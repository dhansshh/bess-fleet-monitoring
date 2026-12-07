{{ config(severity='warn') }}
select site_id, ts, soc_pct
from {{ ref('stg_scada') }}
where soc_pct < 0 or soc_pct > 100
