-- ============================================================
-- PHASE 8: SQL ANALYTICAL LAYER
-- Task 1: Project Portfolio Analytics
-- analytics.vw_project_portfolio
-- One row per project
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off

DROP VIEW IF EXISTS analytics.vw_project_portfolio;

CREATE VIEW analytics.vw_project_portfolio AS
WITH
-- Baseline counts per project (excluding project summary rows)
baseline_counts AS (
    SELECT
        project_code,
        count(*) AS num_activities,
        count(*) FILTER (WHERE activity_id IS NULL) AS num_null_activity_id,
        count(*) FILTER (WHERE activity_id = 0) AS num_project_summaries,
        count(*) FILTER (WHERE total_cost IS NOT NULL AND total_cost > 0) AS activities_with_cost,
        sum(total_cost) FILTER (WHERE activity_id > 0 AND total_cost IS NOT NULL) AS baseline_total_cost
    FROM clean.clean_baseline_schedule
    GROUP BY project_code
),
-- Risk counts per project
risk_counts AS (
    SELECT
        project_code,
        count(*) AS num_risk_records,
        count(*) FILTER (WHERE is_project_summary) AS num_risk_summaries,
        count(*) FILTER (WHERE activity_id > 0 AND NOT is_project_summary) AS num_risk_activities,
        count(*) FILTER (WHERE NOT activity_exists_in_baseline AND activity_id > 0) AS unmatched_risk_activities
    FROM clean.clean_risk_analysis
    GROUP BY project_code
),
-- Resource counts per project
resource_counts AS (
    SELECT
        project_code,
        count(*) AS num_resources,
        count(*) FILTER (WHERE has_assignments) AS resources_with_assignments,
        count(*) FILTER (WHERE NOT has_assignments) AS resources_without_assignments,
        sum(total_cost_value) FILTER (WHERE total_cost_value IS NOT NULL) AS resource_total_cost
    FROM clean.clean_resources
    GROUP BY project_code
),
-- Assignment counts per project
assignment_counts AS (
    SELECT
        project_code,
        count(*) AS num_assignments,
        count(DISTINCT resource_id) AS num_resources_with_assignments,
        count(DISTINCT activity_id) FILTER (WHERE activity_id IS NOT NULL) AS num_activities_with_assignments
    FROM clean.clean_resource_activity_assignments
    GROUP BY project_code
),
-- EVM counts per project
evm_counts AS (
    SELECT
        project_code,
        count(*) AS num_evm_records,
        count(*) FILTER (WHERE record_type = 'Tracking Period') AS num_tracking_periods,
        count(*) FILTER (WHERE record_type = 'Actual Schedule') AS num_actual_schedules,
        count(*) FILTER (WHERE record_type = 'Blank Label') AS num_blank_labels,
        count(*) FILTER (WHERE is_incomplete_record) AS num_incomplete_records,
        count(*) FILTER (WHERE is_duplicate_copy) AS num_duplicate_copies,
        max(status_date) AS latest_tracking_date
    FROM clean.clean_tracking_evm
    GROUP BY project_code
)
SELECT
    pm.project_code,
    pm.project_name,
    pm.sector_category AS sector,
    pm.sector_subtype,
    pm.project_authenticity,
    pm.tracking_authenticity,
    pm.regularity_indicator AS network_regularity,
    pm.budget_at_completion AS bac,
    pm.actual_cost AS actual_cost_master,
    pm.num_activities AS master_num_activities,
    COALESCE(bc.num_activities, 0) AS num_activities,
    COALESCE(bc.num_project_summaries, 0) AS num_project_summaries,
    COALESCE(bc.num_null_activity_id, 0) AS num_null_activity_id,
    COALESCE(bc.activities_with_cost, 0) AS activities_with_cost,
    bc.baseline_total_cost,
    COALESCE(rc.num_resources, 0) AS num_resources,
    COALESCE(rc.resources_with_assignments, 0) AS resources_with_assignments,
    COALESCE(rc.resources_without_assignments, 0) AS resources_without_assignments,
    rc.resource_total_cost,
    COALESCE(ac.num_assignments, 0) AS num_resource_assignments,
    COALESCE(ac.num_resources_with_assignments, 0) AS num_resources_with_assignments,
    COALESCE(ac.num_activities_with_assignments, 0) AS num_activities_with_assignments,
    COALESCE(risk.num_risk_records, 0) AS num_risk_records,
    COALESCE(risk.num_risk_activities, 0) AS num_risk_activities,
    COALESCE(risk.num_risk_summaries, 0) AS num_risk_summaries,
    COALESCE(risk.unmatched_risk_activities, 0) AS unmatched_risk_activities,
    COALESCE(evm.num_evm_records, 0) AS num_evm_records,
    COALESCE(evm.num_tracking_periods, 0) AS num_tracking_periods,
    COALESCE(evm.num_actual_schedules, 0) AS num_actual_schedules,
    COALESCE(evm.num_blank_labels, 0) AS num_blank_labels,
    COALESCE(evm.num_incomplete_records, 0) AS num_incomplete_records,
    COALESCE(evm.num_duplicate_copies, 0) AS num_duplicate_copies,
    evm.latest_tracking_date,
    -- Data availability flags across all 5 datasets
    (bc.num_activities IS NOT NULL) AS has_baseline_schedule,
    (risk.num_risk_records IS NOT NULL) AS has_risk_analysis,
    (rc.num_resources IS NOT NULL) AS has_resources,
    (ac.num_assignments IS NOT NULL) AS has_resource_assignments,
    (evm.num_evm_records IS NOT NULL) AS has_evm_tracking,
    -- Completeness indicator
    (bc.num_activities IS NOT NULL AND risk.num_risk_records IS NOT NULL
     AND rc.num_resources IS NOT NULL AND ac.num_assignments IS NOT NULL
     AND evm.num_evm_records IS NOT NULL) AS has_all_five_datasets
FROM clean.clean_projects_master pm
LEFT JOIN baseline_counts bc ON bc.project_code = pm.project_code
LEFT JOIN risk_counts risk ON risk.project_code = pm.project_code
LEFT JOIN resource_counts rc ON rc.project_code = pm.project_code
LEFT JOIN assignment_counts ac ON ac.project_code = pm.project_code
LEFT JOIN evm_counts evm ON evm.project_code = pm.project_code;

COMMENT ON VIEW analytics.vw_project_portfolio IS 'One row per project (231 rows). Aggregated counts from all 5 clean datasets. No fan-out joins.';
