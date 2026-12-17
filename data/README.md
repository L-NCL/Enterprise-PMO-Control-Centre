# Data — DSLIB / PSLIB v3.4

This folder contains the CSV exports used in the Enterprise PMO Control Centre.

## Source

**DSLIB / PSLIB (Dynamic Scheduling Library), Ghent University (UGent)**  
Authors: Mario Vanhoucke & Tom Servranckx  
Release: v3.4 — 231 empirical projects (2011–2025)  
Citation: Batselier, J. & Vanhoucke, M. (2015). *Construction and evaluation framework for a real-life project database.* International Journal of Project Management, 33(3), 697–710. https://doi.org/10.1016/j.ijproman.2014.09.004

## Folder Structure

| Folder | Contents |
|--------|----------|
| `raw/` | Original unmodified CSV exports from the source library (all columns as TEXT, empty strings for missing) |
| `exports/` | CSV copies ready for SQL loading via `sql/raw/load_all_csv.py`. Cleaning happens inside PostgreSQL views — these CSVs mirror the raw structure |

## CSV Files

| File | Rows | Description |
|------|------|-------------|
| `00_projects_master.csv` | 243 | Project master (231 projects + 12 summary rows + 1 formula row) |
| `01_baseline_schedule.csv` | 25,647 | Activity-level baseline schedule |
| `02_resources.csv` | 808 | Project resources (106 projects) |
| `03_risk_analysis.csv` | 25,626 | Risk/duration analysis |
| `04_tracking_evm.csv` | 1,564 | Earned Value Management tracking snapshots |

## Join Key

All tables join on `project_code` (format: `Cxxxx-xx`, e.g. `C2011-01`).

## Loading

Use `sql/raw/load_all_csv.py` to load all CSVs into PostgreSQL. All columns are loaded as TEXT; empty strings represent missing values.
