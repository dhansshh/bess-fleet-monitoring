# BESS Fleet Monitor

![CI](https://github.com/dhansshh/bess-fleet-monitoring/actions/workflows/ci.yml/badge.svg)
 
An end-to-end data project for a grid-scale **battery energy storage (BESS) fleet**: from raw SCADA telemetry and O&M tickets to contractual availability, liquidated damages (LDs) and an interactive operations dashboard.

> **Data note:** all telemetry, tickets, prices and contract terms are **simulated** (see `src/generate_data.py`). The behaviour is modelled on typical European front-of-meter BESS: price-driven arbitrage, block-level PCS/BMS/HVAC faults, planned maintenance, TSO curtailment and SCADA communication gaps. No real asset is described.

## The question

An LTSA (long-term service agreement) guarantees a monthly availability per site. If availability falls below the guarantee, the service provider pays liquidated damages. The operations team needs to know:

1. What was each site's **contractual** availability, after excusing events the contract allows?
2. Which months triggered **LDs**, and how much?
3. Which **fault categories** drive the downtime?
4. Is the **SCADA data** complete enough to trust the numbers, and where are the gaps?
5. Is the EMS **dispatching** as intended (setpoint tracking, round-trip efficiency, cycles)?

## Fleet (simulated)

| Site | Country | Blocks | Rated | Guarantee |
|---|---|---|---|---|
| BAV-01 Bavaria Storage 1 | DE | 8 × 2.5 MW / 5 MWh | 20 MW / 40 MWh | 97.0 % |
| NRW-02 Rhineland Storage 2 | DE | 10 × 2.5 MW / 5 MWh | 25 MW / 50 MWh | 97.0 % |
| NL-03 Groningen Storage 3 | NL | 12 × 2.5 MW / 5 MWh | 30 MW / 60 MWh | 97.5 % |

Period: calendar year 2025, 15-minute resolution (105,120 SCADA rows, ~600 tickets).

## Pipeline

The transformations run in **dbt** on a local **DuckDB** database. Python only generates the raw data and builds the dashboard.

```
src/generate_data.py      ->  data/raw/*.csv                      (simulated plant exports)
dbt build                 ->  data/bess_fleet.duckdb              (staging -> intermediate -> marts, 36 tests)
src/export_dashboard.py   ->  output/dashboard_data.json + CSVs   (reads the marts)
src/build_dashboard.py    ->  output/dashboard.html
```

### dbt models

```
sources (CSV)        staging           intermediate                  marts
-------------        -------           ------------                  -----
sites       ──────>  stg_sites   ───┬──────────────────────────────> dim_sites
scada_site  ──────>  stg_scada   ───┼─> int_scada_gaps ──┬─────────> fct_data_gaps
                                    │                    └─> int_scada_clean ─┬─> fct_performance_monthly
                                    │                                         └─> fct_site_hourly
tickets     ──────>  stg_tickets ───┼─> int_block_interval_state ──────────> fct_availability_monthly
                                    └──────────────────────────────────────> fct_fault_pareto
                                                                             rpt_data_quality
```

| Layer | Model | What happens |
|---|---|---|
| Staging | `stg_sites`, `stg_scada`, `stg_tickets` | Read raw CSVs, cast types and timestamps (Europe/Berlin) |
| Intermediate | `int_scada_gaps` | Gaps-and-islands over missing intervals; gaps ≤ 1 h forward-filled, longer gaps matched to EMS communication-loss tickets, unmatched gaps flagged |
| | `int_scada_clean` | Gap filling: carry forward, then setpoint for power, linear interpolation for SoC |
| | `int_block_interval_state` | Block × 15-min grid for the year (1.05 M rows); one outage state per interval, so overlapping tickets are never double counted; planned-maintenance allowance tracked year-to-date |
| Marts | `fct_availability_monthly` | Contractual availability and liquidated damages per site and month |
| | `fct_performance_monthly` | Energy throughput, round-trip efficiency, equivalent full cycles, arbitrage revenue, setpoint tracking, data completeness |
| | `fct_fault_pareto`, `fct_data_gaps`, `fct_site_hourly`, `rpt_data_quality` | Fault Pareto with MTTR, gap log, hourly profile and data-quality summary for the dashboard |

The dashboard is declared as a dbt **exposure**, so `dbt docs` shows the full lineage from raw CSV to dashboard.

### Data tests

36 tests run on every `dbt build`:

- **Generic:** unique / not-null keys, accepted values (event class, gap method, outage state), relationships from SCADA and tickets to sites
- **Singular** (`dbt/tests/`): one reading per site and interval, regular 15-min sampling, ticket end after start, complete block × interval grid, availability within 0–100 %, LDs charged only below the guarantee
- **Warnings:** power more than 5 % above rating, SoC outside 0–100 %

### Validation against the original pandas pipeline

The project started as a pandas pipeline (`src/pipeline.py`, kept as reference). `scripts/check_parity.py` recomputes everything in pandas and compares it with the dbt marts. All 105,120 cleaned SCADA rows, 225 gaps, 36 availability months, the KPIs and the fault Pareto match exactly. CI (GitHub Actions) runs `dbt build` and the parity check on every push.

### Availability formula

```
A = (T − D_counted − D_excused) / (T − D_excused)
```

- `T` = period block-hours
- **Excused:** TSO curtailment; planned maintenance up to 72 h per block per year
- **Counted:** unplanned faults; planned maintenance beyond the allowance
- State priority per interval: grid curtailment > unplanned fault > planned maintenance

## Results (2025, simulated)

| Site | Availability (mean of months) | Months below guarantee | LDs |
|---|---|---|---|
| BAV-01 | 98.24 % | 2 | €3,645 |
| NRW-02 | 97.53 % | 1 | €69,866 |
| NL-03 | 98.48 % | 1 | €8,684 |

- **Main finding:** NRW-02 fell to 90.8 % in July 2025 after a PCS firmware update (3.2.1) caused repeated trips on six blocks. That one month accounts for 85 % of the fleet's €82k LD exposure.
- Fleet SCADA completeness: 98.3 %; 225 gaps, of which 47 could not be explained by a ticket and were flagged.
- Round-trip efficiency ≈ 87 %, about 460 equivalent full cycles per site.

## Dashboard

`output/dashboard.html` is a single self-contained file (no server needed). It shows:

- KPI strip: fleet availability, LD exposure, arbitrage margin, SCADA completeness
- Monthly availability vs guarantee per site (small multiples), LD ledger, downtime split
- Fault Pareto, monthly performance table, daily dispatch profile (power / SoC / price) with day picker
- Data-quality and gap-reconciliation table, plus the method

Open it in a browser, or host it with GitHub Pages.

## Run it

```bash
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
./run_all.sh                      # generate data -> dbt build -> dashboard
python scripts/check_parity.py    # optional: dbt vs pandas reference
```

Or step by step:

```bash
python src/generate_data.py
cd dbt && dbt build --profiles-dir . && cd ..
python src/export_dashboard.py
python src/build_dashboard.py
```

Browse the models and lineage:

```bash
cd dbt && dbt docs generate --profiles-dir . && dbt docs serve --profiles-dir .
```

Query the marts directly:

```bash
duckdb data/bess_fleet.duckdb "SELECT * FROM marts.fct_availability_monthly WHERE site_id = 'NRW-02';"
```

## Stack

dbt (dbt-duckdb) · DuckDB · SQL · Python (pandas, NumPy) · GitHub Actions · HTML/SVG dashboard (no framework)

## Possible extensions

- Replace the simulated price with real day-ahead prices (e.g. ENTSO-E Transparency Platform API)
- Load into Power BI or Grafana from the DuckDB marts / CSV exports
- Swap the DuckDB target for Snowflake / BigQuery / Azure SQL (only `profiles.yml` changes) and schedule `dbt build`
- Incremental models for the 15-min SCADA table once data arrives daily
- Battery state-of-health tracking and degradation forecasting
