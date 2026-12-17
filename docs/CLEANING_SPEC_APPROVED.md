# APPROVED CLEANING SPECIFICATION — DSLIB / PSLIB v3.4

**Source**: Ghent University Dynamic Scheduling Library (DSLIB/PSLIB), 231 real projects (2011–2025)
**Database**: `dslib_pmo` (PostgreSQL 18)
**Status**: Raw tables loaded, cleaning spec approved

---

## ARCHITECTURE (4-Layer)

| Schema | Purpose | Tables |
|--------|---------|--------|
| `raw` | Original CSV data, unchanged | `projects_master`, `baseline_schedule`, `resources`, `risk_analysis`, `tracking_evm` |
| `staging` | Extracted/parsed fields, original values preserved | `stg_projects_master`, `stg_baseline_schedule`, etc. |
| `clean` | Validated relational tables, FK integrity | `clean_projects_master`, `clean_baseline_schedule`, etc. |
| `analytics` | SQL views for Power BI / reporting | `v_project_portfolio`, `v_evm_metrics`, etc. |
| `audit` | Data-quality log | `audit_cleaning_log` |

---

## GOLDEN RULES (Non-Negotiable)

1. **Never delete or overwrite RAW records**
2. **Never replace missing with zero** unless zero is genuinely supported
3. **Never invent missing dates, budgets, or results**
4. **Every correction documented in `audit.audit_cleaning_log`**
5. **Preserve original columns before renaming/transforming**
6. **Exclude from analysis only when missing data makes it unreliable**

---

## PHASE 0 — COMPLETE (Raw Load Verified)

| Table | Raw Rows | Notes |
|-------|----------|-------|
| `raw.projects_master` | 243 | 231 projects + 12 summary rows + 1 formula row |
| `raw.baseline_schedule` | 25,647 | 229 projects |
| `raw.resources` | 808 | 106 projects |
| `raw.risk_analysis` | 25,626 | 229 projects |
| `raw.tracking_evm` | 1,564 | 117 projects |

---

## PHASE 1 — INVESTIGATE UNNAMED COLUMNS (Next)

Before cleaning, investigate:
- `baseline_schedule.column_15`, `column_16`, `column_17` (10,838 non-empty in col_17)
- `risk_analysis.column_19`–`column_25` (15,000+ non-empty)
- `resources` 9 overlong records
- `tracking_evm` ES, SV(t), EAC(t) date vs numeric mix

---

## PHASE 2 — CLEAN PROJECTS MASTER (Current Task)

### Input: `raw.projects_master` (243 rows)

### Output: `clean.clean_projects_master` (231 project rows)

### Transformations:

| Raw Column | Clean Column | Rule |
|------------|--------------|------|
| `code` | `project_code` | PK, NOT NULL |
| `project_name` | `project_name` | Keep |
| `submitted_by` | `submitted_by` | Keep |
| `sector` | `sector_raw` | Preserve original |
| | `sector_category` | Standardized: Construction/IT/Events/Engineering/Mobility/Education |
| | `sector_subtype` | e.g., Civil/Commercial/Residential/Institutional/Industrial |
| `keywords` | `keywords` | Keep |
| `baseline_schedule` | `has_baseline_schedule` | Boolean (Y/N/Partial → true/false/null) |
| `risk_analysis` | `has_risk_analysis` | Boolean |
| `project_control` | `has_project_control` | Boolean |
| `project` | `project_authenticity` | G→Green, Y→Yellow, O→Orange, ''→Unknown, formula→NULL + audit |
| `tracking` | `tracking_authenticity` | G→Green, Y→Yellow, O→Orange, N/A→Unknown, garbage→NULL + audit |
| `num_activities` | `num_activities` | INTEGER (NULLIF→CAST) |
| `pd_days` | `planned_duration_days` | INTEGER |
| `bac` | `budget_at_completion` | NUMERIC(18,2) |
| `resources` | `has_resources` | Boolean (Y/N → true/false) |
| `renewable` | `renewable_count` | INTEGER |
| `consumable` | `consumable_amount` | NUMERIC (decimals exist!) |
| `resource_conflict_in_schedule` | `resource_conflict_status` | Standardize: Feasible/Conflict/Unknown |
| `early_late` | `early_late_indicator` | Keep as text (numeric ratio) |
| `under_over_budget` | `under_over_budget_indicator` | Keep as text |
| `sp` | `serial_parallel_indicator` | NUMERIC(10,4) |
| `ad` | `activity_distribution` | NUMERIC(10,4) |
| `la` | `length_of_arcs` | NUMERIC(10,4) |
| `tf` | `topological_float` | NUMERIC(10,4) |
| `ri` | `regularity_indicator` | NUMERIC(10,4) |
| `regularity` | `network_regularity` | Standardize: Regular/Irregular/Unknown |
| `avg`..`skew_12` | `duration_sensitivity_*` | Keep original names, NUMERIC, "N/A"→NULL |
| `final`..`final_6` | `evm_performance_*` | Keep original names, NUMERIC, "N/A"→NULL |
| `duration` | `actual_duration` | Parse to days (INTEGER) |
| `cost` | `actual_cost` | NUMERIC(18,2) |
| `column_85`–`column_88` | — | DROP (all empty) |

### Row Filtering:
- **Keep**: 231 rows where `code` IS NOT NULL AND `code` != '' AND `code` NOT LIKE 'ANTAL.ALS%'
- **Separate to staging**: 12 summary rows (empty code) → `staging.projects_master_summaries`
- **Audit log**: Formula row (C2019-22) — keep project, set `project_authenticity`=NULL, log original value

---

## PHASE 3 — CLEAN BASELINE SCHEDULE

### Key Decisions (Per Review):
- **Do NOT drop columns 15-17** — contain data (40, 4,889, 10,838 non-empty)
- **Do NOT drop columns beyond 18** — records have values beyond header
- **Baseline Start missing**: 1,208 — record separately from Baseline End missing: 5,294
- **Duration**: Parse "1d", "5d", "1h", "4h" → INTERVAL or working_days
- **Costs**: Empty→NULL, "0"→0, CAST NUMERIC
- **Resource demand**: Parse "Handlanger[2.00 #20]" → extract name, quantity, ID

---

## PHASE 4 — CLEAN TRACKING EVM

| Field | Type | Notes |
|-------|------|-------|
| PV, EV, AC | NUMERIC | |
| SV, CV | NUMERIC | |
| SPI, CPI, p-factor | NUMERIC | SPI=1 when PV=EV (valid), CPI=1 when EV=AC (valid) |
| ES | Investigate | Mixed date/numeric |
| SV(t) | TEXT/INTERVAL | Values like "-4d" |
| EAC(t) variants | TIMESTAMP | Date forecasts — NOT NUMERIC |
| EAC cost variants | NUMERIC | |
| Duplicate columns (spit, cpi, spi, etc.) | — | Keep primary only |

---

## PHASE 5 — CLEAN RISK ANALYSIS

- **Do NOT drop columns 19-25** — contain optimistic/most_probable/pessimistic triples (80/100/120 pattern)
- **Columns 8-18**: Investigate before dropping
- **Values**: Preserve as NUMERIC until meaning verified (likely % multipliers)

---

## PHASE 6 — CLEAN RESOURCES

| Field | Type | Notes |
|-------|------|-------|
| `type` | Standardize | Renewable/Consumable/Unknown |
| `availability` | Preserve raw + parse | Keep `availability_raw`, add `capacity_qty` (NUMERIC), `capacity_unit` (people/machines) |
| `cost_use`, `cost_unit`, `total_cost` | NUMERIC | |
| `consumable` | NUMERIC | Decimals exist (0.1, 0.4025) — NOT INTEGER |
| 9 overlong records | Investigate | Extra values beyond header |

---

## VALIDATION CHECKLIST (Per Phase)

- [ ] Row count matches expected (minus excluded)
- [ ] PK NOT NULL, unique
- [ ] FK integrity: all child `project_code` exist in `clean_projects_master`
- [ ] Numeric columns in expected ranges
- [ ] Categorical values standardized
- [ ] Audit log entries for every transformation
- [ ] Sample 10 rows manually verified

---

## NEXT ACTION

**Create `clean.clean_projects_master` view** implementing Phase 2 transformations above.

Then validate, then move to Phase 3.