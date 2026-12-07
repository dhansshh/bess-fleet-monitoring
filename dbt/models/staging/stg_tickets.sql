select
    ticket_id,
    site_id,
    block_id,
    cast(right(block_id, 2) as integer)  as block_no,
    category,
    component,
    event_class,                          -- unplanned | planned | grid
    start_ts::timestamptz                 as start_ts,
    end_ts::timestamptz                   as end_ts,
    duration_h::double                    as duration_h,
    component <> 'EMS'                    as is_physical_outage   -- EMS = comms only, block keeps running
from {{ source('raw', 'tickets') }}
