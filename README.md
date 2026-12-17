# Enterprise PMO Control Centre

Project Portfolio Governance & Performance Management — a SQL-based data cleaning and analytics case study built on the DSLIB/PSLIB v3.4 project library from Ghent University.

This project takes 5 raw CSV files (231 real-world projects, 2011–2025), cleans them through a 4-layer PostgreSQL pipeline, and exposes 8 analytical views for Power BI reporting. It was built as a portfolio case study for PMO Analyst / Project Controls / Business Analyst roles.

---

## What's in this repository

| Folder / File | Contents |
|---------------|----------|
| `data/raw/` | Original unmodified CSV exports from the source library |
| `data/exports/` | CSV exports ready for SQL loading (same structure as raw) |
| `sql/raw/` | Python CSV loader script |
| `sql/clean/` | Phase 2–7 cleaning scripts (projects master, baseline, EVM, risk, resources) |
| `sql/analytics/` | Phase 7–8 validation and analytical view scripts |
| `docs/` | PROJECT_REPORT.md, SQL_FORMULAS_REFERENCE.md, DATA_DICTIONARY.md, ANALYTICS_DATA_DICTIONARY.md, CLEANING_SPEC_APPROVED.md, DATA_CLEANING_PLAN.md |
| `powerbi/` | Enterprise_PMO_Control_Centre.pbix — Power BI dashboard file |
| `screenshots/` | Dashboard screenshots |
| `README.md` | This file |
| `.gitignore` | Git ignore rules |

---

## Data source

**DSLIB / PSLIB v3.4** — Dynamic Scheduling Library, Ghent University (UGent).
Authors: Mario Vanhoucke & Tom Servranckx.
Release: v3.4, 231 empirical projects (2011–2025).
Citation: Batselier, J. & Vanhoucke, M. (2015). *Construction and evaluation framework for a real-life project database.* International Journal of Project Management, 33(3), 697–710. https://doi.org/10.1016/j.ijproman.2014.09.004
Source: https://github.com/mariovanhoucke/DSLIB-Dynamic-Scheduling-Empirical-Project-Library

The raw data is real project data, not synthetic. It includes construction, engineering, IT, events, education, and mobility sectors.

---

## Data layers

### Raw (`data/raw/` / `public.*`)

Five CSV files loaded exactly as received, all columns as TEXT, empty strings for missing values:
- `00_projects_master.csv` — 243 rows (231 projects + 12 summary rows + 1 formula row)
- `01_baseline_schedule.csv` — 25,647 activity rows
- `02_resources.csv` — 808 resource rows (9 declared fields; 9 rows for C2016-42 have 20 fields)
- `03_risk_analysis.csv` — 25,626 risk estimate rows
- `04_tracking_evm.csv` — 1,564 EVM tracking snapshots

**Never modified.** All transformations happen in views.

### Cleaned (`clean.*` views in PostgreSQL)

Views that preserve every original row, standardise types, parse dates/currencies/durations, and flag anomalies instead of silently discarding them:
- `clean_projects_master` — 231 projects
- `clean_baseline_schedule` — 25,647 rows (incl. 225 project summaries, 24 null IDs, 1 duplicate pair)
- `clean_resources` — 808 resources (all preserved, incl. 1 blank summary row)
- `clean_risk_analysis` — 25,626 rows
- `clean_tracking_evm` — 1,564 snapshots
- `clean_resource_activity_assignments` — 5,326 parsed assignment segments

### Analytics (`analytics.*` views)

Eight Power BI-ready views. Core cleaning, EVM calculations and analytical transformations are implemented in **SQL**. Power BI **DAX measures** support selected report-level calculations and conditional formatting (risk exposure colouring, visual formatting):
- `vw_project_portfolio` — 231 rows, one per project
- `vw_schedule_performance` — 25,398 valid activities
- `vw_evm_performance` — 1,564 snapshots
- `vw_latest_project_status` — 117 latest snapshots
- `vw_risk_performance` — 25,401 risk activities
- `vw_resource_performance` — 807 resources
- `vw_project_health` — 231 projects
- `vw_financial_controls` — 231 projects

---

## Dashboard

**Power BI file:** `powerbi/Enterprise_PMO_Control_Centre.pbix`

The dashboard connects to the PostgreSQL `analytics` schema and shows:
- Total projects, portfolio BAC (€6.90bn), average planned duration, EVM tracking coverage, planned activities, average modelled activity hours
- Project tracking authenticity status (Green / Yellow / Orange / Unknown)
- Resource conflict assessment (Feasible / Conflict / Unknown)
- Portfolio cost & schedule performance scatter (SPI vs CPI by project)
- Project delivery risk by additional hours
- Top 10 project submitters
- Resource allocation distribution by type
- Project budget vs actual cost scatter
- Projects by resource count

See `screenshots/` for dashboard screenshots.

---

## Key design principles

- **No invented values** — missing data stays NULL, never zero-filled
- **No fan-out joins** — pre-aggregated CTEs prevent duplication at the project level
- **No assumed cost reconciliation** — financial measures at different grains are flagged for investigation, not added together
- **80/100/120 = duration multipliers** (0.8× / 1.0× / 1.2×), NOT probabilities
- **Illustrative RAG only** — SPI/CPI thresholds ≥0.95 / 0.90 are documented as configurable, not approved
- **Projects without EVM = not_rated**, not zero performance
- **All scripts idempotent** — safe to rerun; audit history is preserved

---

## How to reproduce

1. Load the 5 CSVs from `data/raw/` into PostgreSQL (all TEXT columns).
   - See `sql/raw/load_all_csv.py` — configure connection via environment variables (`PGHOST`, `PGPORT`, `PGDATABASE`, `PGUSER`, `PGPASSWORD`).
2. Run the SQL scripts in `sql/clean/` and `sql/analytics/` in numerical order (02 → 08).
3. Connect Power BI to `localhost:5432`, database `dslib_pmo`, schema `analytics`.
4. Load the views you need — recommended starting point: `vw_project_portfolio`, `vw_evm_performance`, `vw_project_health`.

---

## What was found (summary)

- 231 projects across Construction, Engineering, IT, Events, Education, and Mobility sectors
- Portfolio BAC of €6.90bn across all projects
- 117 of 231 projects have EVM tracking data; 114 do not (shown as not_rated, not zero)
- Baseline cost exceeds BAC for 157 projects — flagged for investigation, not assumed to be overspending
- EVM AC exceeds BAC (latest snapshot) for 78 projects — flagged for investigation
- All 5,326 resource assignments matched to baseline activities with zero unmatched references
- All EVM formula checks (SV, SPI, CV, CPI) passed with zero failures
- 107 resources have unclassified availability values that were preserved raw, never forced into numeric capacity

See `docs/PROJECT_REPORT.md` for the full report with limitations, dashboard description, findings, and recommendations.

---

## Appendix: Formulas

Core data cleaning, EVM calculations and analytical transformations are implemented in **SQL**. Power BI **DAX measures** support selected report-level calculations and conditional formatting (risk exposure colouring, visual formatting).

See `docs/SQL_FORMULAS_REFERENCE.md` for the complete list of SQL transformations and calculations used in every phase, including:
- Currency parsing (€ $ £ ¥, comma/point decimals, thousands separators)
- Date parsing (ISO + weekday DD/MM/YY formats)
- Duration parsing (4d, 1w 1d → hours)
- EVM formulas: CV = EV − AC, SV = EV − PV, CPI = EV/NULLIF(AC,0), SPI = EV/NULLIF(PV,0)
- Scenario durations: baseline × (optimistic/most_probable/pessimistic % / 100)
- RAG thresholds: SPI/CPI ≥0.95 green, 0.90–0.95 yellow, <0.90 red (illustrative only)

---

## License

This is a portfolio case study built on public academic data from Ghent University (DSLIB/PSLIB v3.4). The data is real but anonymised project codes are used. No proprietary or confidential information is included.
