-- ============================================================
-- PHASE 8: VALIDATE ANALYTICS
-- Read-only validation report for all analytical views
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off
\echo '============================================================'
\echo 'PHASE 8 VALIDATE ANALYTICS'
\echo '============================================================'

\echo ''
\echo '=== 1. VIEW ROW COUNTS ==='

SELECT 'vw_project_portfolio' AS view_name, count(*) AS rows FROM analytics.vw_project_portfolio
UNION ALL SELECT 'vw_schedule_performance', count(*) FROM analytics.vw_schedule_performance
UNION ALL SELECT 'vw_evm_performance', count(*) FROM analytics.vw_evm_performance
UNION ALL SELECT 'vw_latest_project_status', count(*) FROM analytics.vw_latest_project_status
UNION ALL SELECT 'vw_risk_performance', count(*) FROM analytics.vw_risk_performance
UNION ALL SELECT 'vw_resource_performance', count(*) FROM analytics.vw_resource_performance
UNION ALL SELECT 'vw_project_health', count(*) FROM analytics.vw_project_health
UNION ALL SELECT 'vw_financial_controls', count(*) FROM analytics.vw_financial_controls
ORDER BY 1;

\echo ''
\echo '=== 2. PROJECT PORTFOLIO VALIDATION ==='

SELECT
    count(*) AS total_projects,
    count(*) FILTER (WHERE has_baseline_schedule) AS has_baseline,
    count(*) FILTER (WHERE has_risk_analysis) AS has_risk,
    count(*) FILTER (WHERE has_resources) AS has_resources,
    count(*) FILTER (WHERE has_resource_assignments) AS has_assignments,
    count(*) FILTER (WHERE has_evm_tracking) AS has_evm,
    count(*) FILTER (WHERE has_all_five_datasets) AS has_all_five
FROM analytics.vw_project_portfolio;

\echo ''
\echo '--- Projects missing data ---'
SELECT project_code, project_name,
    has_baseline_schedule, has_risk_analysis, has_resources,
    has_resource_assignments, has_evm_tracking
FROM analytics.vw_project_portfolio
WHERE NOT has_all_five_datasets
ORDER BY project_code;

\echo ''
\echo '=== 3. SCHEDULE PERFORMANCE VALIDATION ==='

SELECT
    count(*) AS total_activities,
    count(DISTINCT project_code) AS projects,
    count(*) FILTER (WHERE activity_class = 'activity') AS regular_activities,
    count(*) FILTER (WHERE missing_baseline_start) AS missing_start,
    count(*) FILTER (WHERE missing_baseline_end) AS missing_end,
    count(*) FILTER (WHERE missing_duration) AS missing_duration,
    count(*) FILTER (WHERE missing_wbs) AS missing_wbs,
    count(*) FILTER (WHERE missing_predecessors) AS missing_pred,
    count(*) FILTER (WHERE missing_successors) AS missing_succ,
    count(*) FILTER (WHERE dependency_status = 'isolated') AS isolated,
    count(*) FILTER (WHERE dependency_status = 'connected') AS connected
FROM analytics.vw_schedule_performance;

\echo ''
\echo '=== 4. EVM PERFORMANCE VALIDATION ==='

SELECT
    count(*) AS total_snapshots,
    count(DISTINCT project_code) AS projects,
    count(*) FILTER (WHERE record_classification = 'tracking_period') AS tracking_periods,
    count(*) FILTER (WHERE record_classification = 'actual_schedule') AS actual_schedules,
    count(*) FILTER (WHERE record_classification = 'blank_label') AS blank_labels,
    count(*) FILTER (WHERE pv IS NOT NULL) AS has_pv,
    count(*) FILTER (WHERE ev IS NOT NULL) AS has_ev,
    count(*) FILTER (WHERE ac IS NOT NULL) AS has_ac,
    count(*) FILTER (WHERE spi_calculated IS NOT NULL) AS has_spi,
    count(*) FILTER (WHERE cpi_calculated IS NOT NULL) AS has_cpi,
    count(*) FILTER (WHERE evm_quality_flag = 'clean') AS clean,
    count(*) FILTER (WHERE evm_quality_flag IN ('incomplete','duplicate','date_inconsistency','formula_mismatch')) AS flagged
FROM analytics.vw_evm_performance;

\echo ''
\echo '=== 5. LATEST PROJECT STATUS VALIDATION ==='

SELECT
    count(*) AS projects_with_latest,
    count(*) FILTER (WHERE record_type = 'Tracking Period') AS tracking_period_latest,
    count(*) FILTER (WHERE record_type = 'Actual Schedule') AS actual_schedule_latest,
    count(*) FILTER (WHERE record_type = 'Blank Label') AS blank_label_latest,
    count(*) FILTER (WHERE quality_flag = 'clean') AS clean_latest,
    count(*) FILTER (WHERE quality_flag <> 'clean') AS flagged_latest
FROM analytics.vw_latest_project_status;

\echo ''
\echo '=== 6. RISK PERFORMANCE VALIDATION ==='

SELECT
    count(*) AS total_risk_activities,
    count(DISTINCT project_code) AS projects_with_risk,
    count(*) FILTER (WHERE risk_model_classification = 'standard_profile') AS standard_profile,
    count(*) FILTER (WHERE risk_model_classification = 'manual_absolute') AS manual_absolute,
    count(*) FILTER (WHERE risk_model_classification = 'manual_relative') AS manual_relative,
    count(*) FILTER (WHERE risk_model_classification = 'default_estimates') AS default_estimates,
    count(*) FILTER (WHERE risk_model_classification = 'unclassified') AS unclassified,
    count(*) FILTER (WHERE reconciliation_status = 'reconciled') AS reconciled,
    count(*) FILTER (WHERE reconciliation_status = 'duration_mismatch') AS duration_mismatch,
    count(*) FILTER (WHERE reconciliation_status = 'unmatched_baseline') AS unmatched,
    count(*) FILTER (WHERE risk_quality_flag = 'clean') AS clean,
    count(*) FILTER (WHERE risk_quality_flag <> 'clean') AS flagged
FROM analytics.vw_risk_performance;

\echo ''
\echo '=== 7. RESOURCE PERFORMANCE VALIDATION ==='

SELECT
    count(*) AS total_resources,
    count(DISTINCT project_code) AS projects_with_resources,
    count(*) FILTER (WHERE availability_status = 'missing') AS missing_availability,
    count(*) FILTER (WHERE availability_status = 'unclassified') AS unclassified_availability,
    count(*) FILTER (WHERE availability_status IN ('numeric_capacity','people_capacity','machine_capacity','percentage_capacity')) AS parsed_availability,
    count(*) FILTER (WHERE cost_status = 'has_total_cost') AS has_total_cost,
    count(*) FILTER (WHERE cost_status = 'has_rates_only') AS has_rates_only,
    count(*) FILTER (WHERE cost_status = 'all_missing') AS no_cost_data,
    count(*) FILTER (WHERE assignment_status = 'has_assignments') AS has_assignments,
    count(*) FILTER (WHERE assignment_status = 'no_assignment_text') AS no_assignment_text
FROM analytics.vw_resource_performance;

\echo ''
\echo '=== 8. PROJECT HEALTH VALIDATION ==='

SELECT
    count(*) AS total_projects,
    count(*) FILTER (WHERE schedule_rag_illustrative = 'green') AS sched_green,
    count(*) FILTER (WHERE schedule_rag_illustrative = 'yellow') AS sched_yellow,
    count(*) FILTER (WHERE schedule_rag_illustrative = 'red') AS sched_red,
    count(*) FILTER (WHERE schedule_rag_illustrative IS NULL) AS sched_not_rated,
    count(*) FILTER (WHERE cost_rag_illustrative = 'green') AS cost_green,
    count(*) FILTER (WHERE cost_rag_illustrative = 'yellow') AS cost_yellow,
    count(*) FILTER (WHERE cost_rag_illustrative = 'red') AS cost_red,
    count(*) FILTER (WHERE cost_rag_illustrative IS NULL) AS cost_not_rated,
    count(*) FILTER (WHERE overall_rag_illustrative = 'green') AS overall_green,
    count(*) FILTER (WHERE overall_rag_illustrative = 'yellow') AS overall_yellow,
    count(*) FILTER (WHERE overall_rag_illustrative = 'red') AS overall_red,
    count(*) FILTER (WHERE overall_rag_illustrative = 'not_rated') AS overall_not_rated,
    count(*) FILTER (WHERE risk_data_quality_rating = 'high') AS risk_high,
    count(*) FILTER (WHERE risk_data_quality_rating = 'medium') AS risk_medium,
    count(*) FILTER (WHERE risk_data_quality_rating = 'low') AS risk_low,
    count(*) FILTER (WHERE risk_data_quality_rating = 'no_risk_data') AS risk_none,
    count(*) FILTER (WHERE resource_data_coverage_rating = 'high') AS res_high,
    count(*) FILTER (WHERE resource_data_coverage_rating = 'medium') AS res_medium,
    count(*) FILTER (WHERE resource_data_coverage_rating = 'low') AS res_low,
    count(*) FILTER (WHERE resource_data_coverage_rating = 'no_resources') AS res_none,
    count(*) FILTER (WHERE evm_data_coverage_rating = 'high') AS evm_high,
    count(*) FILTER (WHERE evm_data_coverage_rating = 'medium') AS evm_medium,
    count(*) FILTER (WHERE evm_data_coverage_rating = 'low') AS evm_low,
    count(*) FILTER (WHERE evm_data_coverage_rating = 'not_rated') AS evm_not_rated
FROM analytics.vw_project_health;

\echo ''
\echo '=== 9. FINANCIAL CONTROLS VALIDATION ==='

SELECT
    count(*) AS total_projects,
    count(*) FILTER (WHERE baseline_vs_bac_flag = 'baseline_exceeds_bac') AS baseline_over_bac,
    count(*) FILTER (WHERE resource_vs_bac_flag = 'resource_exceeds_bac') AS resource_over_bac,
    count(*) FILTER (WHERE evm_ac_vs_bac_flag = 'evm_ac_exceeds_bac') AS evm_over_bac,
    count(*) FILTER (WHERE overall_budget_flag = 'baseline_over_budget') AS baseline_over_budget,
    count(*) FILTER (WHERE overall_budget_flag = 'resource_over_budget') AS resource_over_budget,
    count(*) FILTER (WHERE overall_budget_flag = 'evm_over_budget') AS evm_over_budget,
    count(*) FILTER (WHERE overall_budget_flag = 'within_budget') AS within_budget
FROM analytics.vw_financial_controls;

\echo ''
\echo '=== 10. DATA GRAIN CONSISTENCY ==='

-- Check no fan-out in project portfolio
SELECT 'vw_project_portfolio' AS view_name,
       count(*) AS rows,
       count(DISTINCT project_code) AS distinct_projects,
       CASE WHEN count(*) = count(DISTINCT project_code) THEN 'OK' ELSE 'FAN-OUT DETECTED' END AS grain_check
FROM analytics.vw_project_portfolio
UNION ALL
SELECT 'vw_schedule_performance',
       count(*), count(DISTINCT project_code),
       'N/A (activity grain)'
FROM analytics.vw_schedule_performance
UNION ALL
SELECT 'vw_evm_performance',
       count(*), count(DISTINCT project_code),
       'N/A (snapshot grain)'
FROM analytics.vw_evm_performance
UNION ALL
SELECT 'vw_latest_project_status',
       count(*), count(DISTINCT project_code),
       CASE WHEN count(*) = count(DISTINCT project_code) THEN 'OK' ELSE 'FAN-OUT DETECTED' END
FROM analytics.vw_latest_project_status
UNION ALL
SELECT 'vw_risk_performance',
       count(*), count(DISTINCT project_code),
       'N/A (activity grain)'
FROM analytics.vw_risk_performance
UNION ALL
SELECT 'vw_resource_performance',
       count(*), count(DISTINCT project_code),
       'N/A (resource grain)'
FROM analytics.vw_resource_performance
UNION ALL
SELECT 'vw_project_health',
       count(*), count(DISTINCT project_code),
       CASE WHEN count(*) = count(DISTINCT project_code) THEN 'OK' ELSE 'FAN-OUT DETECTED' END
FROM analytics.vw_project_health
UNION ALL
SELECT 'vw_financial_controls',
       count(*), count(DISTINCT project_code),
       CASE WHEN count(*) = count(DISTINCT project_code) THEN 'OK' ELSE 'FAN-OUT DETECTED' END
FROM analytics.vw_financial_controls;

\echo ''
\echo '=== 11. CALCULATION VALIDATION ==='

-- Verify SPI = EV/PV, CPI = EV/AC
SELECT
    count(*) AS evm_rows,
    count(*) FILTER (WHERE abs(spi_calculated - (ev / NULLIF(pv, 0))) > 0.001) AS spi_mismatch,
    count(*) FILTER (WHERE abs(cpi_calculated - (ev / NULLIF(ac, 0))) > 0.001) AS cpi_mismatch,
    count(*) FILTER (WHERE abs(sv_calculated - (ev - pv)) > 0.001) AS sv_mismatch,
    count(*) FILTER (WHERE abs(cv_calculated - (ev - ac)) > 0.001) AS cv_mismatch
FROM analytics.vw_evm_performance
WHERE pv IS NOT NULL AND ev IS NOT NULL AND ac IS NOT NULL;

\echo ''
\echo '=== 12. LATEST STATUS TIE-BREAKING VALIDATION ==='

-- Verify one row per project and correct tie-breaking
SELECT
    count(*) AS latest_rows,
    count(DISTINCT project_code) AS distinct_projects,
    CASE WHEN count(*) = count(DISTINCT project_code) THEN 'OK' ELSE 'DUPLICATE PROJECTS' END AS grain_check
FROM analytics.vw_latest_project_status;

\echo ''
\echo '--- Record types in latest status ---'
SELECT record_type, count(*) FROM analytics.vw_latest_project_status GROUP BY 1 ORDER BY 1;

\echo ''
\echo '============================================================'
\echo 'PHASE 8 ANALYTICS VALIDATION COMPLETE'
\echo '============================================================'
