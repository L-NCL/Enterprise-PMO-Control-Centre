# Enterprise PMO Control Centre — Project Report

Project Portfolio Governance & Performance Management case study
Built on DSLIB/PSLIB v3.4 data from Ghent University (231 real projects, 2011–2025)

---

## 1. Introduction

This report documents the Enterprise PMO Control Centre, a data cleaning and analytics project that transforms raw project portfolio data into a Power BI-ready reporting layer. The work was carried out as a portfolio case study for PMO Analyst, Project Controls, and Business Analyst roles.

### 1.1 Data source

The underlying data is the DSLIB / PSLIB v3.4 Dynamic Scheduling Library from Ghent University (UGent), authored by Mario Vanhoucke and Tom Servranckx. It contains 231 empirical projects spanning 2011–2025 across construction, engineering, IT, events, education, and mobility sectors.

Citation: Batselier, J. & Vanhoucke, M. (2015). *Construction and evaluation framework for a real-life project database.* International Journal of Project Management, 33(3), 697–710. https://doi.org/10.1016/j.ijproman.2014.09.004

### 1.2 Objective

The goal was to take five raw CSV files, clean them through a disciplined, auditable SQL pipeline, and produce analytical views that a PMO team could connect to Power BI for portfolio governance. The emphasis was on transparency: every transformation is logged, no original data is deleted, and missing values are never silently filled with zero.

### 1.3 Method overview

The project follows a 4-layer architecture in PostgreSQL 18:

| Layer | Purpose | Objects |
|-------|---------|---------|
| RAW (`public.*`) | Original CSV data, unchanged | 5 tables |
| STAGING | Extracted shapes and overflow metadata | 2 tables |
| CLEAN (`clean.*`) | Validated views, every row preserved | 6 views |
| ANALYTICS (`analytics.*`) | Power BI-ready views with calculations | 8 views |
| AUDIT | Immutable log of every transformation | 1 table (69,000+ entries) |

All cleaning was done in views, never by altering the raw tables. Scripts are idempotent and rerunnable.

---

## 2. Limitations of the data

It is important to be upfront about what this data can and cannot tell us. The following limitations were documented during the cleaning and validation process:

### 2.1 Coverage gaps

Not all 231 projects have data in every dataset:

| Dataset | Projects with data | Projects missing |
|---------|-------------------|------------------|
| Projects master | 231 | 0 |
| Baseline schedule | 229 | 2 (C2024-03, C2024-04) |
| Risk analysis | 229 | 2 (same as above) |
| Resources | 106 | 125 |
| Resource assignments | 72 | 159 |
| EVM tracking | 117 | 114 |

This means portfolio-level analysis can only be complete for the 33 projects that have all five datasets. The remaining 198 projects are missing at least one data source.

### 2.2 Missing values are preserved as NULL

Missing values were never replaced with zero unless zero was genuinely supported by the source. This means:
- 17 resources have no type (Renewable/Consumable) recorded
- 60 resources have no availability recorded
- 317 resources have no assignment text
- 275 resource rows have no total cost
- 60 resource rows have no Cost/Use
- 63 resource rows have no Cost/Unit

Any dashboard measure that sums or averages these fields will naturally exclude the NULLs, which is correct — but users should be aware that totals represent only the projects/resources that actually reported values.

### 2.3 Financial measures are at different grains and are not additive

Three different cost figures exist for projects:
- **BAC** (Budget at Completion) from the master table — project level
- **Baseline activity cost sum** from baseline_schedule — activity level, summed to project
- **Resource total cost** from resources — resource level, summed to project
- **EVM Actual Cost** from tracking_evm — snapshot level, latest per project

These are at different grains and measure different things. For example, 157 projects show baseline cost exceeding BAC, and 78 projects show latest EVM AC exceeding BAC. These are flagged for investigation but are not automatically interpreted as overspending — they may reflect different cost definitions, scope changes, or data quality issues in the source.

### 2.4 RAG thresholds are illustrative only

The dashboard uses red/yellow/green health indicators based on SPI and CPI. The thresholds used (≥0.95 green, 0.90–0.95 yellow, <0.90 red) are documented as illustrative and configurable. They are not an approved organisational standard and should not be treated as a formal project health rating.

### 2.5 80/100/120 are duration multipliers, not probabilities

The risk analysis optimistic/most probable/pessimistic values follow an 80/100/120 pattern, meaning 0.8× / 1.0× / 1.2× of the most probable duration. These are duration multipliers for scenario modelling, not probability distributions. No Monte Carlo simulation or probabilistic risk scoring was applied.

### 2.6 Duplicate records retained and flagged

Some duplicate records exist in the source and were retained (not deleted) with flags:
- 22 duplicate EVM snapshot copies (all C2019-08 Blank Label)
- 1 duplicate baseline activity pair (C2023-12 id 89)
- 2 duplicate risk activity pairs (C2023-12 id 89, C2023-13 id 244)

### 2.7 Unclassified data preserved

107 resources have availability values that could not be classified (e.g. role names, codes, or unusual formats like `-1 #cans`, `1 #people`, `10 #10`). These were preserved as raw text and flagged as `unclassified_text` rather than forced into a numeric capacity that would be misleading.

### 2.8 EAC(t) date forecasts are not numeric

The EAC(t) variants in the EVM data are date/time forecasts, not cost numbers. They were kept as timestamps and not cast to numeric, which means they cannot be used in financial calculations directly.

---

## 3. Dashboard description

### 3.1 File

The Power BI dashboard is `Enterprise_PMO_Control_Centre.pbix`. It connects to the PostgreSQL `analytics` schema on `localhost:5432`, database `dslib_pmo`.

### 3.2 Pages and visuals

The dashboard contains the following sections:

**KPI cards (top row):**
- Total Projects: 231
- Total Portfolio BAC: €6.90bn
- Average Planned Duration: 8.25 months
- EVM Tracking: 50.65% (projects with EVM data)
- Total Planned Activities: 25K
- Average Modelled Activity: 37.10 hours (based on 15,774 eligible hourly records)

**Project Tracking Authenticity Status** (donut chart): Shows data provenance (Green / Yellow / Orange / Unknown) — this is about data quality, not project delivery health.

**Resource Conflict Assessment** (bar chart): Feasible / Conflict / Unknown counts.

**Portfolio Cost & Schedule Performance** (scatter): SPI vs CPI by project, colour-coded by risk level.

**Project Delivery Risk — Additional Hours** (bar chart): Top projects by risk exposure in additional hours.

**Top 10 Project Submitters** (bar chart): Project submitter names with submission counts.

**Resource Allocation Distribution** (bar chart): Allocation by resource type (Paving Material, Materials, Labor, etc.).

**Project Budget vs Actual Cost** (scatter): Budget vs actual cost by project, highlighting large variances (e.g., Steel industry).

**Projects by Resource Count** (bar chart): Number of resources assigned per project.

### 3.3 Connections

The dashboard imports from the 8 `analytics.*` views. No DAX measures were written for the core calculations — SPI, CPI, SV, CV, RAG flags, scenario durations, and data quality flags are all pre-calculated in the SQL views. This keeps the Power BI model simple and the calculations auditable in SQL.

Screenshots are in `Image proof/`.

---

## 4. What we found

### 4.1 Portfolio composition

- 231 projects across Construction, Engineering, IT, Events, Education, and Mobility sectors
- Portfolio BAC totals €6.90bn
- Average planned duration is 8.25 months
- 25,647 baseline activities across all projects (average ~111 activities per project)
- 5,326 resource assignments parsed and validated against baseline activities

### 4.2 Performance

- Of the 117 projects with EVM data, SPI and CPI calculations were validated with zero formula failures across 1,514 EVM rows
- All EVM formula checks (SV = EV − PV, SPI = EV/NULLIF(PV,0), CV = EV − AC, CPI = EV/NULLIF(AC,0)) passed
- 78 of 117 tracked projects show latest Actual Cost exceeding BAC — flagged for investigation
- Baseline cost exceeds BAC for 157 projects — flagged for investigation

### 4.3 Data quality

- All 5,326 resource assignments matched to baseline activities — zero unmatched references
- All 808 raw resource rows preserved in the clean view — zero rows deleted
- 107 resources have unclassified availability values preserved raw
- 1 blank summary row (C2016-42) retained and flagged
- 1 assignment name mismatch (C2016-42 resource id 8, "Engineer2" vs assignment "Engineer") retained and flagged
- All transformations logged in the audit table (69,000+ entries across all phases)

### 4.4 Coverage

- 33 projects have all five datasets (master, baseline, risk, resources, EVM)
- 114 projects lack EVM tracking and are shown as "not_rated" in health indicators — not treated as zero performance
- 125 master projects have no resource data
- 159 master projects have no assignment data

---

## 5. Recommendations

Based on the findings above, the following recommendations are made for anyone extending this work:

### 5.1 Immediate (data quality)

1. **Investigate the 2 missing projects (C2024-03, C2024-04)** — they exist in the master but have no baseline or risk data. Determine if this is a source gap or an extraction issue.
2. **Review the 157 projects where baseline cost exceeds BAC** — determine whether this reflects scope changes, different cost definitions, or data entry errors in the source.
3. **Review the 78 projects where latest EVM AC exceeds BAC** — same as above, at the EVM snapshot level.
4. **Classify the 107 unclassified availability values** — if resource capacity is needed for planning, these values require manual review to determine whether they represent people, machines, or other units.

### 5.2 Analytical extensions

5. **Add a date dimension** — the current model uses dates inline in facts. A formal DimDate table would enable time-intelligence reporting (monthly trends, year-over-year, rolling averages).
6. **Add forecast accuracy analysis** — compare EAC forecasts against actual final costs/durations where the source provides real outcomes.
7. **Add risk scoring** — the 80/100/120 duration multipliers could be extended into a simple risk score (e.g., spread between optimistic and pessimistic as a volatility indicator).
8. **Monitor the C2016-42 overflow** — this project has 20 exported fields instead of 9, including a project cost grand total (157,316) and cost share percentages. If more projects have this pattern, the loader should handle it generally rather than as a special case.

### 5.3 Governance

9. **Treat RAG indicators as illustrative** — the red/yellow/green thresholds are not an approved standard. Any organisation adopting this dashboard should calibrate thresholds to their own tolerances.
10. **Document the grain rules** — financial measures at different grains (BAC vs baseline cost vs resource cost vs EVM AC) should not be added together. Any report combining them must state the grain and the investigation flag.

---

## 6. Appendix — Formulas used

All calculations are implemented in **SQL** (not DAX). The complete list is in `SQL_FORMULAS_REFERENCE.md`. The core formulas are reproduced below for reference.

### 6.1 Currency parsing (`clean.parse_currency`)

Strips currency symbols (€ $ £ ¥), handles decimal comma or point, thousands separators, and treats ambiguous formats (e.g. `1.234` with three digits after a single dot) as NULL rather than guessing.

Applied to BAC and Actual Cost in `clean_projects_master`.

### 6.2 Date parsing

ISO dates parsed directly. Weekday format `"Mon 22/08/16"` parsed to `2016-08-22`. Unparseable values flagged rather than forced.

Applied to baseline start/end, tracking period dates, status dates, and earned schedule dates.

### 6.3 Duration parsing

Text durations like `4d`, `1w 1d` converted to hours (1w = 5d = 40h, 1d = 8h). Plain numbers treated as days.

### 6.4 EVM formulas

| Metric | Formula | NULL handling |
|--------|---------|---------------|
| CV (Cost Variance) | EV − AC | NULL if either is NULL |
| SV (Schedule Variance) | EV − PV | NULL if either is NULL |
| CPI (Cost Performance Index) | EV / NULLIF(AC, 0) | NULL if AC = 0 or either is NULL |
| SPI (Schedule Performance Index) | EV / NULLIF(PV, 0) | NULL if PV = 0 or either is NULL |

### 6.5 Scenario durations (risk analysis)

| Scenario | Formula |
|----------|---------|
| Optimistic duration | baseline_duration_days × optimistic_pct / 100 |
| Most probable duration | baseline_duration_days × most_probable_pct / 100 |
| Pessimistic duration | baseline_duration_days × pessimistic_pct / 100 |

Where the percentage block is present. For `manual_absolute` profiles, absolute hours are used directly.

### 6.6 Illustrative RAG thresholds

| Indicator | Green | Yellow | Red |
|-----------|-------|--------|-----|
| SPI | ≥ 0.95 | 0.90 – 0.95 | < 0.90 |
| CPI | ≥ 0.95 | 0.90 – 0.95 | < 0.90 |

Projects without EVM data are shown as `not_rated`, not zero performance. These thresholds are illustrative and configurable — not an approved organisational standard.

### 6.7 Availability classification

Values were classified into: `numeric_capacity`, `people_capacity`, `machine_capacity`, `percentage_capacity`, `unclassified_text`, or `missing`. Unclassified values were preserved as raw text with NULL capacity — never forced into a numeric value.

### 6.8 Assignment parsing

Semicolon-separated assignment strings were split into segments matching one of three patterns:
- `bare_id` — just an activity ID (quantity left as NULL)
- `id_quantity_name` — ID, quantity, and resource name in brackets
- `id_quantity_unit_name` — ID, quantity, unit marker (F), and name

All 5,326 segments were validated against `clean_baseline_schedule` with zero unmatched references.

---

**End of report**
