-- ============================================================
-- PHASE 7: INTEGRATED DATABASE VALIDATION
-- Combined queries for all 7 validation tasks
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off
\echo '============================================================'
\echo 'PHASE 7 INTEGRATED VALIDATION'
\echo '============================================================'

-- ============================================================
-- TASK 1: PROJECT-LEVEL RELATIONSHIP VALIDATION
-- ============================================================
\echo ''
\echo '=== TASK 1: PROJECT-LEVEL RELATIONSHIP VALIDATION ==='

\echo '--- Master project count ---'
SELECT count(*) AS master_projects FROM clean.clean_projects_master;

\echo '--- Projects per child dataset ---'
SELECT
    'baseline_schedule' AS dataset, count(DISTINCT project_code) AS projects
FROM clean.clean_baseline_schedule
UNION ALL
SELECT 'risk_analysis', count(DISTINCT project_code) FROM clean.clean_risk_analysis
UNION ALL
SELECT 'resources', count(DISTINCT project_code) FROM clean.clean_resources
UNION ALL
SELECT 'resource_assignments', count(DISTINCT project_code) FROM clean.clean_resource_activity_assignments
UNION ALL
SELECT 'tracking_evm', count(DISTINCT project_code) FROM clean.clean_tracking_evm
ORDER BY 1;

\echo '--- Projects missing from each child dataset ---'
SELECT 'baseline_schedule' AS dataset, pm.project_code
FROM clean.clean_projects_master pm
WHERE NOT EXISTS (SELECT 1 FROM clean.clean_baseline_schedule bs WHERE bs.project_code = pm.project_code)
UNION ALL
SELECT 'risk_analysis', pm.project_code
FROM clean.clean_projects_master pm
WHERE NOT EXISTS (SELECT 1 FROM clean.clean_risk_analysis ra WHERE ra.project_code = pm.project_code)
UNION ALL
SELECT 'resources', pm.project_code
FROM clean.clean_projects_master pm
WHERE NOT EXISTS (SELECT 1 FROM clean.clean_resources r WHERE r.project_code = pm.project_code)
UNION ALL
SELECT 'resource_assignments', pm.project_code
FROM clean.clean_projects_master pm
WHERE NOT EXISTS (SELECT 1 FROM clean.clean_resource_activity_assignments ra WHERE ra.project_code = pm.project_code)
UNION ALL
SELECT 'tracking_evm', pm.project_code
FROM clean.clean_projects_master pm
WHERE NOT EXISTS (SELECT 1 FROM clean.clean_tracking_evm te WHERE te.project_code = pm.project_code)
ORDER BY 1, 2;

\echo '--- Unmatched project codes (should be empty) ---'
SELECT project_code, count(*) FROM clean.clean_baseline_schedule WHERE NOT project_exists_in_master GROUP BY 1
UNION ALL
SELECT project_code, count(*) FROM clean.clean_risk_analysis WHERE NOT project_exists_in_master GROUP BY 1
UNION ALL
SELECT project_code, count(*) FROM clean.clean_resources WHERE NOT project_exists_in_master GROUP BY 1
UNION ALL
SELECT project_code, count(*) FROM clean.clean_resource_activity_assignments WHERE NOT project_exists_in_master GROUP BY 1
UNION ALL
SELECT project_code, count(*) FROM clean.clean_tracking_evm WHERE NOT project_exists_in_master GROUP BY 1;

\echo '--- Duplicate project identifiers in master ---'
SELECT project_code, count(*) FROM clean.clean_projects_master GROUP BY project_code HAVING count(*) > 1;

\echo '--- Overall project coverage summary ---'
WITH c AS (
    SELECT
        (SELECT count(*) FROM clean.clean_projects_master) AS master,
        (SELECT count(DISTINCT project_code) FROM clean.clean_baseline_schedule) AS baseline,
        (SELECT count(DISTINCT project_code) FROM clean.clean_risk_analysis) AS risk,
        (SELECT count(DISTINCT project_code) FROM clean.clean_resources) AS resources,
        (SELECT count(DISTINCT project_code) FROM clean.clean_resource_activity_assignments) AS assignments,
        (SELECT count(DISTINCT project_code) FROM clean.clean_tracking_evm) AS evm
)
SELECT
    master,
    baseline, master - baseline AS baseline_missing,
    risk, master - risk AS risk_missing,
    resources, master - resources AS resources_missing,
    assignments, master - assignments AS assignments_missing,
    evm, master - evm AS evm_missing
FROM c;

-- ============================================================
-- TASK 2: ACTIVITY-LEVEL RELATIONSHIP VALIDATION
-- ============================================================
\echo ''
\echo '=== TASK 2: ACTIVITY-LEVEL RELATIONSHIP VALIDATION ==='

\echo '--- Baseline activity grain ---'
SELECT
    count(*) AS total_rows,
    count(*) FILTER (WHERE activity_id = 0) AS project_summaries_zero_id,
    count(*) FILTER (WHERE activity_id IS NULL) AS null_activity_id,
    count(DISTINCT (project_code, activity_id)) AS distinct_project_activity,
    count(*) FILTER (WHERE activity_id > 0) AS regular_activities
FROM clean.clean_baseline_schedule;

\echo '--- Baseline duplicate (project_code, activity_id) pairs ---'
SELECT project_code, activity_id, count(*) AS rows
FROM clean.clean_baseline_schedule
WHERE activity_id > 0
GROUP BY project_code, activity_id
HAVING count(*) > 1
ORDER BY project_code, activity_id;

\echo '--- Risk Analysis activity grain ---'
SELECT
    count(*) AS total_rows,
    count(*) FILTER (WHERE is_project_summary) AS project_summaries,
    count(*) FILTER (WHERE activity_id = 0) AS zero_activity_id,
    count(*) FILTER (WHERE activity_id IS NULL) AS null_activity_id,
    count(DISTINCT (project_code, activity_id)) FILTER (WHERE activity_id > 0) AS distinct_regular_activities,
    count(*) FILTER (WHERE NOT activity_exists_in_baseline AND activity_id > 0) AS unmatched_activities,
    count(*) FILTER (WHERE duplicate_activity_id) AS duplicate_copies
FROM clean.clean_risk_analysis;

\echo '--- Risk unmatched activity details ---'
SELECT project_code, activity_id, activity_name, activity_exists_in_baseline, baseline_row_count
FROM clean.clean_risk_analysis
WHERE NOT activity_exists_in_baseline AND activity_id > 0
ORDER BY project_code, activity_id;

\echo '--- Risk duplicate activity details ---'
SELECT project_code, activity_id, activity_name, duplicate_activity_id, baseline_row_count
FROM clean.clean_risk_analysis
WHERE duplicate_activity_id
ORDER BY project_code, activity_id;

\echo '--- Resource Activity Assignments grain ---'
SELECT
    count(*) AS total_segments,
    count(DISTINCT (project_code, resource_id, segment_ordinal)) AS distinct_keys,
    count(DISTINCT (project_code, activity_id)) FILTER (WHERE activity_id IS NOT NULL) AS distinct_project_activity,
    count(*) FILTER (WHERE activity_id IS NULL) AS missing_activity_id,
    count(*) FILTER (WHERE activity_exists_in_baseline) AS matched_baseline,
    count(*) FILTER (WHERE NOT activity_exists_in_baseline) AS unmatched_baseline
FROM clean.clean_resource_activity_assignments;

\echo '--- Assignment project-activity pairs with >1 resource ---'
SELECT project_code, activity_id, count(DISTINCT resource_id) AS resources_assigned
FROM clean.clean_resource_activity_assignments
WHERE activity_id IS NOT NULL
GROUP BY project_code, activity_id
HAVING count(DISTINCT resource_id) > 1
ORDER BY resources_assigned DESC, project_code, activity_id
LIMIT 20;

\echo '--- Project summary records (activity_id = 0) in Baseline ---'
SELECT project_code, activity_name, duration_days, total_cost
FROM clean.clean_baseline_schedule
WHERE activity_id = 0
ORDER BY project_code;

\echo '--- Null activity_id rows in Baseline ---'
SELECT project_code, activity_id, activity_name, duration_days
FROM clean.clean_baseline_schedule
WHERE activity_id IS NULL
ORDER BY project_code;

-- ============================================================
-- TASK 3: RESOURCE RELATIONSHIP VALIDATION
-- ============================================================
\echo ''
\echo '=== TASK 3: RESOURCE RELATIONSHIP VALIDATION ==='

\echo '--- Resource-to-project ---'
SELECT
    count(*) AS total_resources,
    count(DISTINCT project_code) AS projects_with_resources,
    count(*) FILTER (WHERE resource_id IS NOT NULL) AS numeric_ids,
    count(*) FILTER (WHERE missing_resource_id) AS missing_ids,
    count(*) FILTER (WHERE is_duplicate_resource_id) AS duplicate_ids,
    count(*) FILTER (WHERE is_blank_summary_row) AS blank_summary_rows
FROM clean.clean_resources;

\echo '--- Duplicate resource IDs within projects (should be empty) ---'
SELECT project_code, resource_id, count(*) FROM clean.clean_resources
WHERE resource_id IS NOT NULL
GROUP BY project_code, resource_id HAVING count(*) > 1;

\echo '--- Resource-to-activity assignments ---'
SELECT
    count(*) FILTER (WHERE has_assignments) AS resources_with_assignments,
    count(*) FILTER (WHERE NOT has_assignments) AS resources_without_assignments
FROM clean.clean_resources;

\echo '--- Assignment quantities ---'
SELECT
    count(*) AS total_segments,
    count(*) FILTER (WHERE allocation_quantity IS NULL) AS bare_id_null_qty,
    count(*) FILTER (WHERE allocation_quantity = 0) AS zero_qty,
    count(*) FILTER (WHERE allocation_quantity > 0) AS positive_qty,
    min(allocation_quantity) AS min_qty,
    max(allocation_quantity) AS max_qty
FROM clean.clean_resource_activity_assignments;

\echo '--- Assignment parse status distribution ---'
SELECT assignment_parse_status, count(*) AS segments
FROM clean.clean_resource_activity_assignments
GROUP BY 1 ORDER BY 1;

\echo '--- Unmatched resource names in assignments ---'
SELECT project_code, resource_id, resource_name, assignment_raw, resource_name_in_assignment
FROM clean.clean_resource_activity_assignments
WHERE assignment_name_mismatch
ORDER BY project_code, resource_id, segment_ordinal;

\echo '--- Missing resource assignments (projects in master without any resources) ---'
SELECT pm.project_code, pm.project_name
FROM clean.clean_projects_master pm
WHERE NOT EXISTS (SELECT 1 FROM clean.clean_resources r WHERE r.project_code = pm.project_code)
ORDER BY pm.project_code;

-- ============================================================
-- TASK 4: EVM INTEGRATION VALIDATION
-- ============================================================
\echo ''
\echo '=== TASK 4: EVM INTEGRATION VALIDATION ==='

\echo '--- EVM record summary ---'
SELECT
    count(*) AS total_rows,
    count(DISTINCT project_code) AS projects_with_evm,
    count(*) FILTER (WHERE record_type = 'Tracking Period') AS tracking_period,
    count(*) FILTER (WHERE record_type = 'Actual Schedule') AS actual_schedule,
    count(*) FILTER (WHERE record_type = 'Blank Label') AS blank_label,
    count(*) FILTER (WHERE is_incomplete) AS incomplete_records,
    count(*) FILTER (WHERE is_duplicate_copy) AS duplicate_copies
FROM clean.clean_tracking_evm;

\echo '--- EVM project coverage ---'
SELECT count(*) FILTER (WHERE NOT project_exists_in_master) AS unmatched_projects FROM clean.clean_tracking_evm;

\echo '--- Date consistency flags ---'
SELECT
    count(*) FILTER (WHERE start_after_status) AS start_after_status,
    count(*) FILTER (WHERE es_after_status) AS es_after_status,
    count(*) FILTER (WHERE eact_before_status) AS eact_before_status
FROM clean.clean_tracking_evm;

\echo '--- Duplicate tracking snapshots ---'
SELECT project_code, status_date, tracking_label, duplicate_group_size, count(*) AS copies
FROM clean.clean_tracking_evm
WHERE duplicate_group_size > 1
GROUP BY project_code, status_date, tracking_label, duplicate_group_size
ORDER BY project_code, status_date;

\echo '--- Formula validation ---'
SELECT
    count(*) FILTER (WHERE NOT sv_formula_ok) AS sv_fail,
    count(*) FILTER (WHERE NOT spi_formula_ok) AS spi_fail,
    count(*) FILTER (WHERE NOT cv_formula_ok) AS cv_fail,
    count(*) FILTER (WHERE NOT cpi_formula_ok) AS cpi_fail,
    count(*) FILTER (WHERE cv_formula_ok IS NULL OR cpi_formula_ok IS NULL) AS cpi_undefined_ac_zero
FROM clean.clean_tracking_evm;

\echo '--- Projects with multiple tracking periods ---'
SELECT project_code, count(*) AS snapshots
FROM clean.clean_tracking_evm
GROUP BY project_code
ORDER BY snapshots DESC;

\echo '--- SV(t) formula mismatch check ---'
SELECT
    count(*) AS total,
    count(*) FILTER (WHERE svt_formula_ok) AS ok,
    count(*) FILTER (WHERE NOT svt_formula_ok) AS mismatch,
    count(*) FILTER (WHERE svt_formula_ok IS NULL) AS uncomputable
FROM clean.clean_tracking_evm;

-- ============================================================
-- TASK 5: FINANCIAL CONSISTENCY
-- ============================================================
\echo ''
\echo '=== TASK 5: FINANCIAL CONSISTENCY ==='

\echo '--- Master BAC summary ---'
SELECT
    count(*) AS master_projects,
    count(budget_at_completion) AS projects_with_bac,
    sum(budget_at_completion) AS total_bac
FROM clean.clean_projects_master;

\echo '--- Baseline activity cost summary ---'
SELECT
    count(DISTINCT project_code) AS projects_with_baseline,
    count(*) FILTER (WHERE total_cost > 0) AS activities_with_cost,
    count(*) FILTER (WHERE total_cost = 0) AS zero_cost_activities,
    count(*) FILTER (WHERE total_cost IS NULL) AS null_cost_activities,
    sum(total_cost) AS baseline_total_cost_sum
FROM clean.clean_baseline_schedule
WHERE activity_id > 0;

\echo '--- Project-level baseline cost vs BAC ---'
WITH base_cost AS (
    SELECT project_code, sum(total_cost) AS baseline_total_cost
    FROM clean.clean_baseline_schedule
    WHERE activity_id > 0 AND total_cost IS NOT NULL
    GROUP BY project_code
)
SELECT
    pm.project_code,
    pm.budget_at_completion AS bac,
    bc.baseline_total_cost,
    CASE
        WHEN pm.budget_at_completion IS NULL THEN 'no_bac'
        WHEN bc.baseline_total_cost IS NULL THEN 'no_baseline_cost'
        WHEN bc.baseline_total_cost > pm.budget_at_completion THEN 'baseline_gt_bac'
        WHEN bc.baseline_total_cost = pm.budget_at_completion THEN 'equal'
        ELSE 'baseline_lt_bac'
    END AS comparison,
    round(bc.baseline_total_cost / pm.budget_at_completion, 2) AS ratio
FROM clean.clean_projects_master pm
LEFT JOIN base_cost bc ON bc.project_code = pm.project_code
ORDER BY comparison, ratio DESC NULLS LAST;

\echo '--- Resource cost summary ---'
SELECT
    count(DISTINCT project_code) AS projects_with_resource_cost,
    sum(total_cost_value) FILTER (WHERE total_cost_value IS NOT NULL) AS total_resource_cost
FROM clean.clean_resources;

\echo '--- Project-level resource cost vs BAC ---'
WITH res_cost AS (
    SELECT project_code, sum(total_cost_value) AS resource_total_cost
    FROM clean.clean_resources
    WHERE total_cost_value IS NOT NULL
    GROUP BY project_code
)
SELECT
    pm.project_code,
    pm.budget_at_completion AS bac,
    rc.resource_total_cost,
    CASE
        WHEN pm.budget_at_completion IS NULL THEN 'no_bac'
        WHEN rc.resource_total_cost IS NULL THEN 'no_resource_cost'
        WHEN rc.resource_total_cost > pm.budget_at_completion THEN 'resource_gt_bac'
        WHEN rc.resource_total_cost = pm.budget_at_completion THEN 'equal'
        ELSE 'resource_lt_bac'
    END AS comparison,
    round(rc.resource_total_cost / pm.budget_at_completion, 2) AS ratio
FROM clean.clean_projects_master pm
LEFT JOIN res_cost rc ON rc.project_code = pm.project_code
ORDER BY comparison, ratio DESC NULLS LAST;

\echo '--- EVM latest snapshot financials ---'
WITH latest AS (
    SELECT DISTINCT ON (project_code)
        project_code, status_date, pv, ev, ac, bac as evm_bac
    FROM clean.clean_tracking_evm
    WHERE record_type = 'Tracking Period'
    ORDER BY project_code, status_date DESC
)
SELECT
    count(*) AS projects,
    sum(pv) AS total_pv,
    sum(ev) AS total_ev,
    sum(ac) AS total_ac,
    count(*) FILTER (WHERE ac > bac) AS ac_gt_bac,
    count(*) FILTER (WHERE ac < bac) AS ac_lt_bac,
    count(*) FILTER (WHERE bac IS NULL) AS no_evm_bac
FROM latest;

\echo '--- All EVM financial aggregates ---'
SELECT
    sum(pv) AS total_pv_all,
    sum(ev) AS total_ev_all,
    sum(ac) AS total_ac_all
FROM clean.clean_tracking_evm;

\echo '--- Baseline cost distribution ---'
SELECT
    percentile_cont(0.5) WITHIN GROUP (ORDER BY total_cost) AS median_cost,
    min(total_cost) AS min_cost,
    max(total_cost) AS max_cost,
    count(*) FILTER (WHERE total_cost = 0) AS zero_count
FROM clean.clean_baseline_schedule
WHERE activity_id > 0 AND total_cost IS NOT NULL;

-- ============================================================
-- TASK 6: DATA GRAIN AND POWER BI READINESS
-- ============================================================
\echo ''
\echo '=== TASK 6: DATA GRAIN AND POWER BI READINESS ==='

\echo '--- Table grains ---'
SELECT 'clean_projects_master' AS table_name, '1 row per project' AS grain, count(*) AS rows FROM clean.clean_projects_master
UNION ALL SELECT 'clean_baseline_schedule', '1 row per activity (+ 225 project summaries)', count(*) FROM clean.clean_baseline_schedule
UNION ALL SELECT 'clean_risk_analysis', '1 row per activity (+ 224 project summaries)', count(*) FROM clean.clean_risk_analysis
UNION ALL SELECT 'clean_resources', '1 row per resource', count(*) FROM clean.clean_resources
UNION ALL SELECT 'clean_resource_activity_assignments', '1 row per assignment segment', count(*) FROM clean.clean_resource_activity_assignments
UNION ALL SELECT 'clean_tracking_evm', '1 row per tracking snapshot', count(*) FROM clean.clean_tracking_evm;

\echo '--- Join duplication risk: Baseline -> Master ---'
WITH base AS (
    SELECT project_code, count(*) AS activity_rows FROM clean.clean_baseline_schedule WHERE activity_id > 0 GROUP BY project_code
)
SELECT count(*) AS projects, min(activity_rows) AS min_activities, max(activity_rows) AS max_activities, sum(activity_rows) AS total_activity_rows
FROM base;

\echo '--- Join duplication risk: Assignments -> Baseline ---'
SELECT
    count(DISTINCT (project_code, activity_id)) FILTER (WHERE activity_id IS NOT NULL) AS distinct_assign_activity_pairs,
    count(*) FILTER (WHERE activity_id IS NOT NULL) AS assignment_segments,
    count(*) FILTER (WHERE activity_id IS NOT NULL) - count(DISTINCT (project_code, activity_id)) FILTER (WHERE activity_id IS NOT NULL) AS duplicate_activity_rows_if_joined
FROM clean.clean_resource_activity_assignments;

\echo '--- EVM snapshot grain ---'
SELECT
    count(*) AS total_snapshots,
    count(DISTINCT (project_code, status_date, tracking_label)) AS distinct_project_date_label,
    count(*) - count(DISTINCT (project_code, status_date, tracking_label)) AS duplicate_snapshots
FROM clean.clean_tracking_evm;

\echo '--- Star schema recommendation ---'
SELECT 'dim_project' AS table_name, 'clean_projects_master (deduped, 231 rows)' AS source, 'project_code PK' AS key
UNION ALL SELECT 'dim_activity', 'clean_baseline_schedule WHERE activity_id > 0 AND NOT duplicate_activity_id', '(project_code, activity_id) PK'
UNION ALL SELECT 'dim_resource', 'clean_resources WHERE NOT is_blank_summary_row AND NOT is_unidentified_row', '(project_code, resource_id) PK'
UNION ALL SELECT 'fact_assignment', 'clean_resource_activity_assignments', '(project_code, resource_id, segment_ordinal) PK'
UNION ALL SELECT 'fact_evm', 'clean_tracking_evm WITH reporting_date = status_date (or user-selected reporting rule)', '(project_code, reporting_date, tracking_label) PK'
UNION ALL SELECT 'fact_risk', 'clean_risk_analysis WHERE activity_id > 0 AND NOT is_project_summary AND activity_exists_in_baseline', '(project_code, activity_id) PK';

-- ============================================================
-- TASK 7: OVERALL VALIDATION VERDICT
-- ============================================================
\echo ''
\echo '=== TASK 7: VALIDATION VERDICT SUMMARY ==='

WITH checks AS (
    SELECT
        -- Row count preservation
        (SELECT count(*) FROM public.projects_master) AS raw_master,
        (SELECT count(*) FROM clean.clean_projects_master) AS clean_master,
        (SELECT count(*) FROM public.baseline_schedule) AS raw_baseline,
        (SELECT count(*) FROM clean.clean_baseline_schedule) AS clean_baseline,
        (SELECT count(*) FROM public.risk_analysis) AS raw_risk,
        (SELECT count(*) FROM clean.clean_risk_analysis) AS clean_risk,
        (SELECT count(*) FROM public.resources) AS raw_resources,
        (SELECT count(*) FROM clean.clean_resources) AS clean_resources,
        (SELECT count(*) FROM public.tracking_evm) AS raw_tracking,
        (SELECT count(*) FROM clean.clean_tracking_evm) AS clean_tracking,
        -- Project coverage
        (SELECT count(*) FROM clean.clean_baseline_schedule WHERE NOT project_exists_in_master) AS baseline_unmatched,
        (SELECT count(*) FROM clean.clean_risk_analysis WHERE NOT project_exists_in_master) AS risk_unmatched,
        (SELECT count(*) FROM clean.clean_resources WHERE NOT project_exists_in_master) AS resources_unmatched,
        (SELECT count(*) FROM clean.clean_resource_activity_assignments WHERE NOT project_exists_in_master) AS assignments_unmatched,
        (SELECT count(*) FROM clean.clean_tracking_evm WHERE NOT project_exists_in_master) AS evm_unmatched,
        -- Duplicates
        (SELECT count(*) FROM clean.clean_baseline_schedule WHERE activity_id > 0 GROUP BY project_code, activity_id HAVING count(*) > 1) AS baseline_dup_pairs,
        (SELECT count(*) FROM clean.clean_risk_analysis WHERE duplicate_activity_id) AS risk_dup_copies,
        (SELECT count(*) FROM clean.clean_resources WHERE is_duplicate_resource_id) AS resource_dup_ids,
        (SELECT count(*) FROM clean.clean_resource_activity_assignments GROUP BY project_code, resource_id, segment_ordinal HAVING count(*) > 1) AS assignment_dup_keys,
        (SELECT count(*) FROM clean.clean_tracking_evm WHERE is_duplicate_copy) AS evm_dup_copies,
        -- Financial
        (SELECT count(*) FROM clean.clean_projects_master WHERE budget_at_completion IS NOT NULL) AS master_with_bac,
        (SELECT count(DISTINCT project_code) FROM clean.clean_baseline_schedule WHERE activity_id > 0 AND total_cost IS NOT NULL) AS baseline_with_cost,
        -- EVM formula
        (SELECT count(*) FROM clean.clean_tracking_evm WHERE NOT sv_formula_ok) AS sv_fail,
        (SELECT count(*) FROM clean.clean_tracking_evm WHERE NOT spi_formula_ok) AS spi_fail,
        (SELECT count(*) FROM clean.clean_tracking_evm WHERE NOT cv_formula_ok) AS cv_fail,
        (SELECT count(*) FROM clean.clean_tracking_evm WHERE NOT cpi_formula_ok) AS cpi_fail
)
SELECT
    CASE
        WHEN raw_master = clean_master
         AND raw_baseline = clean_baseline
         AND raw_risk = clean_risk
         AND raw_resources = clean_resources
         AND raw_tracking = clean_tracking
         AND baseline_unmatched = 0
         AND risk_unmatched = 0
         AND resources_unmatched = 0
         AND assignments_unmatched = 0
         AND evm_unmatched = 0
         AND baseline_dup_pairs = 0
         AND risk_dup_copies = 0  -- retained, flagged
         AND resource_dup_ids = 0
         AND assignment_dup_keys = 0
         AND evm_dup_copies = 0  -- retained, flagged
         AND sv_fail = 0
         AND spi_fail = 0
         AND cv_fail = 0
         AND cpi_fail = 0
        THEN 'PHASE 7 INTEGRATED VALIDATION PASSED'
        ELSE 'PHASE 7 INTEGRATED VALIDATION FAILED - SEE DETAILS ABOVE'
    END AS overall_verdict,
    raw_master, clean_master,
    raw_baseline, clean_baseline,
    raw_risk, clean_risk,
    raw_resources, clean_resources,
    raw_tracking, clean_tracking,
    baseline_unmatched, risk_unmatched, resources_unmatched, assignments_unmatched, evm_unmatched,
    baseline_dup_pairs, risk_dup_copies, resource_dup_ids, assignment_dup_keys, evm_dup_copies,
    master_with_bac, baseline_with_cost,
    sv_fail, spi_fail, cv_fail, cpi_fail
FROM checks;

\echo ''
\echo '============================================================'
\echo 'Note: Documented exceptions (not failures):'
\echo '  - 125 master projects have no resources (by design)'
\echo '  - 159 master projects have no resource assignments'
\echo '  - 114 master projects have no EVM tracking'
\echo '  - 2 master projects missing from Baseline/Risk (C2024-03, C2024-04)'
\echo '  - 225 Baseline project summary rows (activity_id=0)'
\echo '  - 224 Risk project summary rows (activity_id=0)'
\echo '  - 24 Baseline null activity_id rows (C2018-08, C2025-02, C2025-15, C2025-16)'
\echo '  - 1 Baseline duplicate activity pair (C2023-12 id 89)'
\echo '  - 2 Risk duplicate pairs (C2023-12 id 89, C2023-13 id 244)'
\echo '  - 3 Risk unmatched activities (C2023-01 id 100, C2023-11 Siemens, C2025-04 id 1)'
\echo '  - 1 Resource blank summary row (C2016-42)'
\echo '  - 1 Resource assignment name mismatch (C2016-42 id 8)'
\echo '  - 22 EVM duplicate copies (C2019-08 Blank Label)'
\echo '  - 157 projects with baseline_cost > BAC (investigate, not force)'
\echo '  - 78 projects with EVM AC > BAC (investigate, not force)'
\echo '============================================================'
