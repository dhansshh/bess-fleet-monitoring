-- Each site has exactly one reading per 15-min interval.
select site_id, ts, count(*) as n
from {{ ref('stg_scada') }}
group by site_id, ts
having count(*) > 1
