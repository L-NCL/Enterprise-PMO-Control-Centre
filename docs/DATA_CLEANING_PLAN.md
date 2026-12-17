# DSLIB Data Cleaning Plan

## Overview
All 5 tables loaded successfully (243 + 25,647 + 808 + 25,626 + 1,564 rows). All columns are currently TEXT type. This plan identifies issues and provides a phased cleaning approach.

---

## Table 1: projects_master (243 rows, 88 cols)

### Critical Issues (Must Fix)

| Column | Issue | Fix |
|--------|-------|-----|
| `sector` | Inconsistent casing: "Construction (Civil)" vs "Construction (civil)", "Event management" vs "Event Management", "Construction (Industrial)" vs "Construction (industrial)" | Standardize to Title Case; create `sector_category` (Construction/IT/Events/Engineering/Mobility/Education) and `sector_subtype` |
| `project` (authenticity) | Mixed case: G/Y/O + empty (102) + 1 formula garbage row | Map: G→Green, Y→Yellow, O→Orange, empty→Unknown; drop garbage row |
| `tracking` | 17 distinct values including garbage (JA, StDev, CountEmpty, etc.) | Keep only G/Y/O/N/A/empty; map others→Unknown |
| `resource_conflict_in_schedule` | "N/A" (124), empty (12), "Resource Feasible" (74), "Resource Conflict" (33) | Standardize: Feasible/Conflict/Unknown |
| `regularity` | Case inconsistency: "regular"/"Regular" (73), "irregular"/"Irregular" (75), "N/A" (75), empty (20) | Standardize: Regular/Irregular/Unknown |
| `num_activities`, `pd_days`, `bac` | Stored as TEXT, should be numeric | CAST to INTEGER/BIGINT/NUMERIC |
| `renewable`, `consumable` | TEXT, should be INTEGER | CAST |
| `sp`, `ad`, `la`, `tf`, `ri` | Sensitivity indices as TEXT | CAST to NUMERIC(10,4) |
| All `avg_*`, `std_dev_*`, `skew_*`, `final_*` | Many "N/A" strings, should be NULL + numeric | Replace "N/A"→NULL, CAST to NUMERIC |
| `duration`, `cost` | TEXT, mixed formats | Parse duration to days (INTEGER); cost to NUMERIC |
| `column_85-88` | All empty | DROP |

### Garbage Row
Row with `project` = `ANTAL.ALS('[Analysis sheet...` — DELETE

---

## Table 2: baseline_schedule (25,647 rows, 200+ cols)

### Critical Issues

| Column | Issue | Fix |
|--------|-------|-----|
| `baseline_start`, `baseline_end` | ISO format with T (e.g., "2011-01-10T08:00:00"), 1,208 empty | CAST to TIMESTAMP; empty→NULL |
| `duration` | Mixed: "1d", "5d", "1h", "4h", "0", empty (1,216), "15d" | Parse to INTERVAL or INTEGER (working days/hours) |
| `resource_cost`, `fixed_cost`, `cost_hour`, `variable_cost`, `total_cost` | TEXT, many "0" and empty (5,431) | Replace empty→NULL, "0"→0, CAST to NUMERIC |
| `resource_demand` | Format like "Handlanger[2.00 #20]" — needs parsing | Extract resource name, quantity, ID |
| `predecessors`, `successors` | Empty for many, format like "1FS", "FS2" | Keep as TEXT, document format |
| `column_15` through `column_200+` | Almost all empty | DROP columns > 14 |

### Notes
- 229 unique projects (vs 243 in master) — some projects lack schedule data
- WBS column present — useful for hierarchy

---

## Table 3: resources (808 rows, 20 cols)

### Critical Issues

| Column | Issue | Fix |
|--------|-------|-----|
| `type` | "Renewable" (785), "Consumable" (3), "renewable" (3), empty (17) | Standardize: Renewable/Consumable/Unknown |
| `availability` | Messy: "1", "2", "6 people", "7 people", "1 mach", "4 #4", "1 #persons", empty (60) | Parse to numeric capacity + unit (people/machines) |
| `cost_use`, `cost_unit`, `total_cost` | TEXT, should be NUMERIC | CAST; empty→NULL |
| `column_10-20` | Mostly empty | DROP |

### Notes
- 106 unique projects have resources (vs 229 with schedules)

---

## Table 4: risk_analysis (25,626 rows, 30 cols)

### Critical Issues

| Column | Issue | Fix |
|--------|-------|-----|
| `optimistic`, `most_probable`, `pessimistic` | Percentages as TEXT (80, 100, 120), some decimals (33.33), 4,700+ empty | CAST to NUMERIC; empty→NULL |
| `column_8-30` | Mostly empty | DROP |

### Notes
- Values appear to be % variations (80% = -20%, 100% = baseline, 120% = +20%)
- 229 unique projects (matches baseline_schedule)

---

## Table 5: tracking_evm (1,564 rows, 43 cols)

### Critical Issues

| Column | Issue | Fix |
|--------|-------|-----|
| `start_tracking_period`, `status_date` | TEXT, should be DATE/TIMESTAMP | CAST |
| All EVM metrics (`planned_value_pv`, `earned_value_ev`, `actual_cost_ac`, `earned_schedule_es`, `schedule_variance_sv`, `schedule_performance_index_spi`, `cost_variance_cv`, `cost_performance_index_cpi`, `schedule_variance_svt`, `schedule_performance_index_spit`, `p_factor`, all `eac_*`) | TEXT, 50 empty for PV, many "1" for SPI/CPI | Replace empty→NULL, CAST to NUMERIC |
| `spit`, `cpi`, `spi`, `p_factor_1`, `svt`, `cpi_1`, `cpi_threshold`, `spit_1`, `spit_threshold` | Duplicate/derived columns | Keep primary metrics only |
| `column_42-43` | Empty | DROP |

### Notes
- Only 117 unique projects have tracking data (sparse)
- Many SPI/CPI = 1 (likely baseline/default values)

---

## Phased Cleaning Approach

### Phase 1: Create Clean Views (Non-Destructive)
Create `clean_*` views that cast/clean on the fly. Keep raw tables untouched.

```sql
-- Example: clean_projects_master
CREATE VIEW clean_projects_master AS
SELECT
  code,
  project_name,
  submitted_by,
  CASE 
    WHEN sector ILIKE 'construction (civil)' THEN 'Construction (Civil)'
    WHEN sector ILIKE 'construction (commercial building)' THEN 'Construction (Commercial)'
    WHEN sector ILIKE 'construction (residential building)' THEN 'Construction (Residential)'
    WHEN sector ILIKE 'construction (institutional building)' THEN 'Construction (Institutional)'
    WHEN sector ILIKE 'construction (industrial)' THEN 'Construction (Industrial)'
    WHEN sector ILIKE 'event management' THEN 'Event Management'
    WHEN sector ILIKE 'it' THEN 'IT'
    WHEN sector ILIKE 'engineering' THEN 'Engineering'
    WHEN sector ILIKE 'mobility' THEN 'Mobility'
    WHEN sector ILIKE 'education' THEN 'Education'
    ELSE sector
  END AS sector_clean,
  -- ... other transformations
  NULLIF(num_activities, '')::INTEGER AS num_activities,
  NULLIF(pd_days, '')::INTEGER AS pd_days,
  NULLIF(bac, '')::NUMERIC(18,2) AS bac,
  -- ...
FROM projects_master
WHERE project NOT LIKE 'ANTAL.ALS%';  -- drop garbage row
```

### Phase 2: Materialized Tables (For Performance)
Once views validated, create materialized tables for Power BI:

```sql
CREATE TABLE projects_master_clean AS SELECT * FROM clean_projects_master;
CREATE INDEX idx_pm_sector ON projects_master_clean(sector_clean);
CREATE INDEX idx_pm_code ON projects_master_clean(code);
```

### Phase 3: Validation Queries
Run after each phase:
- Row counts match (minus dropped garbage)
- No NULLs in required PK/FK columns
- Numeric columns have expected ranges
- Sector/category values consistent
- FK integrity: all `project_code` in child tables exist in `projects_master_clean`

---

## Recommended Power BI Queries

Use the clean views directly in Power BI (DirectQuery) or materialized tables (Import).

### Key Relationships
```
projects_master_clean (PK: code)
    ├── baseline_schedule_clean (FK: project_code)
    ├── resources_clean (FK: project_code)
    ├── risk_analysis_clean (FK: project_code)
    └── tracking_evm_clean (FK: project_code)
```

---

## Priority Order

1. **projects_master** — foundation for all joins
2. **baseline_schedule** — largest table, core schedule data
3. **tracking_evm** — high-value EVM metrics
4. **risk_analysis** — risk percentages
5. **resources** — resource capacity

---

## Next Steps

1. Review this plan
2. Approve Phase 1 (create clean views)
3. Test views with sample queries
4. Create materialized tables
5. Connect Power BI