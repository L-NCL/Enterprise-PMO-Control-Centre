# DSLIB 3.4 — Raw CSV Export for SQL Analysis

## Source
DSLIB / PSLIB (Dynamic Scheduling Library), Ghent University (UGent).
Authors: Mario Vanhoucke & Tom Servranckx.
Release: v3.4 (September 2026), 231 empirical projects (2011–2025).
Citation: Batselier, J. & Vanhoucke, M. (2015). *Construction and evaluation framework for a real-life project database.* International Journal of Project Management, 33(3), 697–710. https://doi.org/10.1016/j.ijproman.2014.09.004
GitHub: https://github.com/mariovanhoucke/DSLIB-Dynamic-Scheduling-Empirical-Project-Library

## Important — Data is RAW / UNCLEANED
No cleaning, deduplication, or type coercion has been applied. Durations appear as raw strings (e.g. `766d`, `1d 2h`, `4h`), dates are ISO strings, missing values are empty cells. Clean and type-cast in SQL before analysis.

## Files
| File | Description |
|------|-------------|
| `00_projects_master.csv` | Master overview: one row per project — code, name, sector, #activities, planned duration, BAC budget, resource counts, sensitivity & performance metrics (CPI, SPI, p-factor), real duration/cost. |
| `01_baseline_schedule.csv` | Activity-level baseline: ID, Name, WBS, predecessors, successors, baseline start/end, duration, resource demand, fixed/variable/total cost. |
| `02_resources.csv` | Resource-level: ID, Name, Type (Renewable/Consumable), Availability, Cost/Use, Cost/Unit, Assigned To, Total Cost. |
| `03_risk_analysis.csv` | Risk/duration profiles: Optimistic, Most Probable, Pessimistic durations and % variations per activity. |
| `04_tracking_evm.csv` | Tracking / Earned Value Management: PV, EV, AC, ES, SV, SPI, CV, CPI, SV(t), SPI(t), p-factor, EAC forecasts (where available in source). |

## Joining
All tables include `project_code` (e.g. `C2011-01`) as the join key to `00_projects_master.csv`.

## Suggested SQL analysis (PMO / project-control portfolio)
- Schedule performance: SPI, SV by project/sector/year
- Cost performance: CPI, CV, budget vs actual
- Forecast accuracy: EAC vs real cost/duration
- Resource utilisation: assignments by type and project
- Risk exposure: optimistic vs pessimistic duration spread
