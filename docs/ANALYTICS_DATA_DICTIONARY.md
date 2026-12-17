# Analytics Data Dictionary

**Enterprise PMO Control Centre — Phase 8 SQL Analytical Layer**

Generated from DSLIB/PSLIB v3.4 (231 real projects, Ghent University, 2011–2025)

---

## Overview

This dictionary documents all analytical views in the `analytics` schema, built on top of the six `clean.*` views from Phase 1–7. The analytical layer provides:

- **8 analytical views** for Power BI consumption
- **Star-schema aligned grains** (project, activity, snapshot, resource)
- **Explicit data quality flags** on every record
- **Illustrative RAG thresholds** (not approved, configurable)
- **No invented values** — NULL preserved, not zero-filled

---

## 1. analytics.vw_project_portfolio

**Grain:** 1 row per project (231 rows)

| Column | Type | Description |
|--------|------|-------------|
| project_code | text | Primary key (Cxxxx-xx) |
| project_name | text | Project name from master |
| sector | text | Sector category (sector_category from master) |
| sector_subtype | text | Sector subtype |
| project_authenticity | text | Data provenance: G=Green, Y=Yellow, O=Orange |
| tracking_authenticity | text | Tracking data provenance |
| network_regularity | numeric | Regularity indicator |
| bac | numeric(18,2) | Budget at Completion from master |
| actual_cost_master | numeric(18,2) | Actual cost from master |
| master_num_activities | integer | Activity count from master |
| num_activities | integer | Baseline activities (activity_id > 0) |
| num_project_summaries | integer | Baseline project summary rows (activity_id = 0) |
| num_null_activity_id | integer | Baseline rows with null activity_id |
| activities_with_cost | integer | Baseline activities with total_cost > 0 |
| baseline_total_cost | numeric | Sum of baseline activity costs |
| num_resources | integer | Resources from clean_resources |
| resources_with_assignments | integer | Resources with assignment text |
| resources_without_assignments | integer | Resources without assignment text |
| resource_total_cost | numeric | Sum of resource total_cost_value |
| num_resource_assignments | integer | Assignment segments count |
| num_resources_with_assignments | integer | Distinct resources with assignments |
| num_activities_with_assignments | integer | Distinct activities with assignments |
| num_risk_records | integer | Total risk analysis rows |
| num_risk_activities | integer | Risk activities (excl. summaries) |
| num_risk_summaries | integer | Risk project summary rows |
| unmatched_risk_activities | integer | Risk activities not in baseline |
| num_evm_records | integer | Total EVM snapshots |
| num_tracking_periods | integer | Tracking Period records |
| num_actual_schedules | integer | Actual Schedule records |
| num_blank_labels | integer | Blank Label records |
| num_incomplete_records | integer | Incomplete EVM records |
| num_duplicate_copies | integer | Duplicate EVM snapshots |
| latest_tracking_date | timestamptz | Latest EVM status date |
| has_baseline_schedule | boolean | Has baseline data |
| has_risk_analysis | boolean | Has risk data |
| has_resources | boolean | Has resource data |
| has_resource_assignments | boolean | Has assignment data |
| has_evm_tracking | boolean | Has EVM tracking data |
| has_all_five_datasets | boolean | Has all five datasets |

---

## 2. analytics.vw_schedule_performance

**Grain:** 1 row per valid project activity (25,398 rows, activity_id > 0)

| Column | Type | Description |
|--------|------|-------------|
| project_code | text | Project code (FK to vw_project_portfolio) |
| activity_id | integer | Activity identifier |
| activity_name | text | Activity name |
| wbs_code | text | WBS code |
| predecessors | text | Predecessor list |
| successors | text | Successor list |
| baseline_start | timestamptz | Baseline start date |
| baseline_end | timestamptz | Baseline end date |
| duration_days | numeric | Duration in days |
| duration_unit | text | Duration unit |
| resource_demand | numeric | Resource demand (parsed) |
| resource_cost | numeric | Resource cost |
| fixed_cost | numeric | Fixed cost |
| cost_hour | numeric | Cost per hour |
| variable_cost | numeric | Variable cost |
| total_cost | numeric | Total activity cost |
| activity_class | text | 'activity' (only valid activities) |
| missing_baseline_start | boolean | Baseline start missing |
| missing_baseline_end | boolean | Baseline end missing |
| missing_duration | boolean | Duration missing |
| missing_resource_demand | boolean | Resource demand missing |
| missing_resource_cost | boolean | Resource cost missing |
| missing_total_cost | boolean | Total cost missing |
| missing_predecessors | boolean | No predecessors |
| missing_successors | boolean | No successors |
| missing_wbs | boolean | WBS code missing |
| column_16_parse_status | text | Column 16 parse: parsed/non_numeric_text/missing |
| column_17_parse_status | text | Column 17 parse status |
| baseline_start_parse_status | text | Start date parse status |
| baseline_end_parse_status | text | End date parse status |
| resource_cost_parse_status | text | Resource cost parse status |
| fixed_cost_parse_status | text | Fixed cost parse status |
| cost_hour_parse_status | text | Cost/hour parse status |
| variable_cost_parse_status | text | Variable cost parse status |
| total_cost_parse_status | text | Total cost parse status |
| dependency_status | text | isolated/no_predecessors/no_successors/connected |

**Excluded:** Project summary rows (activity_id = 0, 225 rows) and null activity_id rows (24 rows)

---

## 3. analytics.vw_evm_performance

**Grain:** 1 row per tracking snapshot (1,564 rows)

| Column | Type | Description |
|--------|------|-------------|
| project_code | text | Project code |
| tracking_label | text | Tracking period label |
| record_type | text | Tracking Period / Actual Schedule / Blank Label |
| is_actual_schedule | boolean | Is Actual Schedule record |
| is_blank_label | boolean | Is Blank Label record |
| start_tracking_period | timestamptz | Tracking period start |
| status_date | timestamptz | Status date |
| pv | numeric | Planned Value |
| ev | numeric | Earned Value |
| ac | numeric | Actual Cost |
| earned_schedule_es | text | Earned Schedule (raw) |
| earned_schedule_es_numeric | numeric | Earned Schedule (numeric) |
| earned_schedule_es_raw | text | Earned Schedule raw value |
| es_parse_status | text | ES parse status |
| eac_pf_1 | numeric | EAC (PF=1) |
| eac_pf_cpi | numeric | EAC (PF=CPI) |
| eac_pf_spi | numeric | EAC (PF=SPI) |
| eac_pf_scit | numeric | EAC (PF=SCI*t) |
| eac_pf_spit | numeric | EAC (PF=SPI*t) |
| eac_pf_08_cpi_02_spi | numeric | EAC (0.8×CPI + 0.2×SPI) |
| eac_pf_08_cpi_02_spit | numeric | EAC (0.8×CPI + 0.2×SPI*t) |
| eact_ed_pf_1 | timestamptz | EAC(t) ED PF=1 |
| eact_ed_pf_spi | timestamptz | EAC(t) ED PF=SPI |
| eact_ed_pf_spi_1 | timestamptz | EAC(t) ED PF=SPI_1 |
| eact_es_pf_1 | timestamptz | EAC(t) ES PF=1 |
| eact_es_pf_scit | timestamptz | EAC(t) ES PF=SCI*t |
| eact_es_pf_spit | timestamptz | EAC(t) ES PF=SPI*t |
| eact_pv_pf_1 | timestamptz | EAC(t) PV PF=1 |
| eact_pv_pf_sci | timestamptz | EAC(t) PV PF=SCI |
| eact_pv_pf_spi | timestamptz | EAC(t) PV PF=SPI |
| sv | numeric | Schedule Variance (source) |
| cv | numeric | Cost Variance (source) |
| spi | numeric | Schedule Performance Index (source) |
| cpi | numeric | Cost Performance Index (source) |
| cpi_1 | numeric | CPI variant |
| spit | numeric | SPI(t) |
| svt | numeric | SV(t) |
| p_factor | numeric | P-factor |
| is_incomplete_record | boolean | Incomplete record |
| is_duplicate_copy | boolean | Duplicate snapshot |
| duplicate_group_size | integer | Duplicate group size |
| duplicate_rank | integer | Rank within duplicate group |
| start_after_status | boolean | Start > status date |
| es_after_status | boolean | ES > status date |
| eact_before_status | boolean | EAC(t) < status date |
| sv_formula_ok | boolean | SV formula valid |
| spi_formula_ok | boolean | SPI formula valid |
| cv_formula_ok | boolean | CV formula valid |
| cpi_formula_ok | boolean | CPI formula valid |
| svt_match | boolean | SV(t) matches |
| sv_calculated | numeric | SV = EV - PV (explicit) |
| cv_calculated | numeric | CV = EV - AC (explicit) |
| cpi_calculated | numeric | CPI = EV/NULLIF(AC,0) |
| spi_calculated | numeric | SPI = EV/NULLIF(PV,0) |
| cpi_spi_product | numeric | CPI × SPI |
| record_classification | text | tracking_period/actual_schedule/blank_label/unknown |
| evm_quality_flag | text | clean/incomplete/duplicate/date_inconsistency/formula_mismatch |
| bac_master | numeric(18,2) | BAC from master for reference |

**Calculated metrics use NULLIF to preserve undefined as NULL (not zero).**

---

## 4. analytics.vw_latest_project_status

**Grain:** 1 row per project with EVM data (117 rows)

| Column | Type | Description |
|--------|------|-------------|
| project_code | text | Project code (PK) |
| project_name | text | Project name |
| bac_master | numeric(18,2) | Master BAC |
| tracking_label | text | Latest tracking label |
| record_type | text | Record type (always Tracking Period) |
| is_actual_schedule | boolean | False |
| is_blank_label | boolean | False |
| start_tracking_period | timestamptz | Tracking period start |
| status_date | timestamptz | Latest status date |
| pv | numeric | Latest PV |
| ev | numeric | Latest EV |
| ac | numeric | Latest AC |
| earned_schedule_es | text | Latest ES |
| earned_schedule_es_numeric | numeric | Latest ES numeric |
| es_parse_status | text | ES parse status |
| eac_pf_1 | numeric | Latest EAC PF=1 |
| eac_pf_cpi | numeric | Latest EAC PF=CPI |
| eac_pf_spi | numeric | Latest EAC PF=SPI |
| eac_pf_scit | numeric | Latest EAC PF=SCI*t |
| eac_pf_spit | numeric | Latest EAC PF=SPI*t |
| eac_pf_08_cpi_02_spi | numeric | Latest EAC 0.8CPI+0.2SPI |
| eac_pf_08_cpi_02_spit | numeric | Latest EAC 0.8CPI+0.2SPI*t |
| eact_ed_pf_1 | timestamptz | Latest EAC(t) ED PF=1 |
| eact_ed_pf_spi | timestamptz | Latest EAC(t) ED PF=SPI |
| eact_ed_pf_spi_1 | timestamptz | Latest EAC(t) ED PF=SPI_1 |
| eact_es_pf_1 | timestamptz | Latest EAC(t) ES PF=1 |
| eact_es_pf_scit | timestamptz | Latest EAC(t) ES PF=SCI*t |
| eact_es_pf_spit | timestamptz | Latest EAC(t) ES PF=SPI*t |
| eact_pv_pf_1 | timestamptz | Latest EAC(t) PV PF=1 |
| eact_pv_pf_sci | timestamptz | Latest EAC(t) PV PF=SCI |
| eact_pv_pf_spi | timestamptz | Latest EAC(t) PV PF=SPI |
| sv | numeric | Latest SV |
| cv | numeric | Latest CV |
| spi | numeric | Latest SPI |
| cpi | numeric | Latest CPI |
| cpi_1 | numeric | Latest CPI variant |
| spit | numeric | Latest SPI(t) |
| svt | numeric | Latest SV(t) |
| p_factor | numeric | Latest P-factor |
| cpi_calculated | numeric | EV/NULLIF(AC,0) |
| spi_calculated | numeric | EV/NULLIF(PV,0) |
| cv_calculated | numeric | EV - AC |
| sv_calculated | numeric | EV - PV |
| is_incomplete_record | boolean | Incomplete |
| is_duplicate_copy | boolean | Duplicate |
| duplicate_group_size | integer | Duplicate group size |
| start_after_status | boolean | Start > status |
| es_after_status | boolean | ES > status |
| eact_before_status | boolean | EAC(t) < status |
| sv_formula_ok | boolean | SV formula valid |
| spi_formula_ok | boolean | SPI formula valid |
| cv_formula_ok | boolean | CV formula valid |
| cpi_formula_ok | boolean | CPI formula valid |
| svt_match | boolean | SV(t) matches |
| quality_flag | text | clean/incomplete/duplicate/date_inconsistency/formula_mismatch |

**Tie-breaking rule:** Tracking Period > Actual Schedule > Blank Label, then status_date DESC, then tracking_label. Historical snapshots preserved in `vw_evm_performance`.

---

## 5. analytics.vw_risk_performance

**Grain:** 1 row per risk activity (25,401 rows, activity_id > 0, not summary)

| Column | Type | Description |
|--------|------|-------------|
| project_code | text | Project code |
| activity_id | integer | Activity ID |
| activity_name | text | Activity name |
| duration_hours | numeric | Duration in hours |
| duration_parse_status | text | Duration parse status |
| optimistic_value | numeric | Optimistic estimate (raw) |
| most_probable_value | numeric | Most probable estimate (raw) |
| pessimistic_value | numeric | Pessimistic estimate (raw) |
| named_value_unit | text | Unit of named values |
| optimistic_hours | numeric | Optimistic (absolute hours) |
| most_probable_hours | numeric | Most probable (absolute hours) |
| pessimistic_hours | numeric | Pessimistic (absolute hours) |
| optimistic_pct | numeric | Optimistic % of most probable |
| most_probable_pct | numeric | Most probable % of most probable |
| pessimistic_pct | numeric | Pessimistic % of most probable |
| optimistic_pct_of_most_probable | numeric | Optimistic / most probable |
| pessimistic_pct_of_most_probable | numeric | Pessimistic / most probable |
| pct_block_present | boolean | Percentage block present |
| pct_block_tail_value_count | integer | Tail value count |
| pct_block_optimistic | numeric | Pct block optimistic |
| pct_block_most_probable | numeric | Pct block most probable |
| pct_block_pessimistic | numeric | Pct block pessimistic |
| pct_block_positions | text | Pct block positions |
| pct_block_status | text | Pct block status |
| pct_block_diff_optimistic | numeric | Pct block diff optimistic |
| pct_block_diff_most_probable | numeric | Pct block diff most probable |
| pct_block_diff_pessimistic | numeric | Pct block diff pessimistic |
| risk_data_status | text | Risk data status |
| is_project_summary | boolean | False (excluded) |
| is_unidentified_row | boolean | Unidentified |
| has_missing_duration | boolean | Missing duration |
| has_zero_duration | boolean | Zero duration |
| has_text_duration_estimates | boolean | Text estimates (e.g., "4d", "1w 1d") |
| has_absolute_hours_block | boolean | Manual absolute hours |
| has_missing_description | boolean | Missing description |
| has_invalid_named_value | boolean | Invalid named value |
| has_non_monotonic_named | boolean | Non-monotonic estimates |
| is_incomplete_record | boolean | Incomplete |
| missing_project_code | boolean | Missing project code |
| missing_activity_id | boolean | Missing activity ID |
| missing_activity_name | boolean | Missing activity name |
| missing_duration | boolean | Missing duration |
| missing_description | boolean | Missing description |
| missing_optimistic | boolean | Missing optimistic |
| missing_most_probable | boolean | Missing most probable |
| missing_pessimistic | boolean | Missing pessimistic |
| activity_exists_in_baseline | boolean | Activity in baseline |
| baseline_activity_name | text | Baseline activity name |
| baseline_duration_days | numeric | Baseline duration |
| baseline_row_count | integer | Baseline row count |
| duration_matches_baseline | boolean | Duration matches baseline |
| duration_ratio_vs_baseline | numeric | Duration ratio vs baseline |
| row_hash | text | Row hash |
| duplicate_group_size | integer | Duplicate group size |
| duplicate_rank | integer | Duplicate rank |
| is_duplicate | boolean | Is duplicate |
| is_duplicate_copy | boolean | Is duplicate copy |
| optimistic_duration_days | numeric | Baseline × optimistic_pct/100 |
| most_probable_duration_days | numeric | Baseline × most_probable_pct/100 |
| pessimistic_duration_days | numeric | Baseline × pessimistic_pct/100 |
| risk_model_classification | text | standard_profile/manual_absolute/manual_relative/default_estimates/unclassified |
| reconciliation_status | text | reconciled/duration_mismatch/multiple_baseline_matches/unmatched_baseline/unknown |
| risk_quality_flag | text | clean/duplicate/unidentified/invalid_named_value/non_monotonic/incomplete/missing_duration/zero_duration/no_estimate_block |

**Key Rule:** 80/100/120 are **duration multipliers** (0.8×, 1.0×, 1.2×), NOT probabilities. Scenario durations calculated only when validated. No invented risk probabilities or scores.

---

## 6. analytics.vw_resource_performance

**Grain:** 1 row per project resource (807 rows, excluding 1 blank summary row)

| Column | Type | Description |
|--------|------|-------------|
| project_code | text | Project code |
| resource_id | integer | Resource ID |
| resource_name | text | Resource name |
| resource_type | text | Renewable/Consumable |
| resource_type_raw | text | Raw type value |
| resource_type_recognised | boolean | Type recognised |
| has_resource_type | boolean | Has type |
| availability_raw | text | Raw availability |
| availability_class | text | numeric_capacity/people_capacity/machine_capacity/percentage_capacity/unclassified_text/missing |
| availability_capacity | numeric | Parsed capacity |
| availability_unit | text | people/machines/percent/unspecified |
| availability_percent | numeric | Percentage (for percentage_capacity) |
| availability_parse_status | text | parsed/unclassified/missing |
| has_unclassified_availability | boolean | Has unclassified availability |
| has_unspecified_availability_unit | boolean | Numeric capacity without unit |
| cost_use_value | numeric | Cost/Use (numeric) |
| cost_unit_value | numeric | Cost/Unit (numeric) |
| total_cost_value | numeric | Total Cost (numeric) |
| cost_use_is_zero | boolean | Cost/Use is zero |
| cost_unit_is_zero | boolean | Cost/Unit is zero |
| total_cost_is_zero | boolean | Total Cost is zero |
| missing_cost_use | boolean | Cost/Use missing |
| missing_cost_unit | boolean | Cost/Unit missing |
| missing_total_cost | boolean | Total Cost missing |
| assigned_to_raw | text | Raw assignment string |
| has_assignments | boolean | Has assignments |
| assignment_count | integer | Assignment segment count |
| missing_assigned_to | boolean | No assignment text |
| is_blank_summary_row | boolean | False (excluded) |
| is_unidentified_row | boolean | Unidentified |
| is_duplicate_resource_id | boolean | Duplicate ID |
| row_hash | text | Row hash |
| availability_status | text | missing/unclassified/numeric_capacity/people_capacity/machine_capacity/percentage_capacity |
| cost_status | text | all_missing/has_total_cost/has_rates_only/no_cost_data |
| assignment_status | text | has_assignments/no_assignment_text/empty_assignments |

**Preserved:** Missing quantities as NULL. No planned demand called actual utilisation. No assumed cost reconciliation.

---

## 7. analytics.vw_project_health

**Grain:** 1 row per project (231 rows)

### Schedule Performance
| Column | Type | Description |
|--------|------|-------------|
| schedule_spi | numeric | Source SPI |
| schedule_spi_calc | numeric | Calculated SPI = EV/NULLIF(PV,0) |
| schedule_sv | numeric | Calculated SV = EV - PV |
| schedule_svt | numeric | SV(t) |
| schedule_rag_illustrative | text | green/yellow/red/NULL (ILLUSTRATIVE) |
| schedule_threshold_note | text | Threshold documentation |

### Cost Performance
| Column | Type | Description |
|--------|------|-------------|
| cost_cpi | numeric | Source CPI |
| cost_cpi_calc | numeric | Calculated CPI = EV/NULLIF(AC,0) |
| cost_cv | numeric | Calculated CV = EV - AC |
| cost_rag_illustrative | text | green/yellow/red/NULL (ILLUSTRATIVE) |
| cost_threshold_note | text | Threshold documentation |

### Risk Data Quality
| Column | Type | Description |
|--------|------|-------------|
| total_risk_activities | integer | Total risk activities |
| standard_profile_count | integer | Standard profile (80/100/120) |
| manual_absolute_count | integer | Manual absolute hours |
| manual_relative_count | integer | Manual relative % |
| default_estimates_count | integer | Default estimates |
| unclassified_count | integer | Unclassified |
| reconciled_count | integer | Reconciled with baseline |
| duration_mismatch_count | integer | Duration mismatch |
| unmatched_baseline_count | integer | Unmatched baseline |
| risk_clean_count | integer | Clean quality |
| risk_flagged_count | integer | Flagged quality |
| risk_data_quality_rating | text | high/medium/low/no_risk_data |

### Resource Data Coverage
| Column | Type | Description |
|--------|------|-------------|
| total_resources | integer | Total resources |
| resources_with_availability | integer | Has availability |
| resources_unclassified_availability | integer | Unclassified availability |
| resources_with_total_cost | integer | Has total cost |
| resources_with_rates_only | integer | Has rates only |
| resources_no_cost_data | integer | No cost data |
| resources_with_assignments | integer | Has assignments |
| resources_no_assignment_text | integer | No assignment text |
| resource_data_coverage_rating | text | high/medium/low/no_resources |

### EVM Data Coverage
| Column | Type | Description |
|--------|------|-------------|
| total_evm_snapshots | integer | Total EVM snapshots |
| tracking_periods | integer | Tracking Period count |
| actual_schedules | integer | Actual Schedule count |
| blank_labels | integer | Blank Label count |
| clean_snapshots | integer | Clean quality |
| flagged_snapshots | integer | Flagged quality |
| latest_evm_date | timestamptz | Latest EVM date |
| project_authenticity | text | G/Y/O from master |
| tracking_authenticity | text | Tracking authenticity |
| evm_data_coverage_rating | text | high/medium/low/not_rated |

### Overall Health (ILLUSTRATIVE)
| Column | Type | Description |
|--------|------|-------------|
| overall_rag_illustrative | text | green/yellow/red/not_rated (ILLUSTRATIVE) |
| overall_rag_note | text | Explicit disclaimer |

### Authenticity (SEPARATE from health)
| Column | Type | Description |
|--------|------|-------------|
| project_authenticity | text | G/Y/O = data provenance |
| tracking_authenticity | text | Tracking provenance |
| authenticity_note | text | "NOT delivery performance" |

**RAG Thresholds (ILLUSTRATIVE, NOT APPROVED):**
- SPI/CPI ≥ 0.95 → green
- SPI/CPI 0.90–0.95 → yellow
- SPI/CPI < 0.90 → red
- Projects without EVM → not_rated (NOT zero performance)

---

## 8. analytics.vw_financial_controls

**Grain:** 1 row per project (231 rows)

| Column | Type | Description |
|--------|------|-------------|
| project_code | text | Project code (PK) |
| project_name | text | Project name |
| bac | numeric(18,2) | Master BAC |
| baseline_activity_cost_sum | numeric | Sum of baseline activity costs |
| activities_with_cost | integer | Activities with cost |
| activities_zero_cost | integer | Activities with zero cost |
| activities_null_cost | integer | Activities with null cost |
| resource_total_cost | numeric | Sum of resource total costs |
| resources_with_cost | integer | Resources with cost |
| resources_zero_cost | integer | Resources with zero cost |
| resources_null_cost | integer | Resources with null cost |
| latest_ac | numeric | Latest EVM AC |
| latest_pv | numeric | Latest EVM PV |
| latest_ev | numeric | Latest EVM EV |
| latest_status_date | timestamptz | Latest EVM status date |
| baseline_vs_bac_flag | text | baseline_exceeds_bac/baseline_equals_bac/baseline_below_bac/no_baseline_cost/no_bac |
| baseline_to_bac_ratio | numeric | Baseline cost / BAC |
| resource_vs_bac_flag | text | resource_exceeds_bac/resource_equals_bac/resource_below_bac/no_resource_cost/no_bac |
| resource_to_bac_ratio | numeric | Resource cost / BAC |
| evm_ac_vs_bac_flag | text | evm_ac_exceeds_bac/evm_ac_equals_bac/evm_ac_below_bac/no_evm_ac/no_bac |
| evm_ac_to_bac_ratio | numeric | EVM AC / BAC |
| baseline_to_ev_ratio | numeric | Baseline cost / latest EV |
| baseline_to_resource_ratio | numeric | Baseline cost / resource cost |
| overall_budget_flag | text | baseline_over_budget/resource_over_budget/evm_over_budget/within_budget |
| financial_note | text | Grains differ — not additive, investigate |

**No automatic interpretation of overspending. Measures at different grains flagged for investigation.**

---

## Star Schema for Power BI

### Dimension Tables

| Table | Grain | PK | Source |
|-------|-------|----|--------|
| DimProject | 1 row per project (231) | project_code | vw_project_portfolio |
| DimDate | 1 row per date | date_key | Generated from EVM status_date + baseline dates |
| DimActivity | 1 row per activity (25,398) | (project_code, activity_id) | vw_schedule_performance |
| DimResource | 1 row per resource (807) | (project_code, resource_id) | vw_resource_performance |

### Fact Tables

| Table | Grain | PK | FKs | Source |
|-------|-------|----|-----|--------|
| FactSchedule | 1 row per activity (25,398) | (project_code, activity_id) | DimProject, DimActivity, DimDate (baseline_start, baseline_end) | vw_schedule_performance |
| FactEVM | 1 row per snapshot (1,564) | (project_code, status_date, tracking_label) | DimProject, DimDate | vw_evm_performance |
| FactRisk | 1 row per risk activity (25,401) | (project_code, activity_id) | DimProject, DimActivity | vw_risk_performance |
| FactResourceAssignment | 1 row per assignment segment (5,326) | (project_code, resource_id, segment_ordinal) | DimProject, DimResource, DimActivity | clean_resource_activity_assignments |

### Relationships

```
DimProject (1) ──────< (M) FactSchedule
DimProject (1) ──────< (M) FactEVM
DimProject (1) ──────< (M) FactRisk
DimProject (1) ──────< (M) FactResourceAssignment
DimActivity (1) ──────< (M) FactSchedule
DimActivity (1) ──────< (M) FactRisk
DimResource (1) ──────< (M) FactResourceAssignment
DimDate (1) ─────────< (M) FactEVM (on status_date)
DimDate (1) ─────────< (M) FactSchedule (on baseline_start/end)
```

**No fact-to-fact joins. No many-to-many ambiguity.** All relationships are one-to-many from dimensions to facts.

---

## Data Quality Flags Summary

| View | Flag Columns | Values |
|------|--------------|--------|
| vw_project_portfolio | has_* | boolean |
| vw_schedule_performance | missing_*, dependency_status | boolean, text |
| vw_evm_performance | evm_quality_flag | clean/incomplete/duplicate/date_inconsistency/formula_mismatch |
| vw_latest_project_status | quality_flag | clean/incomplete/duplicate/date_inconsistency/formula_mismatch |
| vw_risk_performance | risk_model_classification, reconciliation_status, risk_quality_flag | text |
| vw_resource_performance | availability_status, cost_status, assignment_status | text |
| vw_project_health | *_rag_illustrative, *_rating | green/yellow/red/not_rated, high/medium/low |
| vw_financial_controls | *_vs_bac_flag, overall_budget_flag | text |

---

## Calculation Definitions

| Metric | Formula | NULL Handling |
|--------|---------|---------------|
| CV | EV - AC | NULL if EV or AC NULL |
| SV | EV - PV | NULL if EV or PV NULL |
| CPI | EV / NULLIF(AC, 0) | NULL if AC = 0 or EV NULL |
| SPI | EV / NULLIF(PV, 0) | NULL if PV = 0 or EV NULL |
| Schedule RAG | CASE SPI ≥ 0.95 green, 0.90–0.95 yellow, < 0.90 red | NULL if SPI NULL → not_rated |
| Cost RAG | CASE CPI ≥ 0.95 green, 0.90–0.95 yellow, < 0.90 red | NULL if CPI NULL → not_rated |
| Optimistic Duration | baseline_duration_days × optimistic_pct / 100 | NULL if either NULL |
| Most Probable Duration | baseline_duration_days × most_probable_pct / 100 | NULL if either NULL |
| Pessimistic Duration | baseline_duration_days × pessimistic_pct / 100 | NULL if either NULL |

---

## Validation Results (Phase 8)

| Check | Result |
|-------|--------|
| View row counts | All 8 views created with expected rows |
| Project portfolio grain | 231 rows, 1 per project (OK) |
| Schedule grain | 25,398 activities (OK) |
| EVM grain | 1,564 snapshots (OK) |
| Latest status grain | 117 projects, 1 per project (OK) |
| Risk grain | 25,401 activities (OK) |
| Resource grain | 807 resources (OK) |
| Project health grain | 231 projects (OK) |
| Financial controls grain | 231 projects (OK) |
| SPI/CPI/SV/CV calculation | 0 mismatches (1,514 rows verified) |
| Latest status tie-breaking | 117 Tracking Period records (OK) |
| Audit entries inserted | 62,000+ Phase 8 entries |

---

## Outstanding Issues (Documented, Not Failures)

1. **33 projects have all 5 datasets** — 198 projects missing at least one
2. **114 projects lack EVM** → not_rated in health (not zero performance)
3. **Standard profile count = 0** — all risk profiles are manual_relative (20,657), manual_absolute (321), or default (4)
4. **12,404 risk activities flagged** — non-monotonic, incomplete, missing duration, etc.
5. **118 projects have baseline cost > BAC** — investigate, not overspending
6. **65 projects have EVM AC > BAC** — investigate, not overspending
7. **2 resource projects exceed BAC** — investigate
8. **107 resources have unclassified availability** — preserved raw, not forced
9. **59 resources missing availability** — NULL, not invented
10. **316 resources lack assignment text** — documented
11. **All RAG outputs are ILLUSTRATIVE** — thresholds not approved, configurable

---

## File Inventory

| File | Purpose |
|------|---------|
| `sql/08_schema.sql` | Creates analytics schema |
| `sql/08_project_portfolio_analytics.sql` | Task 1: Project portfolio |
| `sql/08_schedule_analytics.sql` | Task 2: Schedule performance |
| `sql/08_evm_analytics.sql` | Task 3: EVM + latest status |
| `sql/08_risk_analytics.sql` | Task 4: Risk analytics |
| `sql/08_resource_analytics.sql` | Task 5: Resource analytics |
| `sql/08_project_health_analytics.sql` | Task 6: Project health |
| `sql/08_financial_controls.sql` | Task 7: Financial controls |
| `sql/08_validate_analytics.sql` | Read-only validation report |
| `sql/08_analytics_audit.sql` | Idempotent audit insert |
| `validation_analytics_output.txt` | Validation execution output |
| `ANALYTICS_DATA_DICTIONARY.md` | This document |

---

*End of Analytics Data Dictionary*