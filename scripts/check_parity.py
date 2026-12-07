"""Check that the dbt marts reproduce the original pandas pipeline (src/pipeline.py).

Runs the pandas logic in memory (nothing is written) and compares it with the
dbt tables in data/bess_fleet.duckdb. Exit code 1 on any mismatch.

    python scripts/check_parity.py
"""
import sys
from pathlib import Path

import duckdb
import numpy as np
import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))
import pipeline as ref  # noqa: E402

TOL = 1e-6
failures = []


def compare(name, a, b, keys, cols):
    m = a.merge(b, on=keys, suffixes=("_pandas", "_dbt"), how="outer", indicator=True)
    missing = (m["_merge"] != "both").sum()
    worst = {c: float(np.nanmax(np.abs(m[f"{c}_pandas"] - m[f"{c}_dbt"]))) for c in cols}
    bad = {c: d for c, d in worst.items() if not d <= TOL}
    ok = missing == 0 and not bad
    print(f"{'OK  ' if ok else 'FAIL'} {name:<26} rows={len(m):>7,}  unmatched={missing}  "
          f"max_abs_diff={max(worst.values()):.2e}")
    if not ok:
        failures.append((name, missing, bad))


def main():
    sites, scada, tickets = ref.load_raw()
    clean, gaps = ref.clean_scada(scada, tickets)
    idx = pd.date_range("2025-01-01", "2026-01-01", freq="15min", inclusive="left", tz=ref.TZ)
    av = ref.availability(sites, tickets, idx)

    con = duckdb.connect(str(ROOT / "data" / "bess_fleet.duckdb"), read_only=True)
    con.execute(f"SET TimeZone = '{ref.TZ}'")
    q = lambda s: con.execute(s).df()

    # 1. Gap-filled SCADA
    d_clean = q("SELECT site_id, epoch(ts) AS t, p_actual_mw, soc_pct, available_mw_reported, gap_fill "
                "FROM intermediate.int_scada_clean")
    p_clean = clean.assign(t=clean.ts.map(pd.Timestamp.timestamp))[
        ["site_id", "t", "p_actual_mw", "soc_pct", "available_mw_reported", "gap_fill"]]
    compare("int_scada_clean", p_clean, d_clean, ["site_id", "t", "gap_fill"],
            ["p_actual_mw", "soc_pct", "available_mw_reported"])

    # 2. Gap log
    d_gaps = q("SELECT site_id, epoch(gap_start) AS t, intervals, hours, method FROM marts.fct_data_gaps")
    p_gaps = gaps.assign(t=gaps.gap_start.map(pd.Timestamp.timestamp))[["site_id", "t", "intervals", "hours", "method"]]
    compare("fct_data_gaps", p_gaps, d_gaps, ["site_id", "t", "method"], ["intervals", "hours"])

    # 3. Availability and LDs
    cols = ["counted_bh", "excused_bh", "unplanned_bh", "planned_bh", "planned_excess_bh", "grid_bh",
            "period_bh", "availability_pct", "technical_availability_pct", "shortfall_pct", "ld_eur"]
    compare("fct_availability_monthly", av, q("SELECT * FROM marts.fct_availability_monthly"),
            ["site_id", "month"], cols)

    # 4. Performance KPIs (pandas pipeline computes these with the SQL view on SQLite)
    import sqlite3
    sq = sqlite3.connect(":memory:")
    sites.to_sql("sites", sq, index=False)
    tk = tickets.assign(start_ts=tickets.start_ts.astype(str), end_ts=tickets.end_ts.astype(str))
    tk.to_sql("tickets", sq, index=False)
    clean.assign(ts=clean.ts.dt.strftime("%Y-%m-%d %H:%M:%S%z")).to_sql("scada_clean", sq, index=False)
    sq.executescript((ROOT / "sql" / "performance_kpis.sql").read_text())
    perf_cols = ["discharged_mwh", "charged_mwh", "round_trip_eff_pct", "equiv_full_cycles",
                 "arbitrage_revenue_keur", "tracking_violation_pct", "data_completeness_pct"]
    # values are rounded to 0.1 / 0.01 in both, allow one rounding step
    global TOL
    TOL, saved = 0.1 + 1e-9, TOL
    compare("fct_performance_monthly", pd.read_sql("SELECT * FROM v_performance_monthly", sq),
            q("SELECT * FROM marts.fct_performance_monthly"), ["site_id", "month"], perf_cols)
    compare("fct_fault_pareto", pd.read_sql("SELECT * FROM v_fault_pareto", sq),
            q("SELECT * FROM marts.fct_fault_pareto"), ["site_id", "category", "event_class"],
            ["tickets", "block_hours", "mttr_h"])
    TOL = saved

    if failures:
        print("\nMismatches:", failures)
        sys.exit(1)
    print("\nAll dbt marts match the pandas reference implementation.")


if __name__ == "__main__":
    main()
