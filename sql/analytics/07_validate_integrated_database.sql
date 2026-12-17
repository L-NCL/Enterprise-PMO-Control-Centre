-- ============================================================
-- PHASE 7: VALIDATE INTEGRATED DATABASE
-- Read-only validation report with PASS/FAIL verdict
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off
\echo '============================================================'
\echo 'PHASE 7 VALIDATE INTEGRATED DATABASE'
\echo '============================================================'

-- ------------------------------------------------------------
-- SECTION 1: RECORD COUNTS AND ROW-HASH CHECKSUMS
-- ------------------------------------------------------------
\echo ''
\echo '=== 1. RECORD COUNTS AND CHECKSUMS ==='

WITH counts AS (
    SELECT 'public.projects_master' AS source, count(*) AS raw_rows
    FROM public.projects_master
    UNION ALL SELECT 'clean.clean_projects_master', count(*) FROM clean.clean_projects_master
    UNION ALL SELECT 'public.baseline_schedule', count(*) FROM public.baseline_schedule
    UNION ALL SELECT 'clean.clean_baseline_schedule', count(*) FROM clean.clean_baseline_schedule
    UNION ALL SELECT 'public.risk_analysis', count(*) FROM public.risk_analysis
    UNION ALL SELECT 'clean.clean_risk_analysis', count(*) FROM clean.clean_risk_analysis
    UNION ALL SELECT 'public.resources', count(*) FROM public.resources
    UNION ALL SELECT 'clean.clean_resources', count(*) FROM clean.clean_resources
    UNION ALL SELECT 'public.tracking_evm', count(*) FROM public.tracking_evm
    UNION ALL SELECT 'clean.clean_tracking_evm', count(*) FROM clean.clean_tracking_evm
)
SELECT source, raw_rows FROM counts ORDER BY 1;

\echo '--- Row-hash checksums ---'
WITH hashes AS (
    SELECT 'projects_master' AS table_name,
           (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.projects_master r) AS raw_hash,
           (SELECT md5(string_agg(md5(t::text), '' ORDER BY md5(t::text))) FROM clean.clean_projects_master t) AS clean_hash
    UNION ALL SELECT 'baseline_schedule',
           (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.baseline_schedule r),
           (SELECT md5(string_agg(md5(t::text), '' ORDER BY md5(t::text))) FROM clean.clean_baseline_schedule t)
    UNION ALL SELECT 'risk_analysis',
           (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.risk_analysis r),
           (SELECT md5(string_agg(row_hash, '' ORDER BY row_hash)) FROM clean.clean_risk_analysis)
    UNION ALL SELECT 'resources',
           (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.resources r),
           (SELECT md5(string_agg(row_hash, '' ORDER BY row_hash)) FROM clean.clean_resources)
    UNION ALL SELECT 'tracking_evm',
           (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.tracking_evm r),
           (SELECT md5(string_agg(row_hash, '' ORDER BY row_hash)) FROM clean.clean_tracking_evm)
)
SELECT table_name, raw_hash, clean_hash, raw_hash = clean_hash AS match
FROM hashes;

-- ------------------------------------------------------------
-- SECTION 2: PROJECT COVERAGE ACROSS ALL DATASETS
-- ------------------------------------------------------------
\echo ''
\echo '=== 2. PROJECT COVERAGE ==='

SELECT
    (SELECT count(*) FROM clean.clean_projects_master) AS master_projects,
    (SELECT count(DISTINCT project_code) FROM clean.clean_baseline_schedule) AS baseline_projects,
    (SELECT count(DISTINCT project_code) FROM clean.clean_risk_analysis) AS risk_projects,
    (SELECT count(DISTINCT project_code) FROM clean.clean_resources) AS resource_projects,
    (SELECT count(DISTINCT project_code) FROM clean.clean_resource_activity_assignments) AS assignment_projects,
    (SELECT count(DISTINCT project_code) FROM clean.clean_tracking_evm) AS evm_projects;

\echo '--- Missing from each child (master projects not represented) ---'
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

\echo '--- Unmatched project codes (should be 0) ---'
SELECT 'baseline_schedule' AS dataset, count(*)
FROM clean.clean_baseline_schedule bs
WHERE NOT EXISTS (SELECT 1 FROM clean.clean_projects_master pm WHERE pm.project_code = bs.project_code)
UNION ALL SELECT 'risk_analysis', count(*) FROM clean.clean_risk_analysis WHERE NOT project_exists_in_master
UNION ALL SELECT 'resources', count(*) FROM clean.clean_resources WHERE NOT project_exists_in_master
UNION ALL SELECT 'resource_assignments', count(*)
FROM clean.clean_resource_activity_assignments ra
WHERE NOT EXISTS (SELECT 1 FROM clean.clean_projects_master pm WHERE pm.project_code = ra.project_code)
UNION ALL SELECT 'tracking_evm', count(*) FROM clean.clean_tracking_evm WHERE NOT project_exists_in_master;

\echo '--- Duplicate project codes in master (should be 0) ---'
SELECT project_code, count(*) FROM clean.clean_projects_master GROUP BY project_code HAVING count(*) > 1;

-- ------------------------------------------------------------
-- SECTION 3: ACTIVITY AND RESOURCE RELATIONSHIPS
-- ------------------------------------------------------------
\echo ''
\echo '=== 3. ACTIVITY AND RESOURCE RELATIONSHIPS ==='

\echo '--- Baseline activity grain ---'
SELECT
    count(*) AS total_rows,
    count(*) FILTER (WHERE activity_id = 0) AS project_summaries_zero,
    count(*) FILTER (WHERE activity_id IS NULL) AS null_activity_id,
    count(DISTINCT (project_code, activity_id)) FILTER (WHERE activity_id > 0) AS distinct_regular_activities
FROM clean.clean_baseline_schedule;

\echo '--- Baseline duplicate (project_code, activity_id) pairs ---'
SELECT project_code, activity_id, count(*) AS rows
FROM clean.clean_baseline_schedule
WHERE activity_id > 0
GROUP BY project_code, activity_id
HAVING count(*) > 1
ORDER BY project_code, activity_id;

\echo '--- Risk activity grain ---'
SELECT
    count(*) AS total_rows,
    count(*) FILTER (WHERE is_project_summary) AS project_summaries,
    count(DISTINCT (project_code, activity_id)) FILTER (WHERE activity_id > 0) AS distinct_regular_activities,
    count(*) FILTER (WHERE NOT activity_exists_in_baseline AND activity_id > 0) AS unmatched_activities,
    count(*) FILTER (WHERE is_duplicate) AS duplicate_copies
FROM clean.clean_risk_analysis;

\echo '--- Risk unmatched activities ---'
SELECT project_code, activity_id, activity_name, activity_exists_in_baseline
FROM clean.clean_risk_analysis
WHERE NOT activity_exists_in_baseline AND activity_id > 0
ORDER BY project_code, activity_id;

\echo '--- Risk duplicate activities ---'
SELECT project_code, activity_id, activity_name, is_duplicate
FROM clean.clean_risk_analysis
WHERE is_duplicate
ORDER BY project_code, activity_id;

\echo '--- Assignment grain ---'
SELECT
    count(*) AS total_segments,
    count(DISTINCT (project_code, resource_id, segment_ordinal)) AS distinct_keys,
    count(DISTINCT (project_code, activity_id)) FILTER (WHERE activity_id IS NOT NULL) AS distinct_project_activity,
    count(*) FILTER (WHERE activity_id IS NULL) AS missing_activity_id,
    count(*) FILTER (WHERE activity_exists_in_baseline) AS matched_baseline,
    count(*) FILTER (WHERE NOT activity_exists_in_baseline) AS unmatched_baseline
FROM clean.clean_resource_activity_assignments;

\echo '--- Assignment parse status ---'
SELECT assignment_parse_status, count(*) FROM clean.clean_resource_activity_assignments GROUP BY 1 ORDER BY 1;

\echo '--- Project-activity pairs with >1 resource ---'
SELECT count(*) AS pairs_with_multiple_resources
FROM (
    SELECT project_code, activity_id
    FROM clean.clean_resource_activity_assignments
    WHERE activity_id IS NOT NULL
    GROUP BY project_code, activity_id
    HAVING count(DISTINCT resource_id) > 1
) t;

\echo '--- Resource grain ---'
SELECT
    count(*) AS total_resources,
    count(DISTINCT project_code) AS projects,
    count(*) FILTER (WHERE resource_id IS NOT NULL) AS numeric_ids,
    count(*) FILTER (WHERE missing_resource_id) AS missing_ids,
    count(*) FILTER (WHERE is_duplicate_resource_id) AS duplicate_ids,
    count(*) FILTER (WHERE is_blank_summary_row) AS blank_summary
FROM clean.clean_resources;

\echo '--- Resources with/without assignments ---'
SELECT
    count(*) FILTER (WHERE has_assignments) AS with_assignments,
    count(*) FILTER (WHERE NOT has_assignments) AS without_assignments
FROM clean.clean_resources;

\echo '--- Assignment quantities ---'
SELECT
    count(*) FILTER (WHERE allocation_quantity IS NULL) AS bare_id_null,
    count(*) FILTER (WHERE allocation_quantity = 0) AS zero_qty,
    count(*) FILTER (WHERE allocation_quantity > 0) AS positive_qty,
    min(allocation_quantity) AS min_qty,
    max(allocation_quantity) AS max_qty
FROM clean.clean_resource_activity_assignments;

\echo '--- Assignment name mismatch ---'
SELECT project_code, resource_id, resource_name, assignment_raw, resource_name_in_assignment
FROM clean.clean_resource_activity_assignments
WHERE assignment_name_mismatch
ORDER BY project_code, resource_id, segment_ordinal;

-- ------------------------------------------------------------
-- SECTION 4: DUPLICATE AND ORPHAN FINDINGS
-- ------------------------------------------------------------
\echo ''
\echo '=== 4. DUPLICATE AND ORPHAN RECORD FINDINGS ==='

\echo '--- EVM record summary ---'
SELECT
    count(*) AS total_rows,
    count(DISTINCT project_code) AS projects,
    count(*) FILTER (WHERE record_type = 'Tracking Period') AS tracking_period,
    count(*) FILTER (WHERE record_type = 'Actual Schedule') AS actual_schedule,
    count(*) FILTER (WHERE record_type = 'Blank Label') AS blank_label,
    count(*) FILTER (WHERE is_incomplete_record) AS incomplete,
    count(*) FILTER (WHERE is_duplicate_copy) AS duplicate_copies
FROM clean.clean_tracking_evm;

\echo '--- EVM duplicate snapshot details ---'
SELECT project_code, status_date, tracking_label, duplicate_group_size, count(*) AS copies
FROM clean.clean_tracking_evm
WHERE duplicate_group_size > 1
GROUP BY project_code, status_date, tracking_label, duplicate_group_size
ORDER BY project_code, status_date;

\echo '--- EVM date consistency ---'
SELECT
    count(*) FILTER (WHERE start_after_status) AS start_after_status,
    count(*) FILTER (WHERE es_after_status) AS es_after_status,
    count(*) FILTER (WHERE eact_before_status) AS eact_before_status
FROM clean.clean_tracking_evm;

\echo '--- Projects with multiple EVM snapshots ---'
SELECT project_code, count(*) AS snapshots
FROM clean.clean_tracking_evm
GROUP BY project_code
ORDER BY snapshots DESC;

-- ------------------------------------------------------------
-- SECTION 5: FINANCIAL RECONCILIATION
-- ------------------------------------------------------------
\echo ''
\echo '=== 5. FINANCIAL RECONCILIATION ==='

\echo '--- Master BAC ---'
SELECT
    count(*) AS master_projects,
    count(budget_at_completion) AS with_bac,
    sum(budget_at_completion) AS total_bac
FROM clean.clean_projects_master;

\echo '--- Baseline activity cost ---'
SELECT
    count(DISTINCT project_code) AS projects_with_baseline,
    count(*) FILTER (WHERE total_cost > 0) AS activities_with_cost,
    count(*) FILTER (WHERE total_cost = 0) AS zero_cost,
    sum(total_cost) AS total_baseline_cost
FROM clean.clean_baseline_schedule
WHERE activity_id > 0;

\echo '--- Baseline cost vs BAC ---'
WITH base_cost AS (
    SELECT project_code, sum(total_cost) AS baseline_total_cost
    FROM clean.clean_baseline_schedule
    WHERE activity_id > 0 AND total_cost IS NOT NULL
    GROUP BY project_code
)
SELECT
    CASE
        WHEN pm.budget_at_completion IS NULL THEN 'no_bac'
        WHEN bc.baseline_total_cost IS NULL THEN 'no_baseline_cost'
        WHEN bc.baseline_total_cost > pm.budget_at_completion THEN 'baseline_gt_bac'
        WHEN bc.baseline_total_cost = pm.budget_at_completion THEN 'equal'
        ELSE 'baseline_lt_bac'
    END AS comparison,
    count(*) AS projects,
    min(round(bc.baseline_total_cost / pm.budget_at_completion, 2)) AS min_ratio,
    max(round(bc.baseline_total_cost / pm.budget_at_completion, 2)) AS max_ratio
FROM clean.clean_projects_master pm
LEFT JOIN base_cost bc ON bc.project_code = pm.project_code
GROUP BY 1 ORDER BY 1;

\echo '--- Resource cost ---'
SELECT
    count(DISTINCT project_code) AS projects_with_resource_cost,
    sum(total_cost_value) FILTER (WHERE total_cost_value IS NOT NULL) AS total_resource_cost
FROM clean.clean_resources;

\echo '--- Resource cost vs BAC ---'
WITH res_cost AS (
    SELECT project_code, sum(total_cost_value) AS resource_total_cost
    FROM clean.clean_resources
    WHERE total_cost_value IS NOT NULL
    GROUP BY project_code
)
SELECT
    CASE
        WHEN pm.budget_at_completion IS NULL THEN 'no_bac'
        WHEN rc.resource_total_cost IS NULL THEN 'no_resource_cost'
        WHEN rc.resource_total_cost > pm.budget_at_completion THEN 'resource_gt_bac'
        WHEN rc.resource_total_cost = pm.budget_at_completion THEN 'equal'
        ELSE 'resource_lt_bac'
    END AS comparison,
    count(*) AS projects
FROM clean.clean_projects_master pm
LEFT JOIN res_cost rc ON rc.project_code = pm.project_code
GROUP BY 1 ORDER BY 1;

\echo '--- EVM latest snapshot ---'
WITH latest AS (
    SELECT DISTINCT ON (te.project_code)
        te.project_code, te.status_date, te.planned_value_pv AS pv, te.earned_value_ev AS ev, te.actual_cost_ac AS ac, pm.budget_at_completion AS bac
    FROM clean.clean_tracking_evm te
    JOIN clean.clean_projects_master pm ON pm.project_code = te.project_code
    WHERE te.record_type = 'Tracking Period'
    ORDER BY te.project_code, te.status_date DESC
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

\echo '--- All EVM aggregates ---'
SELECT
    sum(planned_value_pv) AS total_pv_all,
    sum(earned_value_ev) AS total_ev_all,
    sum(actual_cost_ac) AS total_ac_all
FROM clean.clean_tracking_evm;

\echo '--- Baseline cost distribution ---'
SELECT
    percentile_cont(0.5) WITHIN GROUP (ORDER BY total_cost) AS median_cost,
    min(total_cost) AS min_cost,
    max(total_cost) AS max_cost,
    count(*) FILTER (WHERE total_cost = 0) AS zero_count
FROM clean.clean_baseline_schedule
WHERE activity_id > 0 AND total_cost IS NOT NULL;

-- ------------------------------------------------------------
-- SECTION 6: EVM INTEGRATION
-- ------------------------------------------------------------
\echo ''
\echo '=== 6. EVM INTEGRATION ==='

\echo '--- Formula validation ---'
SELECT
    count(*) FILTER (WHERE NOT sv_formula_ok) AS sv_fail,
    count(*) FILTER (WHERE NOT spi_formula_ok) AS spi_fail,
    count(*) FILTER (WHERE NOT cv_formula_ok) AS cv_fail,
    count(*) FILTER (WHERE NOT cpi_formula_ok) AS cpi_fail,
    count(*) FILTER (WHERE cpi_formula_ok IS NULL) AS cpi_undefined
FROM clean.clean_tracking_evm;

\echo '--- SV(t) formula ---'
SELECT
    count(*) AS total,
    count(*) FILTER (WHERE svt_match) AS ok,
    count(*) FILTER (WHERE NOT svt_match) AS mismatch
FROM clean.clean_tracking_evm;

\echo '--- EVM grain ---'
SELECT
    count(*) AS total_snapshots,
    count(DISTINCT (project_code, status_date, tracking_label)) AS distinct_project_date_label,
    count(*) - count(DISTINCT (project_code, status_date, tracking_label)) AS duplicate_snapshots
FROM clean.clean_tracking_evm;

-- ------------------------------------------------------------
-- SECTION 7: DATA GRAIN DOCUMENTATION
-- ------------------------------------------------------------
\echo ''
\echo '=== 7. DATA GRAIN DOCUMENTATION ==='

SELECT table_name, grain, rows FROM (
    VALUES
    ('clean_projects_master', '1 row per project', 231),
    ('clean_baseline_schedule', '1 row per activity (+ 225 project summaries activity_id=0, 24 null activity_id, 1 dup pair C2023-12 id 89)', 25647),
    ('clean_risk_analysis', '1 row per activity (+ 224 project summaries, 3 unmatched, 2 dup pairs)', 25626),
    ('clean_resources', '1 row per resource (+ 1 blank summary, 17 missing types, 107 unclassified availability)', 808),
    ('clean_resource_activity_assignments', '1 row per assignment segment (883 project-activity pairs with >1 resource)', 5326),
    ('clean_tracking_evm', '1 row per tracking snapshot (1516 distinct project-status_date-label, 22 dup copies C2019-08)', 1564)
) AS t(table_name, grain, rows);

\echo '--- Join duplication risk ---'
WITH base AS (
    SELECT project_code, count(*) AS activity_rows
    FROM clean.clean_baseline_schedule
    WHERE activity_id > 0
    GROUP BY project_code
)
SELECT 'baseline->master' AS join_path,
       count(*) AS projects,
       min(activity_rows) AS min_activities_per_project,
       max(activity_rows) AS max_activities_per_project,
       sum(activity_rows) AS total_activity_rows
FROM base;

SELECT 'assignments->baseline' AS join_path,
       count(DISTINCT (project_code, activity_id)) FILTER (WHERE activity_id IS NOT NULL) AS distinct_assign_activity_pairs,
       count(*) FILTER (WHERE activity_id IS NOT NULL) AS assignment_segments,
       count(*) FILTER (WHERE activity_id IS NOT NULL) - count(DISTINCT (project_code, activity_id)) FILTER (WHERE activity_id IS NOT NULL) AS extra_rows_if_joined_to_activity
FROM clean.clean_resource_activity_assignments;

-- ------------------------------------------------------------
-- SECTION 8: POWER BI READINESS ASSESSMENT
-- ------------------------------------------------------------
\echo ''
\echo '=== 8. POWER BI READINESS ASSESSMENT ==='

\echo '--- Recommended star schema ---'
SELECT 'dim_project' AS table_name,
       'clean_projects_master (231 rows, project_code PK)' AS source,
       'project_code' AS pk,
       'budget_at_completion, actual_cost, project_authenticity, tracking_authenticity, network metrics, EVM profile metrics' AS key_measures
UNION ALL SELECT 'dim_activity',
       'clean_baseline_schedule WHERE activity_id > 0 (deduped on project_code, activity_id)',
       '(project_code, activity_id)',
       'duration_days, resource_demand, total_cost, WBS, predecessors, successors'
UNION ALL SELECT 'dim_resource',
       'clean_resources WHERE NOT is_blank_summary_row AND NOT is_unidentified_row (807 rows)',
       '(project_code, resource_id)',
       'resource_type, availability_class, availability_capacity, cost_use_value, cost_unit_value, total_cost_value'
UNION ALL SELECT 'fact_assignment',
       'clean_resource_activity_assignments (5326 rows)',
       '(project_code, resource_id, segment_ordinal)',
       'activity_id, allocation_quantity, allocation_unit_marker, assignment_parse_status'
UNION ALL SELECT 'fact_evm',
       'clean_tracking_evm + reporting_date dimension (user selects reporting-date rule)',
       '(project_code, reporting_date, tracking_label)',
       'planned_value_pv, earned_value_ev, actual_cost_ac, sv_calc, spi, cost_variance_cv, cpi, eact_es_pf_1, earned_schedule_es, status_date, is_actual_schedule, duplicate flags'
UNION ALL SELECT 'fact_risk',
       'clean_risk_analysis WHERE activity_id > 0 AND NOT is_project_summary AND activity_exists_in_baseline (deduped)',
       '(project_code, activity_id)',
       'duration_hours, optimistic_pct, most_probable_pct, pessimistic_pct, profile_type, baseline_duration_days';

\echo '--- Key join warnings ---'
SELECT 'baseline -> master' AS join, 'many-to-one; aggregates BAC if not pre-aggregated' AS warning
UNION ALL SELECT 'risk -> baseline', 'activity grain aligns; 3 unmatched activities need filtering'
UNION ALL SELECT 'assignments -> baseline', 'many-to-one; duplicates activity rows if joined at resource level'
UNION ALL SELECT 'EVM -> master', 'many-to-one; requires latest-snapshot or date-filtered aggregation'
UNION ALL SELECT 'EVM -> baseline', 'different grain (snapshot vs activity); join via project_code only';

-- ------------------------------------------------------------
-- SECTION 9: OUTSTANDING ISSUES
-- ------------------------------------------------------------
\echo ''
\echo '=== 9. OUTSTANDING ISSUES REQUIRING INVESTIGATION ==='

\echo '--- Projects with baseline_cost >> BAC (top 10) ---'
WITH base_cost AS (
    SELECT project_code, sum(total_cost) AS baseline_total_cost
    FROM clean.clean_baseline_schedule
    WHERE activity_id > 0 AND total_cost IS NOT NULL
    GROUP BY project_code
)
SELECT pm.project_code, pm.budget_at_completion AS bac, bc.baseline_total_cost,
       round(bc.baseline_total_cost / pm.budget_at_completion, 2) AS ratio
FROM clean.clean_projects_master pm
JOIN base_cost bc ON bc.project_code = pm.project_code
WHERE pm.budget_at_completion IS NOT NULL
  AND bc.baseline_total_cost > pm.budget_at_completion * 1.5
ORDER BY ratio DESC LIMIT 10;

\echo '--- Projects with EVM AC > BAC (latest snapshot) ---'
WITH latest AS (
    SELECT DISTINCT ON (te.project_code)
        te.project_code, te.status_date, te.actual_cost_ac AS ac, pm.budget_at_completion AS bac
    FROM clean.clean_tracking_evm te
    JOIN clean.clean_projects_master pm ON pm.project_code = te.project_code
    WHERE te.record_type = 'Tracking Period'
    ORDER BY te.project_code, te.status_date DESC
)
SELECT project_code, ac, bac, round(ac/bac, 2) AS ratio
FROM latest
WHERE ac IS NOT NULL AND bac IS NOT NULL AND ac > bac
ORDER BY ratio DESC;

\echo '--- EVM date anomalies ---'
SELECT project_code, count(*) AS es_after_status
FROM clean.clean_tracking_evm WHERE es_after_status GROUP BY project_code ORDER BY 2 DESC;

SELECT project_code, count(*) AS eact_before_status
FROM clean.clean_tracking_evm WHERE eact_before_status GROUP BY project_code ORDER BY 2 DESC;

\echo '--- Unmatched activities ---'
SELECT 'Risk C2023-01 id 100' AS detail UNION ALL
SELECT 'Risk C2023-11 blank id Siemens' UNION ALL
SELECT 'Risk C2025-04 id 1';

\echo '--- Duplicate records retained ---'
SELECT 'Baseline: C2023-12 id 89 (2 rows)' AS detail UNION ALL
SELECT 'Risk: C2023-12 id 89, C2023-13 id 244 (2 pairs)' UNION ALL
SELECT 'EVM: C2019-08 Blank Label (22 copies)';

-- ------------------------------------------------------------
-- SECTION 10: FINAL VERDICT
-- ------------------------------------------------------------
\echo ''
\echo '=== 10. FINAL VERDICT ==='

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
        (SELECT count(*) FROM clean.clean_baseline_schedule bs WHERE NOT EXISTS (SELECT 1 FROM clean.clean_projects_master pm WHERE pm.project_code = bs.project_code)) AS baseline_unmatched,
        (SELECT count(*) FROM clean.clean_risk_analysis WHERE NOT project_exists_in_master) AS risk_unmatched,
        (SELECT count(*) FROM clean.clean_resources WHERE NOT project_exists_in_master) AS resources_unmatched,
        (SELECT count(*) FROM clean.clean_resource_activity_assignments ra WHERE NOT EXISTS (SELECT 1 FROM clean.clean_projects_master pm WHERE pm.project_code = ra.project_code)) AS assignments_unmatched,
        (SELECT count(*) FROM clean.clean_tracking_evm WHERE NOT project_exists_in_master) AS evm_unmatched,
        -- Duplicates (error-level)
        (SELECT count(*) FROM clean.clean_baseline_schedule WHERE activity_id > 0 GROUP BY project_code, activity_id HAVING count(*) > 1) AS baseline_dup_pairs,
        (SELECT count(*) FROM clean.clean_resources WHERE is_duplicate_resource_id) AS resource_dup_ids,
        (SELECT count(*) FROM clean.clean_resource_activity_assignments GROUP BY project_code, resource_id, segment_ordinal HAVING count(*) > 1) AS assignment_dup_keys,
        -- Formula validation (error-level)
        (SELECT count(*) FROM clean.clean_tracking_evm WHERE NOT sv_formula_ok) AS sv_fail,
        (SELECT count(*) FROM clean.clean_tracking_evm WHERE NOT spi_formula_ok) AS spi_fail,
        (SELECT count(*) FROM clean.clean_tracking_evm WHERE NOT cv_formula_ok) AS cv_fail,
        (SELECT count(*) FROM clean.clean_tracking_evm WHERE NOT cpi_formula_ok) AS cpi_fail,
        -- Checksums (row_hash only exists in risk_analysis, resources, tracking_evm)
        (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.projects_master r) AS raw_master_hash,
        (SELECT md5(string_agg(md5(t::text), '' ORDER BY md5(t::text))) FROM clean.clean_projects_master t) AS clean_master_hash,
        (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.baseline_schedule r) AS raw_baseline_hash,
        (SELECT md5(string_agg(md5(t::text), '' ORDER BY md5(t::text))) FROM clean.clean_baseline_schedule t) AS clean_baseline_hash,
        (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.risk_analysis r) AS raw_risk_hash,
        (SELECT md5(string_agg(row_hash, '' ORDER BY row_hash)) FROM clean.clean_risk_analysis) AS clean_risk_hash,
        (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.resources r) AS raw_resources_hash,
        (SELECT md5(string_agg(row_hash, '' ORDER BY row_hash)) FROM clean.clean_resources) AS clean_resources_hash,
        (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.tracking_evm r) AS raw_tracking_hash,
        (SELECT md5(string_agg(row_hash, '' ORDER BY row_hash)) FROM clean.clean_tracking_evm) AS clean_tracking_hash
)
SELECT
    CASE
        WHEN raw_master = clean_master
         AND raw_baseline = clean_baseline
         AND raw_risk = clean_risk
         AND raw_resources = clean_resources
         AND raw_tracking = clean_tracking
         AND raw_master_hash = clean_master_hash
         AND raw_baseline_hash = clean_baseline_hash
         AND raw_risk_hash = clean_risk_hash
         AND raw_resources_hash = clean_resources_hash
         AND raw_tracking_hash = clean_tracking_hash
         AND baseline_unmatched = 0
         AND risk_unmatched = 0
         AND resources_unmatched = 0
         AND assignments_unmatched = 0
         AND evm_unmatched = 0
         AND baseline_dup_pairs = 0
         AND resource_dup_ids = 0
         AND assignment_dup_keys = 0
         AND sv_fail = 0
         AND spi_fail = 0
         AND cv_fail = 0
         AND cpi_fail = 0
        THEN 'PHASE 7 VALIDATE INTEGRATED DATABASE: PASSED'
        ELSE 'PHASE 7 VALIDATE INTEGRATED DATABASE: FAILED'
    END AS verdict,
    raw_master, clean_master, raw_baseline, clean_baseline, raw_risk, clean_risk, raw_resources, clean_resources, raw_tracking, clean_tracking,
    baseline_unmatched, risk_unmatched, resources_unmatched, assignments_unmatched, evm_unmatched,
    baseline_dup_pairs, resource_dup_ids, assignment_dup_keys,
    sv_fail, spi_fail, cv_fail, cpi_fail,
    raw_master_hash = clean_master_hash AS master_checksum_ok,
    raw_baseline_hash = clean_baseline_hash AS baseline_checksum_ok,
    raw_risk_hash = clean_risk_hash AS risk_checksum_ok,
    raw_resources_hash = clean_resources_hash AS resources_checksum_ok,
    raw_tracking_hash = clean_tracking_hash AS tracking_checksum_ok
FROM checks;

\echo ''
\echo '============================================================'
\echo 'DOCUMENTED EXCEPTIONS (not failures):'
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
