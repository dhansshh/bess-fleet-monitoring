-- LDs must be charged if and only if the month is below the guarantee.
select site_id, month, availability_pct, guaranteed_pct, ld_eur
from {{ ref('fct_availability_monthly') }}
where (availability_pct >= guaranteed_pct and ld_eur > 0)
   or (availability_pct <  guaranteed_pct - 0.001 and ld_eur = 0)
