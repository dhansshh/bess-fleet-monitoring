-- SCADA gap log for the data-quality view and follow-up of unexplained gaps.
select gap_id, site_id, gap_start, gap_end, intervals, hours, method
from {{ ref('int_scada_gaps') }}
