"""
DSLIB 3.4 -> raw CSV extract for SQL analysis.
Source: C:/Users/DELL/Downloads/DSLIB3.4/DSLIB 3.4/Excel/<project>.xlsx
Output: ./dslib_sql_export/*.csv  (raw, uncleaned — for you to clean in SQL)

Sheets extracted (per project):
  01_baseline_schedule.csv  - activities: ID, Name, WBS, preds/succs, dates, duration, costs
  02_resources.csv          - resources: ID, Name, Type, Availability, costs, Assigned To
  03_risk_analysis.csv      - risk: duration profiles (optimistic/most probable/pessimistic)
  04_tracking_evm.csv       - tracking/EVM: PV, EV, AC, SPI, CPI, SV, CV, p-factor, EAC
  00_projects_master.csv    - master overview from DSLIB_Analysis_Sheet.xlsx (one row per project)

Each row carries `project_code` (e.g. C2011-01) so tables join back to the master.
No cleaning is applied — dates, durations ('766d', '1d 2h', '4h'), and missing
values are exported exactly as they appear in the source files.
"""

import os
import sys
import csv
import openpyxl
from datetime import datetime, date, time

from pathlib import Path

DSLIB_DIR = Path("C:/Users/DELL/Downloads/DSLIB3.4/DSLIB 3.4")
EXCEL_DIR = DSLIB_DIR / "Excel"
ANALYSIS_SHEET = DSLIB_DIR / "DSLIB_Analysis_Sheet.xlsx"
OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "dslib_sql_export")


def cell(v):
    """Convert a cell value to a raw string for CSV (keep original formatting)."""
    if v is None:
        return ""
    if isinstance(v, (datetime, date)):
        return v.isoformat()
    if isinstance(v, time):
        return v.isoformat()
    if isinstance(v, float) and v == int(v):
        # keep as-is but drop trailing .0 for whole numbers stored as float
        return str(int(v))
    return str(v)


def read_sheet_rows(ws, header_row_index=1):
    """
    Read a worksheet where:
      row 0 (index 0) = group/category headers (ignored)
      row 1 (index 1) = actual column names
      row 2+        = data
    Returns (headers, rows) as lists of strings.
    """
    rows = list(ws.iter_rows(values_only=True))
    if len(rows) <= header_row_index + 1:
        return [], []
    headers = [cell(h) for h in rows[header_row_index]]
    # dedupe empty/None headers
    seen = {}
    clean_headers = []
    for h in headers:
        if h == "" or h is None:
            h = "Column_" + str(len(clean_headers) + 1)
        if h in seen:
            seen[h] += 1
            h = f"{h}_{seen[h]}"
        else:
            seen[h] = 0
        clean_headers.append(h)
    data = []
    for r in rows[header_row_index + 1:]:
        # skip fully-empty rows
        if all((v is None or str(v).strip() == "") for v in r):
            continue
        data.append([cell(v) for v in r[: len(clean_headers)]])
    return clean_headers, data


def extract_project(filepath):
    """Extract all relevant sheets from one project Excel file."""
    project_code = os.path.splitext(os.path.basename(filepath))[0]
    out = {}
    wb = openpyxl.load_workbook(filepath, data_only=True)
    for sheet_name in ["Baseline Schedule", "Resources", "Risk Analysis", "Tracking Overview"]:
        if sheet_name not in wb.sheetnames:
            continue
        ws = wb[sheet_name]
        headers, data = read_sheet_rows(ws, header_row_index=1)
        if not headers:
            continue
        # prepend project_code column
        headers = ["project_code"] + headers
        rows = [[project_code] + r for r in data]
        out[sheet_name] = (headers, rows)
    wb.close()
    return out


def extract_master_overview():
    """Extract the master DSLIB overview sheet (one row per project)."""
    wb = openpyxl.load_workbook(ANALYSIS_SHEET, data_only=True)
    if "DSLIB" not in wb.sheetnames:
        wb.close()
        return [], []
    ws = wb["DSLIB"]
    # row 0 = group headers, row 1 = sub headers, row 2 = actual column names, row 3+ = data
    rows = list(ws.iter_rows(values_only=True))
    if len(rows) <= 3:
        wb.close()
        return [], []
    headers = [cell(h) for h in rows[2]]
    seen = {}
    clean_headers = []
    for h in headers:
        if h == "" or h is None:
            h = "Column_" + str(len(clean_headers) + 1)
        if h in seen:
            seen[h] += 1
            h = f"{h}_{seen[h]}"
        else:
            seen[h] = 0
        clean_headers.append(h)
    data = []
    for r in rows[3:]:
        if all((v is None or str(v).strip() == "") for v in r):
            continue
        data.append([cell(v) for v in r[: len(clean_headers)]])
    wb.close()
    return clean_headers, data


def write_csv(filename, headers, rows):
    path = os.path.join(OUT_DIR, filename)
    with open(path, "w", newline="", encoding="utf-8") as f:
        writer = csv.writer(f)
        writer.writerow(headers)
        writer.writerows(rows)
    return path, len(rows)


def main():
    os.makedirs(OUT_DIR, exist_ok=True)

    # --- per-project sheets ---
    all_baseline = []
    all_resources = []
    all_risk = []
    all_tracking = []
    baseline_h = resources_h = risk_h = tracking_h = None

    xlsx_files = sorted(
        f for f in os.listdir(EXCEL_DIR) if f.lower().endswith(".xlsx")
    )
    print(f"Found {len(xlsx_files)} project Excel files.")
    processed = 0
    skipped = 0

    for fname in xlsx_files:
        fpath = os.path.join(EXCEL_DIR, fname)
        try:
            sheets = extract_project(fpath)
        except Exception as e:
            print(f"  SKIP {fname}: {e}")
            skipped += 1
            continue

        if "Baseline Schedule" in sheets:
            h, r = sheets["Baseline Schedule"]
            baseline_h = h
            all_baseline.extend(r)
        if "Resources" in sheets:
            h, r = sheets["Resources"]
            resources_h = h
            all_resources.extend(r)
        if "Risk Analysis" in sheets:
            h, r = sheets["Risk Analysis"]
            risk_h = h
            all_risk.extend(r)
        if "Tracking Overview" in sheets:
            h, r = sheets["Tracking Overview"]
            tracking_h = h
            all_tracking.extend(r)

        processed += 1
        if processed % 50 == 0:
            print(f"  processed {processed}/{len(xlsx_files)}...")

    print(f"Processed {processed}, skipped {skipped}.")

    # write per-project CSVs
    written = []
    if baseline_h:
        written.append(write_csv("01_baseline_schedule.csv", baseline_h, all_baseline))
    if resources_h:
        written.append(write_csv("02_resources.csv", resources_h, all_resources))
    if risk_h:
        written.append(write_csv("03_risk_analysis.csv", risk_h, all_risk))
    if tracking_h:
        written.append(write_csv("04_tracking_evm.csv", tracking_h, all_tracking))

    # --- master overview ---
    m_h, m_data = extract_master_overview()
    if m_h:
        written.append(write_csv("00_projects_master.csv", m_h, m_data))

    print("\n=== WRITTEN FILES ===")
    for path, n in written:
        print(f"  {os.path.basename(path)}  ({n} data rows)")

    # README
    readme = os.path.join(OUT_DIR, "README.md")
    with open(readme, "w", encoding="utf-8") as f:
        f.write("# DSLIB 3.4 — Raw CSV Export for SQL Analysis\n\n")
        f.write("## Source\n")
        f.write("DSLIB / PSLIB (Dynamic Scheduling Library), Ghent University (UGent).\n")
        f.write("Authors: Mario Vanhoucke & Tom Servranckx.\n")
        f.write("Release: v3.4 (September 2026), 231 empirical projects (2011–2025).\n")
        f.write("Citation: Batselier, J. & Vanhoucke, M. (2015). *Construction and evaluation framework for a real-life project database.* International Journal of Project Management, 33(3), 697–710. https://doi.org/10.1016/j.ijproman.2014.09.004\n")
        f.write("GitHub: https://github.com/mariovanhoucke/DSLIB-Dynamic-Scheduling-Empirical-Project-Library\n\n")
        f.write("## Important — Data is RAW / UNCLEANED\n")
        f.write("No cleaning, deduplication, or type coercion has been applied. Durations appear as raw strings ")
        f.write("(e.g. `766d`, `1d 2h`, `4h`), dates are ISO strings, missing values are empty cells. ")
        f.write("Clean and type-cast in SQL before analysis.\n\n")
        f.write("## Files\n")
        f.write("| File | Description |\n")
        f.write("|------|-------------|\n")
        f.write("| `00_projects_master.csv` | Master overview: one row per project — code, name, sector, #activities, planned duration, BAC budget, resource counts, sensitivity & performance metrics (CPI, SPI, p-factor), real duration/cost. |\n")
        f.write("| `01_baseline_schedule.csv` | Activity-level baseline: ID, Name, WBS, predecessors, successors, baseline start/end, duration, resource demand, fixed/variable/total cost. |\n")
        f.write("| `02_resources.csv` | Resource-level: ID, Name, Type (Renewable/Consumable), Availability, Cost/Use, Cost/Unit, Assigned To, Total Cost. |\n")
        f.write("| `03_risk_analysis.csv` | Risk/duration profiles: Optimistic, Most Probable, Pessimistic durations and % variations per activity. |\n")
        f.write("| `04_tracking_evm.csv` | Tracking / Earned Value Management: PV, EV, AC, ES, SV, SPI, CV, CPI, SV(t), SPI(t), p-factor, EAC forecasts (where available in source). |\n\n")
        f.write("## Joining\n")
        f.write("All tables include `project_code` (e.g. `C2011-01`) as the join key to `00_projects_master.csv`.\n\n")
        f.write("## Suggested SQL analysis (PMO / project-control portfolio)\n")
        f.write("- Schedule performance: SPI, SV by project/sector/year\n")
        f.write("- Cost performance: CPI, CV, budget vs actual\n")
        f.write("- Forecast accuracy: EAC vs real cost/duration\n")
        f.write("- Resource utilisation: assignments by type and project\n")
        f.write("- Risk exposure: optimistic vs pessimistic duration spread\n")
    print(f"\nREADME written to {readme}")
    print("\nDone. Import these CSVs into SQL Server / PostgreSQL / MySQL / SQLite and start querying.")


if __name__ == "__main__":
    main()
