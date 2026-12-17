# Complete SQL Formulas & Transformations Reference

**Enterprise PMO Control Centre — DSLIB/PSLIB v3.4 (231 projects)**

---

## Data Flow Overview

```
CSV Files (5) 
    → load_all_csv.py 
    → PostgreSQL RAW tables (public.*)
    → Phase 1-7: CLEAN views (clean.*)
    → Phase 8: ANALYTICAL views (analytics.*)
```

**RAW tables are never modified.** All transformations happen in views.

---

## Phase 1: Raw Load (`load_all_csv.py`)

```python
# Reads 5 CSV files, pads short rows with empty strings, 
# names overflow columns column_N, loads to public.* tables
# All columns TEXT, empty string = missing
```

---

## Phase 2: Projects Master (`sql/02_clean_projects_master.sql`)

### Key Columns Extracted
```sql
-- Project code from combined "Cxxxx-xx Name" field
regexp_replace(project_code_raw, '^([C][0-9]{4}-[0-9]+).*', '\1') AS project_code

-- Project name
substring(project_code_raw FROM '^C[0-9]{4}-[0-9]+\s+(.+)$') AS project_name

-- Sector fields
sector_raw → sector_category, sector_subtype

-- Authenticity (NOT project health RAG!)
project, tracking → project_authenticity, tracking_authenticity  -- G/Y/O
```

### Numeric Parsing (Phase 7 Repair)
```sql
-- Safe currency parser
clean.parse_currency(text) RETURNS RECORD (value numeric, status text)
-- status: parsed/missing_blank/missing_dash/missing_na/ambiguous/unparseable
-- Strips € $ £ ¥, handles comma/point decimals, thousands separators
-- "1.234" (3 digits after single dot) = ambiguous → NULL

-- Applied to BAC and Cost
CROSS JOIN LATERAL clean.parse_currency(r.bac) pb
CROSS JOIN LATERAL clean.parse_currency(r.cost) pc
pb.value::NUMERIC(18,2) AS budget_at_completion
pc.value::NUMERIC(18,2) AS actual_cost

-- Preserved raw
r.bac AS bac_raw, r.cost AS cost_raw
pb.status AS bac_parse_status, pc.status AS cost_parse_status
```

### Network/Risk/EVM Metrics (widened to NUMERIC(18,4) in Phase 7)
```sql
-- Duration sensitivity (0-18)
clean.parse_numeric(col) AS duration_sensitivity_avg_N
clean.parse_numeric(col) AS duration_sensitivity_std_N
clean.parse_numeric(col) AS duration_sensitivity_skew_N

-- EVM performance (0-18)
clean.parse_numeric(col) AS evm_performance_avg_N
clean.parse_numeric(col) AS evm_performance_std_N
clean.parse_numeric(col) AS evm_performance_final_N
```

### Flags
```sql
missing_bac, missing_cost, missing_sector, has_baseline_schedule, 
has_risk_analysis, has_project_control, has_resources
```

---

## Phase 3: Baseline Schedule (`sql/03_clean_baseline_schedule.sql`)

### Project Code Extraction
```sql
regexp_replace(project_code_raw, '^([C][0-9]{4}-[0-9]+).*', '\1') AS project_code
```

### Dates (Phase 7 Repair — weekday parser)
```sql
-- ISO dates OR "Mon 22/08/16" → 2016-08-22
clean.parse_baseline_date(text) RETURNS timestamptz
-- 24 weekday dates parsed, 7 unparseable numeric flagged
```

### Durations
```sql
NULLIF(duration_raw, '') AS duration_raw
CASE 
    WHEN duration_raw ~ '^\d+$' THEN duration_raw::numeric
    WHEN duration_raw ~ '^\d+\.\d+$' THEN duration_raw::numeric
    ELSE NULL
END AS duration_days
```

### Costs (Phase 7 Repair — safe numeric)
```sql
clean.parse_numeric(col) AS resource_cost, fixed_cost, cost_hour, variable_cost, total_cost
-- With parse_status: parsed/non_numeric_text/missing
```

### Overflow Columns
```sql
column_16, column_17 → clean.parse_numeric() with parse_status
-- 15 + 22 annotations flagged as non_numeric_text
```

### Activity Classification
```sql
activity_id = 0           → project summary row (225 rows)
activity_id IS NULL       → unidentified (24 rows, C2018-08, C2025-02, C2025-15, C2025-16)
activity_id > 0           → regular activity (25,398 rows)
```

### Duplicate Detection
```sql
C2023-12 activity_id 89 → 2 rows (duplicate pair)
```

---

## Phase 4: Tracking EVM (`sql/04_clean_tracking_evm.sql`)

### Record Classification
```sql
tracking_label = 'Tracking Period'     → 1,477 rows
tracking_label = 'Actual Schedule'     → 37 rows
tracking_label = '' (blank)            → 50 rows
is_incomplete_record                   → 50 rows
```

### Date Parsing
```sql
start_tracking_period, status_date, earned_schedule_es
-- ES: 1,514 timestamps + 30 numeric + 20 "#NUM!" parsed
```

### EAC(t) Variants (NOT numeric — kept as timestamptz)
```sql
eac_pf_1, eac_pf_cpi, eac_pf_spi, eac_pf_scit, eac_pf_spit, 
eac_pf_08_cpi_02_spi, eac_pf_08_cpi_02_spit
eact_ed_pf_1, eact_ed_pf_spi, eact_ed_pf_spi_1
eact_es_pf_1, eact_es_pf_scit, eact_es_pf_spit
eact_pv_pf_1, eact_pv_pf_sci, eact_pv_pf_spi
```

### Formula Validation
```sql
sv_formula_ok      : sv = ev - pv
spi_formula_ok     : spi = ev / NULLIF(pv, 0)
cv_formula_ok      : cv = ev - ac
cpi_formula_ok     : cpi = ev / NULLIF(ac, 0)
svt_formula_ok     : svt match check
cpi_1              : 46 differences from cpi (documented)
```

### Date Consistency Flags
```sql
start_after_status : start_tracking_period > status_date  (194)
es_after_status    : earned_schedule_es > status_date      (273)
eact_before_status : eac_t_date < status_date              (273)
```

### Duplicate Detection
```sql
C2019-08 Blank Label → 2 groups (20 copies + 2 copies = 22 duplicate copies)
duplicate_group_size, duplicate_rank, is_duplicate_copy
```

---

## Phase 5: Risk Analysis (`sql/05_clean_risk_analysis.sql`)

### Duration Parsing
```sql
-- Text durations: "4d", "1w 1d" → hours (1w=5d=40h, 1d=8h)
clean.parse_duration_hours(text) RETURNS numeric
```

### Percentage Block (RIGHTMOST 3 non-empty columns among col_19-25, col_27-30)
```sql
-- NOT fixed columns! Rightmost 3 non-empty per project
pct_block_optimistic, pct_block_most_probable, pct_block_pessimistic
pct_block_present, pct_block_tail_value_count, pct_block_status
```

### Named Estimates (duration profile parameters, NOT probabilities)
```sql
optimistic_value, most_probable_value, pessimistic_value
-- For standard profiles & manual-relative: percentages (80/100/120 = 0.8x/1.0x/1.2x)
-- For manual-absolute: absolute hours
named_value_unit: 'percentage' / 'hours'
```

### Scenario Durations (Phase 8 — calculated only when validated)
```sql
CASE 
    WHEN optimistic_pct IS NOT NULL AND baseline_duration_days IS NOT NULL
    THEN baseline_duration_days * (optimistic_pct / 100.0)
END AS optimistic_duration_days
-- Same for most_probable, pessimistic
```

### Risk Model Classification
```sql
CASE
    WHEN pct_block_present AND pct_block_tail_value_count >= 3 AND pct_block_status = 'exact'
    THEN 'standard_profile'          -- 0 rows (none exact)
    WHEN has_absolute_hours_block
    THEN 'manual_absolute'           -- 321 rows (C2023-03, C2025-10, C2025-16, C2025-26, C2016-39)
    WHEN optimistic_pct IS NOT NULL AND most_probable_pct IS NOT NULL AND pessimistic_pct IS NOT NULL
    THEN 'manual_relative'           -- 20,657 rows (80/100/120 pattern)
    WHEN optimistic_value IS NOT NULL AND most_probable_value IS NOT NULL AND pessimistic_value IS NOT NULL
    THEN 'default_estimates'         -- 4 rows
    ELSE 'unclassified'              -- 4,419 rows
END AS risk_model_classification
```

### Reconciliation
```sql
activity_exists_in_baseline (25,401 matched, 3 unmatched)
duration_matches_baseline, duration_ratio_vs_baseline
C2023-01 id 100, C2023-11 'Siemens', C2025-04 id 1 → unmatched
```

### Duplicates
```sql
C2023-12 id 89, C2023-13 id 244 → 2 duplicate pairs (4 rows, 2 copies)
is_duplicate, is_duplicate_copy
```

---

## Phase 6: Resources (`sql/06_clean_resources.sql`)

### Availability Parser (Conservative)
```sql
clean.classify_availability(text) RETURNS (class, capacity, unit, percent)

-- Order:
1. blank → missing
2. plain number (^\d+(\.\d+)?$) → numeric_capacity / unit='unspecified'
3. people keywords (people|persons|person|mensen|arbeiders|men|workers) → people_capacity / unit='people'
4. machine keywords (mach|cranes|crane|lifts|lift|telehandler|polemachine|kranen|assembly|x-crane|pump) → machine_capacity / unit='machines'
5. N P% pattern → percentage_capacity / capacity=N / percent=P / unit='percent'
6. else → unclassified_text / capacity=NULL
```

### Financial (safe numeric)
```sql
clean.parse_numeric(cost_use)   AS cost_use_value    -- 736 zeros, 60 NULL, 12 non-zero
clean.parse_numeric(cost_unit)  AS cost_unit_value   -- 72 zeros, 63 NULL
clean.parse_numeric(total_cost) AS total_cost_value  -- 104 zeros, 275 NULL, 429 positive
-- Genuine zeros preserved, missing = NULL
```

### Type Standardization
```sql
CASE 
    WHEN type ILIKE 'renewable'  THEN 'Renewable'
    WHEN type ILIKE 'consumable' THEN 'Consumable'
    ELSE NULL
END AS resource_type
-- Renewable 788, Consumable 3, NULL 17
```

### C2016-42 Overflow (9 rows, 20 fields)
```sql
column_10 = project cost grand total (157,316) — only on first row
column_20 = cost_share_pct = total_cost / 157316 * 100
-- 8 rows reconcile exactly (1e-6 tolerance)
cost_share_pct, project_cost_grand_total, cost_share_matches_total
```

### Assignment Parsing (`clean.clean_resource_activity_assignments`)
```sql
-- Semicolon-separated: "1[0.50 Engineer];2[1.00 Welder]"
regexp_split_to_table(assigned_to, ';') → segments

-- Patterns:
1. ^(\d+)$                                    → bare_id (2,893 segments, 410 resources) — qty NULL
2. ^(\d+)\[([0-9.]+)\s+([^\]]+)\]$           → id_quantity_name (2,395 segments, 166 resources)
3. ^(\d+)\[([0-9.]+)([A-Za-z])\s+([^\]]+)\]$ → id_quantity_unit_name (38 segments, C2012-04, F marker)
4. else                                      → malformed (0)

-- All 5,326 activity IDs matched to clean_baseline_schedule
```

---

## Phase 7: Integrated Validation

### Key Checks (All PASSED)
```sql
-- Row count preservation
public.projects_master      243  vs clean 231  (12 summaries → staging)
public.baseline_schedule    25647 vs clean 25647
public.risk_analysis        25626 vs clean 25626
public.resources            808   vs clean 808
public.tracking_evm         1564  vs clean 1564

-- Checksums match (except master/baseline — column restructuring)
risk_analysis:  5e3b02b7d903468ab94801f6034903d6 ✓
resources:      c0983aa5c76c0d8c85715021f21ae00a ✓
tracking_evm:   834a019c64352a4ee688a368a924018a ✓

-- Zero unmatched project codes
-- Zero duplicate (project, activity_id) in baseline
-- Zero duplicate (project, resource_id) in resources
-- Zero EVM formula failures
-- All 5,326 assignments matched to baseline
```

---

## Phase 8: Analytical Views

### 1. vw_project_portfolio (231 rows, 1/project)
```sql
-- Pre-aggregated CTEs per dataset → LEFT JOIN to master
-- No fan-out joins
num_activities, num_resources, num_assignments, num_risk_records, num_tracking_periods
has_baseline_schedule, has_risk_analysis, has_resources, has_assignments, has_evm
has_all_five_datasets (33 projects)
```

### 2. vw_schedule_performance (25,398 rows, 1/activity)
```sql
WHERE activity_id > 0  -- Excludes 225 summaries, 24 nulls
dependency_status: isolated/no_predecessors/no_successors/connected
All date/cost parse status flags preserved
```

### 3. vw_evm_performance (1,564 rows, 1/snapshot)
```sql
-- Calculated with NULLIF
cpi_calculated = ev / NULLIF(ac, 0)
spi_calculated = ev / NULLIF(pv, 0)
cv_calculated  = ev - ac
sv_calculated  = ev - pv
cpi_spi_product = cpi_calculated * spi_calculated

evm_quality_flag: clean/incomplete/duplicate/date_inconsistency/formula_mismatch
```

### 4. vw_latest_project_status (117 rows, 1/project)
```sql
ROW_NUMBER() OVER (PARTITION BY project_code
    ORDER BY 
        CASE record_type WHEN 'Tracking Period' THEN 1 
                         WHEN 'Actual Schedule' THEN 2 
                         WHEN 'Blank Label' THEN 3 ELSE 4 END,
        status_date DESC NULLS LAST,
        tracking_label
) = 1
-- All 117 are Tracking Period (tie-breaking works)
```

### 5. vw_risk_performance (25,401 rows, 1/risk activity)
```sql
WHERE activity_id > 0 AND NOT is_project_summary  -- Excludes 224 summaries

risk_model_classification: standard_profile/manual_absolute/manual_relative/default_estimates/unclassified
reconciliation_status: reconciled/duration_mismatch/multiple_baseline_matches/unmatched_baseline

optimistic_duration_days = baseline_duration_days * optimistic_pct / 100.0
```

### 6. vw_resource_performance (807 rows, 1/resource)
```sql
WHERE NOT is_blank_summary_row  -- Excludes C2016-42 blank row

availability_status: missing/unclassified/numeric_capacity/people_capacity/machine_capacity/percentage_capacity
cost_status: all_missing/has_total_cost/has_rates_only/no_cost_data
assignment_status: has_assignments/no_assignment_text/empty_assignments
```

### 7. vw_project_health (231 rows, 1/project)
```sql
-- Schedule RAG (ILLUSTRATIVE)
CASE 
    WHEN spi_calculated IS NULL THEN NULL
    WHEN spi_calculated >= 0.95 THEN 'green'
    WHEN spi_calculated >= 0.90 THEN 'yellow'
    ELSE 'red'
END AS schedule_rag_illustrative

-- Cost RAG (ILLUSTRATIVE)
CASE 
    WHEN cpi_calculated IS NULL THEN NULL
    WHEN cpi_calculated >= 0.95 THEN 'green'
    WHEN cpi_calculated >= 0.90 THEN 'yellow'
    ELSE 'red'
END AS cost_rag_illustrative

-- Overall (only when EVM exists)
CASE 
    WHEN total_evm_snapshots = 0 THEN 'not_rated'
    WHEN schedule='green' AND cost='green' THEN 'green'
    WHEN schedule='red' OR cost='red' THEN 'red'
    ELSE 'yellow'
END AS overall_rag_illustrative

-- Authenticity SEPARATE from health
project_authenticity (G/Y/O) = data provenance, NOT delivery performance
```

### 8. vw_financial_controls (231 rows, 1/project)
```sql
-- Flags at different grains (NOT additive)
baseline_vs_bac_flag:     baseline_exceeds_bac / baseline_equals_bac / baseline_below_bac / no_baseline_cost / no_bac
resource_vs_bac_flag:     resource_exceeds_bac / resource_equals_bac / resource_below_bac / no_resource_cost / no_bac
evm_ac_vs_bac_flag:       evm_ac_exceeds_bac / evm_ac_equals_bac / evm_ac_below_bac / no_evm_ac / no_bac

-- Ratios for investigation
baseline_to_bac_ratio = baseline_activity_cost_sum / bac
resource_to_bac_ratio = resource_total_cost / bac
evm_ac_to_bac_ratio   = latest_ac / bac

financial_note: 'Grains differ — not additive, investigate'
```

---

## Star Schema for Power BI

### Dimensions
| Table | Grain | PK | Source |
|-------|-------|----|--------|
| DimProject | 1/project (231) | project_code | vw_project_portfolio |
| DimDate | 1/date | date_key | Generated from EVM status_date + baseline dates |
| DimActivity | 1/activity (25,398) | (project_code, activity_id) | vw_schedule_performance |
| DimResource | 1/resource (807) | (project_code, resource_id) | vw_resource_performance |

### Facts
| Table | Grain | PK | FKs | Source |
|-------|-------|----|-----|--------|
| FactSchedule | 1/activity | (project_code, activity_id) | DimProject, DimActivity, DimDate | vw_schedule_performance |
| FactEVM | 1/snapshot | (project_code, status_date, tracking_label) | DimProject, DimDate | vw_evm_performance |
| FactRisk | 1/risk activity | (project_code, activity_id) | DimProject, DimActivity | vw_risk_performance |
| FactResourceAssignment | 1/segment | (project_code, resource_id, segment_ordinal) | DimProject, DimResource, DimActivity | clean_resource_activity_assignments |

### Relationships
```
DimProject (1) ──────< (M) FactSchedule
DimProject (1) ──────< (M) FactEVM
DimProject (1) ──────< (M) FactRisk
DimProject (1) ──────< (M) FactResourceAssignment
DimActivity (1) ──────< (M) FactSchedule
DimActivity (1) ──────< (M) FactRisk
DimResource (1) ──────< (M) FactResourceAssignment
DimDate (1) ─────────< (M) FactEVM (status_date)
DimDate (1) ─────────< (M) FactSchedule (baseline_start/end)
```

---

## Key Principles Enforced

| Principle | Implementation |
|-----------|----------------|
| No invented values | NULL preserved, never zero-filled |
| No fan-out joins | Pre-aggregated CTEs in portfolio view |
| No cost reconciliation | Financial measures flagged, not added |
| 80/100/120 = multipliers | 0.8×, 1.0×, 1.2× duration — NOT probabilities |
| Illustrative RAG only | SPI/CPI ≥0.95/0.90 thresholds documented, configurable |
| No EVM = not_rated | Not zero performance |
| Idempotent scripts | All audit/validation scripts safe to rerun |
| RAW never modified | Only views created |

---

## Audit Schema
```sql
audit.audit_cleaning_log (
    table_name, source_column, target_column, project_code,
    original_value, cleaned_value, rule_applied, severity  -- INFO/WARNING/ERROR
)
-- 69,000+ entries across all phases
-- Phase 8 added 62,000+
```

---

## Files Inventory

| Phase | Files |
|-------|-------|
| 1 | `load_all_csv.py` |
| 2 | `sql/02_clean_projects_master.sql`, `sql/07_numeric_parsers.sql`, `sql/07_repair_projects_master_numeric.sql` |
| 3 | `sql/03_clean_baseline_schedule.sql`, `sql/07_repair_baseline_numeric.sql` |
| 4 | `sql/04_clean_tracking_evm.sql` |
| 5 | `sql/05_clean_risk_analysis.sql` |
| 6 | `sql/06_clean_resources.sql`, `sql/06_clean_resources_audit.sql`, `sql/06_validate_resources.sql` |
| 7 | `sql/07_integrated_validation.sql`, `sql/07_integrated_validation_audit.sql`, `sql/07_validate_integrated_database.sql`, `sql/07_recreate_master_widened.sql` |
| 8 | `sql/08_schema.sql`, `sql/08_project_portfolio_analytics.sql`, `sql/08_schedule_analytics.sql`, `sql/08_evm_analytics.sql`, `sql/08_risk_analytics.sql`, `sql/08_resource_analytics.sql`, `sql/08_project_health_analytics.sql`, `sql/08_financial_controls.sql`, `sql/08_validate_analytics.sql`, `sql/08_analytics_audit.sql` |

---

*End of SQL Formulas Reference*