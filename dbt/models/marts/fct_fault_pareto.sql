-- Downtime block-hours and MTTR by fault category (physical outages only; EMS comms excluded).
select
    site_id,
    category,
    event_class,
    count(*)                      as tickets,
    round(sum(duration_h), 1)     as block_hours,
    round(avg(duration_h), 1)     as mttr_h
from {{ ref('stg_tickets') }}
where is_physical_outage
group by site_id, category, event_class
