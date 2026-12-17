-- ============================================================
-- PHASE 7: INTEGRATED VALIDATION AUDIT
-- Idempotent insert of all anomalies into audit.audit_cleaning_log
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off

-- ------------------------------------------------------------
-- 1. Project coverage audit
-- ------------------------------------------------------------
DELETE FROM audit.audit_cleaning_log
WHERE table_name IN ('baseline_schedule', 'risk_analysis', 'resources', 'resource_activity_assignments', 'tracking_evm')
  AND rule_applied LIKE 'Phase 7 integrated:%';

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'baseline_schedule', 'project_code', 'project_exists_in_master', bs.project_code,
    'missing from master', 'unmatched',
    'Phase 7 integrated: project in baseline but not in master',
    'ERROR'
FROM clean.clean_baseline_schedule bs
WHERE NOT EXISTS (SELECT 1 FROM clean.clean_projects_master pm WHERE pm.project_code = bs.project_code)
UNION ALL
SELECT
    'risk_analysis', 'project_code', 'project_exists_in_master', project_code,
    'missing from master', 'unmatched',
    'Phase 7 integrated: project in risk but not in master',
    'ERROR'
FROM clean.clean_risk_analysis WHERE NOT project_exists_in_master
UNION ALL
SELECT
    'resources', 'project_code', 'project_exists_in_master', project_code,
    'missing from master', 'unmatched',
    'Phase 7 integrated: project in resources but not in master',
    'ERROR'
FROM clean.clean_resources WHERE NOT project_exists_in_master
UNION ALL
SELECT
    'resource_activity_assignments', 'project_code', 'project_exists_in_master', ra.project_code,
    'missing from master', 'unmatched',
    'Phase 7 integrated: project in assignments but not in master',
    'ERROR'
FROM clean.clean_resource_activity_assignments ra
WHERE NOT EXISTS (SELECT 1 FROM clean.clean_projects_master pm WHERE pm.project_code = ra.project_code)
UNION ALL
SELECT
    'tracking_evm', 'project_code', 'project_exists_in_master', project_code,
    'missing from master', 'unmatched',
    'Phase 7 integrated: project in EVM but not in master',
    'ERROR'
FROM clean.clean_tracking_evm WHERE NOT project_exists_in_master;

-- Master projects missing from child datasets (INFO, not errors)
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'baseline_schedule', 'project_code', 'project_exists_in_master', pm.project_code,
    'present in master', 'absent in baseline',
    'Phase 7 integrated: master project has no baseline schedule rows',
    'INFO'
FROM clean.clean_projects_master pm
WHERE NOT EXISTS (SELECT 1 FROM clean.clean_baseline_schedule bs WHERE bs.project_code = pm.project_code);

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis', 'project_code', 'project_exists_in_master', pm.project_code,
    'present in master', 'absent in risk',
    'Phase 7 integrated: master project has no risk analysis rows',
    'INFO'
FROM clean.clean_projects_master pm
WHERE NOT EXISTS (SELECT 1 FROM clean.clean_risk_analysis ra WHERE ra.project_code = pm.project_code);

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'project_code', 'project_exists_in_master', pm.project_code,
    'present in master', 'absent in resources',
    'Phase 7 integrated: master project has no resource rows',
    'INFO'
FROM clean.clean_projects_master pm
WHERE NOT EXISTS (SELECT 1 FROM clean.clean_resources r WHERE r.project_code = pm.project_code);

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resource_activity_assignments', 'project_code', 'project_exists_in_master', pm.project_code,
    'present in master', 'absent in assignments',
    'Phase 7 integrated: master project has no resource assignments',
    'INFO'
FROM clean.clean_projects_master pm
WHERE NOT EXISTS (SELECT 1 FROM clean.clean_resource_activity_assignments ra WHERE ra.project_code = pm.project_code);

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'tracking_evm', 'project_code', 'project_exists_in_master', pm.project_code,
    'present in master', 'absent in EVM',
    'Phase 7 integrated: master project has no EVM tracking rows',
    'INFO'
FROM clean.clean_projects_master pm
WHERE NOT EXISTS (SELECT 1 FROM clean.clean_tracking_evm te WHERE te.project_code = pm.project_code);

-- ------------------------------------------------------------
-- 2. Activity-level audit
-- ------------------------------------------------------------

-- Baseline duplicate activities
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'baseline_schedule', '(project_code, activity_id)', 'duplicate_activity_id', project_code,
    activity_id::text, count(*)::text || ' rows',
    'Phase 7 integrated: duplicate (project_code, activity_id) in baseline schedule',
    'WARNING'
FROM clean.clean_baseline_schedule
WHERE activity_id > 0
GROUP BY project_code, activity_id
HAVING count(*) > 1;

-- Baseline project summary rows (activity_id = 0)
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'baseline_schedule', 'activity_id', 'project_summary', project_code,
    '0', 'project summary row',
    'Phase 7 integrated: project summary row with activity_id=0 retained and flagged',
    'INFO'
FROM clean.clean_baseline_schedule
WHERE activity_id = 0;

-- Baseline null activity_id rows
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'baseline_schedule', 'activity_id', 'null_activity_id', project_code,
    'NULL', 'null activity_id',
    'Phase 7 integrated: null activity_id retained and flagged',
    'WARNING'
FROM clean.clean_baseline_schedule
WHERE activity_id IS NULL;

-- Risk unmatched activities
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis', 'activity_id', 'activity_exists_in_baseline', project_code,
    COALESCE(activity_id::text, '(null)'), 'unmatched',
    'Phase 7 integrated: risk activity not found in baseline schedule',
    'WARNING'
FROM clean.clean_risk_analysis
WHERE NOT activity_exists_in_baseline AND activity_id > 0;

-- Risk duplicate activities
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis', '(project_code, activity_id)', 'is_duplicate', project_code,
    activity_id::text, 'duplicate copy',
    'Phase 7 integrated: duplicate risk activity retained and flagged',
    'WARNING'
FROM clean.clean_risk_analysis
WHERE is_duplicate;

-- Risk project summaries
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis', 'activity_id', 'is_project_summary', project_code,
    '0', 'project summary',
    'Phase 7 integrated: risk project summary row retained and flagged',
    'INFO'
FROM clean.clean_risk_analysis
WHERE is_project_summary;

-- Assignment unmatched activities (should be zero)
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resource_activity_assignments', 'activity_id', 'activity_exists_in_baseline', project_code,
    COALESCE(activity_id::text, '(null)'), 'unmatched',
    'Phase 7 integrated: assignment activity not found in baseline schedule',
    'ERROR'
FROM clean.clean_resource_activity_assignments
WHERE NOT activity_exists_in_baseline;

-- Assignment grain: many resources per project-activity
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resource_activity_assignments', '(project_code, activity_id)', 'resources_per_activity', project_code,
    activity_id::text, count(DISTINCT resource_id)::text || ' resources',
    'Phase 7 integrated: multiple resources assigned to same activity (legitimate many-to-one)',
    'INFO'
FROM clean.clean_resource_activity_assignments
WHERE activity_id IS NOT NULL
GROUP BY project_code, activity_id
HAVING count(DISTINCT resource_id) > 1;

-- ------------------------------------------------------------
-- 3. Resource relationship audit
-- ------------------------------------------------------------

-- Resource duplicate IDs (should be zero)
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'resource_id', 'duplicate_resource_id', project_code,
    resource_id::text, count(*)::text || ' rows',
    'Phase 7 integrated: duplicate resource ID within project',
    'ERROR'
FROM clean.clean_resources
WHERE resource_id IS NOT NULL
GROUP BY project_code, resource_id
HAVING count(*) > 1;

-- Resource blank summary row
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', '*', 'is_blank_summary_row', project_code,
    'all fields blank except column_20', 'retained',
    'Phase 7 integrated: blank summary row from overflow retained and flagged',
    'WARNING'
FROM clean.clean_resources
WHERE is_blank_summary_row;

-- Assignment name mismatch
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resource_activity_assignments', 'resource_name_in_assignment', 'assignment_name_mismatch', project_code,
    resource_name_in_assignment, resource_name,
    'Phase 7 integrated: assignment resource name differs from owning resource name',
    'WARNING'
FROM clean.clean_resource_activity_assignments
WHERE assignment_name_mismatch;

-- Resources without assignments (INFO)
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'assigned_to_raw', 'has_assignments', project_code,
    'no assignment text', 'no assignments',
    'Phase 7 integrated: resource has no assignment text',
    'INFO'
FROM clean.clean_resources
WHERE NOT has_assignments;

-- ------------------------------------------------------------
-- 4. EVM integration audit
-- ------------------------------------------------------------

-- EVM date consistency flags
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'tracking_evm', 'earned_schedule_es / status_date', 'es_after_status', project_code,
    earned_schedule_es::text, status_date::text,
    'Phase 7 integrated: earned schedule date after status date',
    'WARNING'
FROM clean.clean_tracking_evm WHERE es_after_status;

-- EAC(t) before status date (uses eact_before_status flag; multiple EAC(t) date variants exist)
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'tracking_evm', 'eac_t_date_variants / status_date', 'eact_before_status', project_code,
    'EAC(t) before status', status_date::text,
    'Phase 7 integrated: EAC(t) date before status date',
    'WARNING'
FROM clean.clean_tracking_evm WHERE eact_before_status;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'tracking_evm', 'start_tracking_period / status_date', 'start_after_status', project_code,
    start_tracking_period::text, status_date::text,
    'Phase 7 integrated: start tracking period after status date',
    'WARNING'
FROM clean.clean_tracking_evm WHERE start_after_status;

-- EVM duplicate snapshots
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'tracking_evm', '(status_date, tracking_label)', 'is_duplicate_copy', project_code,
    status_date::text || ' ' || tracking_label, duplicate_group_size::text || ' copies',
    'Phase 7 integrated: duplicate EVM snapshot retained and flagged',
    'WARNING'
FROM clean.clean_tracking_evm WHERE is_duplicate_copy;

-- EVM incomplete records
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'tracking_evm', '*', 'is_incomplete_record', project_code,
    tracking_label, 'incomplete',
    'Phase 7 integrated: incomplete EVM record (missing key financials/dates)',
    'WARNING'
FROM clean.clean_tracking_evm WHERE is_incomplete_record;

-- EVM formula failures (should be zero)
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'tracking_evm', 'SV formula', 'sv_formula_ok', project_code,
    'SV=' || COALESCE(sv_calc::text,'NULL') || ' EV=' || COALESCE(earned_value_ev::text,'NULL') || ' PV=' || COALESCE(planned_value_pv::text,'NULL'),
    'FAIL',
    'Phase 7 integrated: SV formula validation failed',
    'ERROR'
FROM clean.clean_tracking_evm WHERE NOT sv_formula_ok;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'tracking_evm', 'SPI formula', 'spi_formula_ok', project_code,
    'SPI=' || COALESCE(spi::text,'NULL') || ' EV=' || COALESCE(earned_value_ev::text,'NULL') || ' PV=' || COALESCE(planned_value_pv::text,'NULL'),
    'FAIL',
    'Phase 7 integrated: SPI formula validation failed',
    'ERROR'
FROM clean.clean_tracking_evm WHERE NOT spi_formula_ok;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'tracking_evm', 'CV formula', 'cv_formula_ok', project_code,
    'CV=' || COALESCE(cost_variance_cv::text,'NULL') || ' EV=' || COALESCE(earned_value_ev::text,'NULL') || ' AC=' || COALESCE(actual_cost_ac::text,'NULL'),
    'FAIL',
    'Phase 7 integrated: CV formula validation failed',
    'ERROR'
FROM clean.clean_tracking_evm WHERE NOT cv_formula_ok;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'tracking_evm', 'CPI formula', 'cpi_formula_ok', project_code,
    'CPI=' || COALESCE(cpi::text,'NULL') || ' EV=' || COALESCE(earned_value_ev::text,'NULL') || ' AC=' || COALESCE(actual_cost_ac::text,'NULL'),
    'FAIL',
    'Phase 7 integrated: CPI formula validation failed',
    'ERROR'
FROM clean.clean_tracking_evm WHERE NOT cpi_formula_ok;

-- ------------------------------------------------------------
-- 5. Financial consistency audit
-- ------------------------------------------------------------

-- Baseline cost > BAC
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
WITH base_cost AS (
    SELECT project_code, sum(total_cost) AS baseline_total_cost
    FROM clean.clean_baseline_schedule
    WHERE activity_id > 0 AND total_cost IS NOT NULL
    GROUP BY project_code
)
SELECT
    'baseline_schedule', 'total_cost', 'baseline_vs_bac', pm.project_code,
    'baseline=' || bc.baseline_total_cost::text || ' bac=' || pm.budget_at_completion::text,
    'baseline_gt_bac',
    'Phase 7 integrated: baseline activity cost sum exceeds master BAC',
    'WARNING'
FROM clean.clean_projects_master pm
JOIN base_cost bc ON bc.project_code = pm.project_code
WHERE pm.budget_at_completion IS NOT NULL
  AND bc.baseline_total_cost > pm.budget_at_completion;

-- Resource cost > BAC
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
WITH res_cost AS (
    SELECT project_code, sum(total_cost_value) AS resource_total_cost
    FROM clean.clean_resources
    WHERE total_cost_value IS NOT NULL
    GROUP BY project_code
)
SELECT
    'resources', 'total_cost_value', 'resource_vs_bac', pm.project_code,
    'resource=' || rc.resource_total_cost::text || ' bac=' || pm.budget_at_completion::text,
    'resource_gt_bac',
    'Phase 7 integrated: resource cost sum exceeds master BAC',
    'WARNING'
FROM clean.clean_projects_master pm
JOIN res_cost rc ON rc.project_code = pm.project_code
WHERE pm.budget_at_completion IS NOT NULL
  AND rc.resource_total_cost > pm.budget_at_completion;

-- EVM AC > BAC (latest snapshot) - uses master budget_at_completion as BAC reference
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
WITH latest AS (
    SELECT DISTINCT ON (te.project_code)
        te.project_code, te.status_date, te.actual_cost_ac, pm.budget_at_completion
    FROM clean.clean_tracking_evm te
    JOIN clean.clean_projects_master pm ON pm.project_code = te.project_code
    WHERE te.record_type = 'Tracking Period'
    ORDER BY te.project_code, te.status_date DESC
)
SELECT
    'tracking_evm', 'AC', 'ac_vs_bac', l.project_code,
    'ac=' || l.actual_cost_ac::text || ' bac=' || l.budget_at_completion::text,
    'ac_gt_bac',
    'Phase 7 integrated: latest EVM actual cost exceeds master BAC',
    'WARNING'
FROM latest l
WHERE l.actual_cost_ac IS NOT NULL AND l.budget_at_completion IS NOT NULL AND l.actual_cost_ac > l.budget_at_completion;

-- EVM BAC missing (master BAC missing)
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
WITH latest AS (
    SELECT DISTINCT ON (te.project_code)
        te.project_code, te.status_date, te.actual_cost_ac, pm.budget_at_completion
    FROM clean.clean_tracking_evm te
    JOIN clean.clean_projects_master pm ON pm.project_code = te.project_code
    WHERE te.record_type = 'Tracking Period'
    ORDER BY te.project_code, te.status_date DESC
)
SELECT
    'tracking_evm', 'budget_at_completion', 'missing_evm_bac', l.project_code,
    'NULL', 'missing',
    'Phase 7 integrated: master BAC is missing for project with EVM tracking',
    'WARNING'
FROM latest l WHERE l.budget_at_completion IS NULL;

-- ------------------------------------------------------------
-- 6. Data grain documentation audit
-- ------------------------------------------------------------

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
VALUES
    ('clean_projects_master', '*', 'grain', NULL,
     '231 rows', '1 row per project',
     'Phase 7 integrated: grain documented as 1 row per project',
     'INFO'),
    ('clean_baseline_schedule', '*', 'grain', NULL,
     '25647 rows', '1 row per activity (+ 225 project summaries activity_id=0, 24 null activity_id, 1 dup pair)',
     'Phase 7 integrated: grain documented with exceptions',
     'INFO'),
    ('clean_risk_analysis', '*', 'grain', NULL,
     '25626 rows', '1 row per activity (+ 224 project summaries, 3 unmatched, 2 dup pairs)',
     'Phase 7 integrated: grain documented with exceptions',
     'INFO'),
    ('clean_resources', '*', 'grain', NULL,
     '808 rows', '1 row per resource (+ 1 blank summary, 17 missing types)',
     'Phase 7 integrated: grain documented with exceptions',
     'INFO'),
    ('clean_resource_activity_assignments', '*', 'grain', NULL,
     '5326 rows', '1 row per assignment segment (883 project-activity pairs with >1 resource)',
     'Phase 7 integrated: grain documented with legitimate many-to-one',
     'INFO'),
    ('clean_tracking_evm', '*', 'grain', NULL,
     '1564 rows', '1 row per tracking snapshot (1516 distinct project-status_date-label, 22 dup copies)',
     'Phase 7 integrated: grain documented with exceptions',
     'INFO');

-- ------------------------------------------------------------
-- 7. Overall integrity audit
-- ------------------------------------------------------------

-- Row count preservation
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT * FROM (
    VALUES
    ('clean_projects_master', '*', 'row_count', NULL,
     (SELECT count(*)::text FROM public.projects_master),
     (SELECT count(*)::text FROM clean.clean_projects_master),
     'Phase 7 integrated: row count preservation check',
     CASE WHEN (SELECT count(*) FROM public.projects_master) = (SELECT count(*) FROM clean.clean_projects_master) THEN 'INFO' ELSE 'ERROR' END),
    ('clean_baseline_schedule', '*', 'row_count', NULL,
     (SELECT count(*)::text FROM public.baseline_schedule),
     (SELECT count(*)::text FROM clean.clean_baseline_schedule),
     'Phase 7 integrated: row count preservation check',
     CASE WHEN (SELECT count(*) FROM public.baseline_schedule) = (SELECT count(*) FROM clean.clean_baseline_schedule) THEN 'INFO' ELSE 'ERROR' END),
    ('clean_risk_analysis', '*', 'row_count', NULL,
     (SELECT count(*)::text FROM public.risk_analysis),
     (SELECT count(*)::text FROM clean.clean_risk_analysis),
     'Phase 7 integrated: row count preservation check',
     CASE WHEN (SELECT count(*) FROM public.risk_analysis) = (SELECT count(*) FROM clean.clean_risk_analysis) THEN 'INFO' ELSE 'ERROR' END),
    ('clean_resources', '*', 'row_count', NULL,
     (SELECT count(*)::text FROM public.resources),
     (SELECT count(*)::text FROM clean.clean_resources),
     'Phase 7 integrated: row count preservation check',
     CASE WHEN (SELECT count(*) FROM public.resources) = (SELECT count(*) FROM clean.clean_resources) THEN 'INFO' ELSE 'ERROR' END),
    ('clean_tracking_evm', '*', 'row_count', NULL,
     (SELECT count(*)::text FROM public.tracking_evm),
     (SELECT count(*)::text FROM clean.clean_tracking_evm),
     'Phase 7 integrated: row count preservation check',
     CASE WHEN (SELECT count(*) FROM public.tracking_evm) = (SELECT count(*) FROM clean.clean_tracking_evm) THEN 'INFO' ELSE 'ERROR' END)
) v;

-- Full-row checksum preservation
-- For tables with row_hash: use row_hash; for others: compute from table data
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT * FROM (
    VALUES
    ('clean_projects_master', '*', 'full_row_hash', NULL,
     (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.projects_master r),
     (SELECT md5(string_agg(md5(t::text), '' ORDER BY md5(t::text))) FROM clean.clean_projects_master t),
     'Phase 7 integrated: full-row checksum',
     CASE WHEN (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.projects_master r) = (SELECT md5(string_agg(md5(t::text), '' ORDER BY md5(t::text))) FROM clean.clean_projects_master t) THEN 'INFO' ELSE 'ERROR' END),
    ('clean_baseline_schedule', '*', 'full_row_hash', NULL,
     (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.baseline_schedule r),
     (SELECT md5(string_agg(md5(t::text), '' ORDER BY md5(t::text))) FROM clean.clean_baseline_schedule t),
     'Phase 7 integrated: full-row checksum',
     CASE WHEN (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.baseline_schedule r) = (SELECT md5(string_agg(md5(t::text), '' ORDER BY md5(t::text))) FROM clean.clean_baseline_schedule t) THEN 'INFO' ELSE 'ERROR' END),
    ('clean_risk_analysis', '*', 'full_row_hash', NULL,
     (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.risk_analysis r),
     (SELECT md5(string_agg(row_hash, '' ORDER BY row_hash)) FROM clean.clean_risk_analysis),
     'Phase 7 integrated: full-row checksum',
     CASE WHEN (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.risk_analysis r) = (SELECT md5(string_agg(row_hash, '' ORDER BY row_hash)) FROM clean.clean_risk_analysis) THEN 'INFO' ELSE 'ERROR' END),
    ('clean_resources', '*', 'full_row_hash', NULL,
     (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.resources r),
     (SELECT md5(string_agg(row_hash, '' ORDER BY row_hash)) FROM clean.clean_resources),
     'Phase 7 integrated: full-row checksum',
     CASE WHEN (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.resources r) = (SELECT md5(string_agg(row_hash, '' ORDER BY row_hash)) FROM clean.clean_resources) THEN 'INFO' ELSE 'ERROR' END),
    ('clean_tracking_evm', '*', 'full_row_hash', NULL,
     (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.tracking_evm r),
     (SELECT md5(string_agg(row_hash, '' ORDER BY row_hash)) FROM clean.clean_tracking_evm),
     'Phase 7 integrated: full-row checksum',
     CASE WHEN (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.tracking_evm r) = (SELECT md5(string_agg(row_hash, '' ORDER BY row_hash)) FROM clean.clean_tracking_evm) THEN 'INFO' ELSE 'ERROR' END)
) v;

\echo 'Phase 7 integrated audit completed.'
