#!/usr/bin/env bash
# Full pipeline: raw data -> dbt models + tests -> dashboard
set -euo pipefail
cd "$(dirname "$0")"
python src/generate_data.py
(cd dbt && dbt build --profiles-dir .)
python src/export_dashboard.py
python src/build_dashboard.py
