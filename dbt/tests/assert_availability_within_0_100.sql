select site_id, month, availability_pct
from {{ ref('fct_availability_monthly') }}
where availability_pct < 0 or availability_pct > 100
