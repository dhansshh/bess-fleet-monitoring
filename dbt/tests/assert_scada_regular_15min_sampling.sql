-- Telemetry must be sampled every 15 minutes without missing timestamps.
select site_id, ts, ts - lag(ts) over (partition by site_id order by ts) as step
from {{ ref('stg_scada') }}
qualify step is not null and step <> interval 15 minute
