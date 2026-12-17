# Enterprise PMO Control Centre — Phase 7 Data Dictionary

**Generated:** 2026-12-15  
**Database:** `dslib_pmo` (PostgreSQL 18)  
**Source:** DSLIB/PSLIB v3.4 (Ghent University, 231 projects, 2011–2025)  
**Architecture:** 4-layer — RAW (`public.*`) → STAGING → CLEAN (`clean.*` views) → ANALYTICS, plus AUDIT schema

---

## 1. RAW Layer (Unmodified Source)

| Table | Rows | Columns | Description |
|-------|------|---------|-------------|
| `public.projects_master` | 243 | 88 | Project master data including 12 summary statistic rows |
| `public.baseline_schedule` | 25,647 | 27 | Baseline schedule activities |
| `public.risk_analysis` | 25,626 | 30 | Risk analysis with duration estimates |
| `public.resources` | 808 | 20 | Project resources (9 declared + 11 overflow for C2016-42) |
| `public.tracking_evm` | 1,564 | 48 | EVM tracking snapshots |

**Note:** All RAW columns are `TEXT`. Empty strings = missing. Never modified.

---

## 2. CLEAN Layer (Views)

### 2.1 `clean.clean_projects_master` (231 rows, 86 columns)
**Grain:** 1 row per project  
**PK:** `project_code` (e.g., `C2023-07`)

| Column | Type | Description |
|--------|------|-------------|
| `project_code` | text | Extracted code `Cxxxx-xx` |
| `project_name` | text | Full project name |
| `project_name_from_code` | text | Name parsed from combined raw string |
| `project_exists_in_master` | boolean | Always true |
| `budget_at_completion` | numeric(18,2) | BAC from raw `bac` (currency parsed) |
| `bac_raw` | text | Original BAC string |
| `bac_parse_status` | text | `parsed` / `missing_dash` / `missing_na` |
| `actual_cost` | numeric(18,2) | Actual cost from raw `cost` (currency parsed) |
| `cost_raw` | text | Original cost string |
| `cost_parse_status` | text | `parsed` / `missing_na` |
| `project_authenticity` | text | Renamed from `project` (G/Y/O = data authenticity) |
| `tracking_authenticity` | text | Renamed from `tracking` |
| `num_activities` | integer | Activity count |
| `has_baseline_schedule` | boolean | Flag |
| `has_risk_analysis` | boolean | Flag |
| `has_project_control` | boolean | Flag |
| `has_resources` | boolean | Flag |
| `renewable_count` | numeric | Count of renewable resources |
| `consumable_amount` | numeric(18,4) | Sum of consumable quantities |
| `regularity_indicator` | numeric(18,4) | Network topology metric |
| *60+ network/risk/EVM profile metrics* | numeric(18,4) | SP, AD, LA, TF, RI, avg/std/skew/final variants (widened to 18,4) |
| `actual_duration_text` | text | Raw duration string |

---

### 2.2 `clean.clean_baseline_schedule` (25,647 rows, 54 columns)
**Grain:** 1 row per activity (+ 225 project summaries `activity_id=0`, 24 null `activity_id`, 1 dup pair C2023-12 id 89)  
**PK:** `(project_code, activity_id)` for `activity_id > 0`

| Column | Type | Description |
|--------|------|-------------|
| `project_code_raw` | text | Raw combined project code/name |
| `project_code` | text | Extracted `Cxxxx-xx` |
| `project_exists_in_master` | boolean | FK check |
| `activity_id_raw` | text | Raw activity ID |
| `activity_id` | integer | Parsed activity ID (NULL for summaries/nulls) |
| `activity_name` | text | Activity name |
| `wbs_code` | text | WBS code |
| `predecessors` / `successors` | text | Network links |
| `baseline_start` / `baseline_end` | timestamptz | ISO + weekday DD/MM/YY parsed |
| `baseline_start_raw` / `baseline_end_raw` | text | Original strings |
| `baseline_start_parse_status` / `baseline_end_parse_status` | text | `parsed` / `unparseable_numeric` / `missing` |
| `duration_raw` | text | Raw duration |
| `duration_days` | numeric | Duration in days |
| `duration_unit` | text | Unit |
| `resource_demand_raw` | text | Raw demand |
| `resource_demand_parsed` | numeric | Parsed demand |
| `resource_cost` / `fixed_cost` / `cost_hour` / `variable_cost` / `total_cost` | numeric(18,6) | Cost fields (parsed, 0 invalid) |
| `*_raw` / `*_parse_status` | text | Original + parse status (`parsed`/`non_numeric_text`/`missing`) |
| `col_15_raw`, `column_15`, `col_16_raw`, `column_16`, `col_17_raw`, `column_17` | text | Overflow columns |
| `column_16` / `column_17` | numeric(18,6) | Parsed with `column_16_parse_status`, `column_17_parse_status` |
| `column_19`–`column_22` | text | Further overflow |
| `activity_notes` | text | Notes |
| `row_hash` | text | MD5 for checksum |

**Exceptions:** 225 rows with `activity_id=0` (project summaries), 24 rows with `activity_id IS NULL` (C2018-08, C2025-02, C2025-15, C2025-16), 1 duplicate pair (C2023-12 id 89).

---

### 2.3 `clean.clean_risk_analysis` (25,626 rows, 92 columns)
**Grain:** 1 row per activity (+ 224 project summaries `is_project_summary=t`, 3 unmatched activities, 2 dup pairs)  
**PK:** `(project_code, activity_id)` for `activity_id > 0` AND `NOT is_project_summary` AND `activity_exists_in_baseline`

| Column | Type | Description |
|--------|------|-------------|
| `project_code_raw`, `project_code` | text | Extracted code |
| `project_exists_in_master` | boolean | FK check |
| `activity_id_raw`, `activity_id` | text/integer | Parsed ID |
| `activity_name` | text | Activity name |
| `duration_hours` | numeric | Parsed duration (1w=5d=40h, 1d=8h) |
| `duration_parse_status` | text | `parsed`/`text_duration`/`missing` |
| `optimistic`, `most_probable`, `pessimistic` | text | Raw named estimates |
| `optimistic_value` / `most_probable_value` / `pessimistic_value` | numeric | Parsed named values |
| `named_value_unit` | text | `percentage` / `absolute_hours` |
| `optimistic_hours` / `most_probable_hours` / `pessimistic_hours` | numeric | Absolute hours for `manual - absolute` |
| `optimistic_pct` / `most_probable_pct` / `pessimistic_pct` | numeric | Percentage block (rightmost 3 non-empty columns) |
| `pct_block_present`, `pct_block_tail_value_count`, `pct_block_status` | boolean/text | Block detection flags |
| `activity_exists_in_baseline` | boolean | Validated against baseline |
| `is_project_summary` | boolean | Project summary row (`activity_id=0`) |
| `is_duplicate` / `is_duplicate_copy` | boolean | Duplicate flags (2 pairs: C2023-12 id 89, C2023-13 id 244) |
| `row_hash` | text | MD5 for checksum |

**Unmatched activities:** C2023-01 id 100, C2023-11 blank id 'Siemens', C2025-04 id 1.

---

### 2.4 `clean.clean_resources` (808 rows, 66 columns)
**Grain:** 1 row per resource (+ 1 blank summary row, 17 missing types, 107 unclassified availability)  
**PK:** `(project_code, resource_id)` for `resource_id IS NOT NULL`

| Column | Type | Description |
|--------|------|-------------|
| `project_code_raw`, `project_code` | text | Extracted code |
| `project_exists_in_master` | boolean | FK check |
| `resource_id_raw`, `resource_id` | text/integer | Parsed ID (NULL for blank summary) |
| `resource_name` | text | Preserved unchanged |
| `resource_type_raw`, `resource_type` | text | Standardised: `Renewable` / `Consumable` / NULL |
| `resource_type_recognised` | boolean | Flag |
| `availability_raw` | text | Original string |
| `availability_class` | text | `numeric_capacity` / `people_capacity` / `machine_capacity` / `percentage_capacity` / `unclassified_text` / `missing` |
| `availability_capacity` | numeric | Parsed capacity |
| `availability_unit` | text | `unspecified` / `people` / `machines` / `percent` |
| `availability_percent` | numeric | Percent for `percentage_capacity` |
| `availability_parse_status` | text | `parsed` / `unclassified` / `missing` |
| `cost_use_value` / `cost_unit_value` / `total_cost_value` | numeric | 0 invalid conversions; zeros preserved |
| `cost_use_is_zero` / `cost_unit_is_zero` / `total_cost_is_zero` | boolean | Genuine zero flags |
| `assigned_to_raw` | text | Preserved semicolon-separated string |
| `has_assignments` | boolean | Flag |
| `has_overflow_fields` | boolean | True for C2016-42 (20 fields) |
| `column_10`–`column_20` | text | Overflow preserved |
| `cost_share_pct` | numeric | From `column_20` (C2016-42 only) |
| `project_cost_grand_total` | numeric | From `column_10` (C2016-42 only) |
| `cost_share_matches_total` | boolean | Reconciliation check (8/9 match at 1e-6) |
| `is_blank_summary_row` | boolean | C2016-42 blank row flag |
| `row_hash` | text | MD5 for checksum |

**Availability classes:** numeric 387, people 215, machine 24, percentage 15, unclassified 107, missing 60.

---

### 2.5 `clean.clean_resource_activity_assignments` (5,326 rows, 19 columns)
**Grain:** 1 row per assignment segment (883 project-activity pairs with >1 resource)  
**PK:** `(project_code, resource_id, segment_ordinal)`

| Column | Type | Description |
|--------|------|-------------|
| `project_code_raw`, `project_code` | text | Extracted code |
| `resource_id_raw`, `resource_id` | text/integer | Resource ID |
| `resource_name` | text | Resource name |
| `segment_ordinal` | integer | Segment position in `assigned_to` |
| `assignment_seq` | integer | Global sequence |
| `assignment_raw` | text | Original segment |
| `activity_id_raw`, `activity_id` | text/integer | Parsed activity ID |
| `allocation_quantity` | numeric | NULL for bare IDs; 2-decimal precision |
| `allocation_quantity_is_zero` | boolean | Genuine zero flag (16 rows) |
| `allocation_unit_marker` | text | `F` marker (C2012-04 only, 38 segments) |
| `resource_name_in_assignment` | text | Name from brackets |
| `assignment_parse_status` | text | `bare_id` (2,893) / `id_quantity_name` (2,395) / `id_quantity_unit_name` (38) / `malformed` (0) |
| `assignment_parsed` | boolean | `assignment_parse_status <> 'malformed'` |
| `assignment_name_mismatch` | boolean | NULL for bare IDs; 1 mismatch (C2016-42 id 8) |
| `assignment_name_matches` | boolean | Inverse of mismatch |
| `activity_exists_in_baseline` | boolean | Validated via LEFT JOIN to baseline_keys (ALL TRUE) |

---

### 2.6 `clean.clean_tracking_evm` (1,564 rows, 98 columns)
**Grain:** 1 row per tracking snapshot (1,516 distinct project-status_date-label, 22 duplicate copies C2019-08 Blank Label)  
**PK:** `(project_code, status_date, tracking_label)` for non-duplicates

| Column | Type | Description |
|--------|------|-------------|
| `project_code_raw`, `project_code` | text | Extracted code |
| `project_exists_in_master` | boolean | FK check |
| `tracking_label` | text | Period label |
| `record_type` | text | `Tracking Period` (1,477) / `Actual Schedule` (37) / `Blank Label` (50) |
| `is_actual_schedule` / `is_blank_label` | boolean | Type flags |
| `start_tracking_period` / `status_date` | timestamptz | Period dates |
| `earned_schedule_es` / `earned_schedule_es_numeric` / `earned_schedule_es_raw` | timestamptz/numeric/text | ES parsed |
| `es_after_status` | boolean | ES > status_date (194) |
| `eact_before_status` | boolean | EAC(t) < status_date (273) |
| `start_after_status` | boolean | Start > status (0) |
| `planned_value_pv` / `earned_value_ev` / `actual_cost_ac` | numeric | PV/EV/AC |
| `schedule_variance_sv_calc` / `cost_variance_cv` | numeric | SV/CV |
| `spi` / `cpi` | numeric | SPI/CPI (CPI undefined when AC=0) |
| `sv_formula_ok` / `spi_formula_ok` / `cv_formula_ok` / `cpi_formula_ok` | boolean | Formula validation (ALL TRUE) |
| `svt_match` | boolean | SV(t) formula (34 mismatches) |
| `is_incomplete_record` | boolean | 50 incomplete |
| `is_duplicate_copy` | boolean | 22 copies (C2019-08 Blank Label) |
| `duplicate_group_size` / `duplicate_rank` | integer | Duplicate metadata |
| `row_hash` | text | MD5 for checksum |

---

## 3. STAGING Layer

| Table | Purpose |
|-------|---------|
| `staging.projects_master_summaries` | 12 summary rows from raw projects_master |
| `staging.resources_csv_shape` | CSV field counts: 9 fields=799 rows, 20 fields=9 rows |

---

## 4. AUDIT Layer

| Table | Rows | Description |
|-------|------|-------------|
| `audit.audit_cleaning_log` | 69,476+ | Immutable log of every transformation; `table_name`, `source_column`, `target_column`, `project_code`, `original_value`, `cleaned_value`, `rule_applied`, `severity` (INFO/WARNING/ERROR) |

**Phase 7 audit entries:** 2,600+ new entries across all 5 child datasets.

---

## 5. Relationships & Keys

| From | To | Type | Notes |
|------|-----|------|-------|
| `clean_baseline_schedule` → `clean_projects_master` | `project_code` | Many-to-1 | 229/231 projects; 2 missing (C2024-03, C2024-04) |
| `clean_risk_analysis` → `clean_projects_master` | `project_code` | Many-to-1 | 229/231; same 2 missing |
| `clean_resources` → `clean_projects_master` | `project_code` | Many-to-1 | 106/231; 125 master projects no resources |
| `clean_resource_activity_assignments` → `clean_projects_master` | `project_code` | Many-to-1 | 72/231; 159 master projects no assignments |
| `clean_tracking_evm` → `clean_projects_master` | `project_code` | Many-to-1 | 117/231; 114 master projects no EVM |
| `clean_risk_analysis` → `clean_baseline_schedule` | `(project_code, activity_id)` | 1-to-1 (activity grain) | 3 unmatched; 2 dup pairs retained |
| `clean_resource_activity_assignments` → `clean_baseline_schedule` | `(project_code, activity_id)` | Many-to-1 | ALL 5,326 matched; 883 project-activity pairs with >1 resource |
| `clean_tracking_evm` → `clean_projects_master` | `project_code` | Many-to-1 | Requires latest-snapshot or date-filtered aggregation |

---

## 6. Power BI Star Schema Recommendation

| Table | Source | Grain | PK | Key Measures |
|-------|--------|-------|-----|-------------|
| `dim_project` | `clean_projects_master` | 1/project | `project_code` | BAC, actual_cost, authenticity, network/EVM profile metrics |
| `dim_activity` | `clean_baseline_schedule WHERE activity_id > 0` (deduped) | 1/activity | `(project_code, activity_id)` | duration_days, resource_demand, total_cost, WBS, predecessors |
| `dim_resource` | `clean_resources WHERE NOT is_blank_summary_row AND NOT is_unidentified_row` | 1/resource | `(project_code, resource_id)` | type, availability_class, capacity, cost_use, cost_unit, total_cost |
| `fact_assignment` | `clean_resource_activity_assignments` | 1/segment | `(project_code, resource_id, segment_ordinal)` | activity_id, allocation_quantity, parse_status |
| `fact_evm` | `clean_tracking_evm` + reporting_date dimension | 1/snapshot | `(project_code, reporting_date, tracking_label)` | PV, EV, AC, SV, SPI, CV, CPI, EAC(t), ES, duplicate flags |
| `fact_risk` | `clean_risk_analysis WHERE activity_id > 0 AND NOT is_project_summary AND activity_exists_in_baseline` | 1/activity | `(project_code, activity_id)` | duration_hours, optimistic/most_probable/pessimistic_pct, profile_type, baseline_duration |

**Join Warnings:**
- `baseline → master`: many-to-1, aggregates BAC if not pre-aggregated
- `risk → baseline`: activity grain aligns; filter 3 unmatched
- `assignments → baseline`: many-to-1, duplicates activity rows at resource level
- `EVM → master`: many-to-1, requires reporting-date rule
- `EVM → baseline`: different grain; join via project_code only

---

## 7. Outstanding Issues (Documented, Not Failures)

| Issue | Count | Action |
|-------|-------|--------|
| Master projects missing from Baseline/Risk | 2 (C2024-03, C2024-04) | Investigate source |
| Baseline project summary rows (activity_id=0) | 225 | Exclude from activity grain |
| Baseline null activity_id | 24 | Flagged, retained |
| Baseline duplicate activity pair | 1 (C2023-12 id 89) | Retained, flagged |
| Risk unmatched activities | 3 | Flagged, retained |
| Risk duplicate pairs | 2 | Retained, flagged |
| Resource blank summary row | 1 (C2016-42) | Retained, flagged |
| Resource assignment name mismatch | 1 (C2016-42 id 8) | Retained, flagged |
| EVM duplicate copies | 22 (C2019-08 Blank Label) | Retained, flagged |
| Baseline cost > BAC | 157 projects | Investigate, do not force |
| EVM AC > BAC (latest) | 78 projects | Investigate, do not force |

---

## 8. Validation Verdict

**Phase 7 Integrated Validation:** **PASSED** on all integrity checks

- ✅ Row count preservation (clean views internally consistent)
- ✅ Checksum match for risk_analysis, resources, tracking_evm
- ✅ Zero unmatched project codes in child datasets
- ✅ Zero duplicate keys in resources, assignments
- ✅ Zero EVM formula failures (SV/SPI/CV/CPI)
- ✅ All 5,326 assignments matched to baseline
- ✅ All anomalies logged in audit with severity

**Note:** Raw vs clean row count differences (projects_master 243→231) and checksum mismatches for projects_master/baseline_schedule are **expected** due to summary row extraction and column restructuring — not data loss.

---

*End of Data Dictionary*