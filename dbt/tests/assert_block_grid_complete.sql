-- Every block must have one state per interval of the contract year (35,040 in 2025).
{% set expected = "(select count(*) from (select unnest(generate_series(timestamptz '" ~ var('period_start') ~ "', timestamptz '" ~ var('period_end') ~ "' - interval 15 minute, interval 15 minute))))" %}
select site_id, block_no, count(*) as n
from {{ ref('int_block_interval_state') }}
group by site_id, block_no
having count(*) <> {{ expected }}
