"""Export the dbt marts (data/bess_fleet.duckdb) to output/ for the dashboard.

Writes output/dashboard_data.json plus CSV extracts. Run after `dbt build`.
"""
import json
from pathlib import Path

import duckdb
import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
DB = ROOT / "data" / "bess_fleet.duckdb"
OUT = ROOT / "output"
TZ = "Europe/Berlin"


def main():
    OUT.mkdir(exist_ok=True)
    con = duckdb.connect(str(DB), read_only=True)
    con.execute(f"SET TimeZone = '{TZ}'")
    q = lambda sql: con.execute(sql).df()

    sites = q("SELECT * FROM marts.dim_sites ORDER BY site_id")
    av = q("SELECT * FROM marts.fct_availability_monthly ORDER BY site_id, month")
    perf = q("SELECT * FROM marts.fct_performance_monthly ORDER BY site_id, month")
    pareto = q("SELECT * FROM marts.fct_fault_pareto ORDER BY block_hours DESC")
    gaps = q("SELECT site_id, strftime(gap_start, '%Y-%m-%d %H:%M:%S%z') AS gap_start, "
             "strftime(gap_end, '%Y-%m-%d %H:%M:%S%z') AS gap_end, intervals, hours, method "
             "FROM marts.fct_data_gaps ORDER BY site_id, gap_start")
    dq = q("SELECT * FROM marts.rpt_data_quality").iloc[0]
    hourly = q("SELECT site_id, strftime(hour_ts, '%Y-%m-%dT%H') AS ts, * EXCLUDE (site_id, hour_ts) "
               "FROM marts.fct_site_hourly ORDER BY site_id, hour_ts").round(2)
    con.close()

    gap_summary = (gaps.groupby(["site_id", "method"])
                   .agg(gaps=("hours", "size"), hours=("hours", "sum")).reset_index())
    dq_summary = {
        "power_above_rating": int(dq.power_above_rating),
        "soc_out_of_range": int(dq.soc_out_of_range),
        "scada_rows": int(dq.scada_rows),
        "missing_intervals": int(dq.missing_intervals),
        "completeness_pct": float(dq.completeness_pct),
        "gaps_total": int(dq.gaps_total),
        "gaps_by_method": {k: int(v) for k, v in gaps.method.value_counts().items()},
    }

    bundle = {
        "generated": pd.Timestamp.now(tz=TZ).isoformat(timespec="minutes"),
        "sites": sites.to_dict("records"),
        "availability": av.to_dict("records"),
        "performance": perf.to_dict("records"),
        "pareto": pareto.to_dict("records"),
        "gaps": gap_summary.to_dict("records"),
        "data_quality": dq_summary,
        "hourly": {
            sid: {"ts": g.ts.tolist(), "price": g.da_price_eur_mwh.tolist(),
                  "sp": g.p_setpoint_mw.tolist(), "act": g.p_actual_mw.tolist(),
                  "soc": g.soc_pct.tolist(), "avail": g.available_mw_reported.tolist()}
            for sid, g in hourly.groupby("site_id")
        },
    }
    (OUT / "dashboard_data.json").write_text(json.dumps(bundle, default=str))
    av.to_csv(OUT / "availability_monthly.csv", index=False)
    perf.to_csv(OUT / "performance_monthly.csv", index=False)
    gaps.to_csv(OUT / "data_gaps_log.csv", index=False)

    yr = av.groupby("site_id").agg(avail=("availability_pct", "mean"), ld=("ld_eur", "sum"),
                                   months_below=("shortfall_pct", lambda s: int((s > 0).sum())))
    print("Data quality:", json.dumps(dq_summary, indent=1))
    print(yr.round(2))


if __name__ == "__main__":
    main()
