select ticket_id, start_ts, end_ts
from {{ ref('stg_tickets') }}
where end_ts <= start_ts
