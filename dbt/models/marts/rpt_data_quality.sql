-- One-row data-quality summary of the raw SCADA feed.
with s as (select * from {{ ref('stg_scada') }}),
r as (select * from {{ ref('stg_sites') }}),
g as (select * from {{ ref('int_scada_gaps') }})
select
    (select count(*) from s join r using (site_id)
       where abs(s.p_actual_mw) > r.rated_mw * 1.05)                          as power_above_rating,
    (select count(*) from s where soc_pct < 0 or soc_pct > 100)                as soc_out_of_range,
    (select count(*) from s)                                                   as scada_rows,
    (select count(*) from s where p_actual_mw is null)                         as missing_intervals,
    (select round(100.0 * count(p_actual_mw) / count(*), 2) from s)            as completeness_pct,
    (select count(*) from g)                                                   as gaps_total,
    (select count(*) from g where method = 'forward_fill')                     as gaps_forward_fill,
    (select count(*) from g where method = 'reconciled_ticket')                as gaps_reconciled_ticket,
    (select count(*) from g where method = 'interpolated_unexplained')         as gaps_unexplained
