-- ============================================================
-- PHASE 8: SQL ANALYTICAL LAYER
-- Task 6: Project Health Indicators
-- analytics.vw_project_health
-- One row per project with separate health indicators
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off

DROP VIEW IF EXISTS analytics.vw_project_health;

CREATE VIEW analytics.vw_project_health AS
WITH
-- Schedule performance from latest EVM
schedule_perf AS (
    SELECT
        lps.project_code,
        lps.spi,
        lps.spi_calculated,
        lps.sv_calculated,
        lps.svt,
        lps.svt_match,
        -- Schedule thresholds (configurable, documented as illustrative)
        CASE
            WHEN lps.spi_calculated IS NULL THEN NULL
            WHEN lps.spi_calculated >= 0.95 THEN 'green'
            WHEN lps.spi_calculated >= 0.90 THEN 'yellow'
            ELSE 'red'
        END AS schedule_rag_illustrative,
        -- Threshold documentation
        'SPI >= 0.95 = green, 0.90-0.95 = yellow, < 0.90 = red (illustrative, not approved)' AS schedule_threshold_note
    FROM analytics.vw_latest_project_status lps
    WHERE lps.record_type = 'Tracking Period'
),
-- Cost performance from latest EVM
cost_perf AS (
    SELECT
        lps.project_code,
        lps.cpi,
        lps.cpi_calculated,
        lps.cv_calculated,
        -- Cost thresholds (configurable, documented as illustrative)
        CASE
            WHEN lps.cpi_calculated IS NULL THEN NULL
            WHEN lps.cpi_calculated >= 0.95 THEN 'green'
            WHEN lps.cpi_calculated >= 0.90 THEN 'yellow'
            ELSE 'red'
        END AS cost_rag_illustrative,
        'CPI >= 0.95 = green, 0.90-0.95 = yellow, < 0.90 = red (illustrative, not approved)' AS cost_threshold_note
    FROM analytics.vw_latest_project_status lps
    WHERE lps.record_type = 'Tracking Period'
),
-- Risk data quality
risk_quality AS (
    SELECT
        rp.project_code,
        count(*) AS total_risk_activities,
        count(*) FILTER (WHERE risk_model_classification = 'standard_profile') AS standard_profile_count,
        count(*) FILTER (WHERE risk_model_classification = 'manual_absolute') AS manual_absolute_count,
        count(*) FILTER (WHERE risk_model_classification = 'manual_relative') AS manual_relative_count,
        count(*) FILTER (WHERE risk_model_classification = 'default_estimates') AS default_estimates_count,
        count(*) FILTER (WHERE risk_model_classification = 'unclassified') AS unclassified_count,
        count(*) FILTER (WHERE reconciliation_status = 'reconciled') AS reconciled_count,
        count(*) FILTER (WHERE reconciliation_status = 'duration_mismatch') AS duration_mismatch_count,
        count(*) FILTER (WHERE reconciliation_status = 'unmatched_baseline') AS unmatched_baseline_count,
        count(*) FILTER (WHERE risk_quality_flag = 'clean') AS clean_count,
        count(*) FILTER (WHERE risk_quality_flag IN ('duplicate','unidentified','invalid_named_value','non_monotonic','incomplete','missing_duration','zero_duration','no_estimate_block')) AS flagged_count
    FROM analytics.vw_risk_performance rp
    GROUP BY rp.project_code
),
-- Resource data coverage
resource_coverage AS (
    SELECT
        rp.project_code,
        count(*) AS total_resources,
        count(*) FILTER (WHERE availability_class <> 'missing') AS resources_with_availability,
        count(*) FILTER (WHERE availability_class = 'unclassified_text') AS resources_unclassified_availability,
        count(*) FILTER (WHERE cost_status = 'has_total_cost') AS resources_with_total_cost,
        count(*) FILTER (WHERE cost_status = 'has_rates_only') AS resources_with_rates_only,
        count(*) FILTER (WHERE cost_status = 'all_missing') AS resources_no_cost_data,
        count(*) FILTER (WHERE assignment_status = 'has_assignments') AS resources_with_assignments,
        count(*) FILTER (WHERE assignment_status = 'no_assignment_text') AS resources_no_assignment_text
    FROM analytics.vw_resource_performance rp
    GROUP BY rp.project_code
),
-- EVM data coverage
evm_coverage AS (
    SELECT
        ep.project_code,
        count(*) AS total_evm_snapshots,
        count(*) FILTER (WHERE record_type = 'Tracking Period') AS tracking_periods,
        count(*) FILTER (WHERE record_type = 'Actual Schedule') AS actual_schedules,
        count(*) FILTER (WHERE record_type = 'Blank Label') AS blank_labels,
        count(*) FILTER (WHERE evm_quality_flag = 'clean') AS clean_snapshots,
        count(*) FILTER (WHERE evm_quality_flag IN ('incomplete','duplicate','date_inconsistency','formula_mismatch')) AS flagged_snapshots,
        max(status_date) AS latest_evm_date
    FROM analytics.vw_evm_performance ep
    GROUP BY ep.project_code
),
-- Project authenticity (not project health!)
authenticity AS (
    SELECT
        project_code,
        project_authenticity,
        tracking_authenticity,
        'Project authenticity reflects data provenance (G=Green, Y=Yellow, O=Orange), NOT delivery performance. Do not use as RAG.' AS authenticity_note
    FROM clean.clean_projects_master
)
SELECT
    pm.project_code,
    pm.project_name,
    -- Schedule performance
    sp.spi AS schedule_spi,
    sp.spi_calculated AS schedule_spi_calc,
    sp.sv_calculated AS schedule_sv,
    sp.svt AS schedule_svt,
    sp.schedule_rag_illustrative,
    sp.schedule_threshold_note,
    -- Cost performance
    cp.cpi AS cost_cpi,
    cp.cpi_calculated AS cost_cpi_calc,
    cp.cv_calculated AS cost_cv,
    cp.cost_rag_illustrative,
    cp.cost_threshold_note,
    -- Risk data quality
    rq.total_risk_activities,
    rq.standard_profile_count,
    rq.manual_absolute_count,
    rq.manual_relative_count,
    rq.default_estimates_count,
    rq.unclassified_count,
    rq.reconciled_count,
    rq.duration_mismatch_count,
    rq.unmatched_baseline_count,
    rq.clean_count AS risk_clean_count,
    rq.flagged_count AS risk_flagged_count,
    CASE
        WHEN rq.total_risk_activities = 0 THEN 'no_risk_data'
        WHEN rq.clean_count = rq.total_risk_activities THEN 'high'
        WHEN rq.flagged_count = 0 AND rq.clean_count > 0 THEN 'medium'
        ELSE 'low'
    END AS risk_data_quality_rating,
    -- Resource data coverage
    rc.total_resources,
    rc.resources_with_availability,
    rc.resources_unclassified_availability,
    rc.resources_with_total_cost,
    rc.resources_with_rates_only,
    rc.resources_no_cost_data,
    rc.resources_with_assignments,
    rc.resources_no_assignment_text,
    CASE
        WHEN rc.total_resources = 0 THEN 'no_resources'
        WHEN rc.resources_with_availability = rc.total_resources AND rc.resources_with_assignments > 0 THEN 'high'
        WHEN rc.resources_with_availability > 0 OR rc.resources_with_assignments > 0 THEN 'medium'
        ELSE 'low'
    END AS resource_data_coverage_rating,
    -- EVM data coverage
    ec.total_evm_snapshots,
    ec.tracking_periods,
    ec.actual_schedules,
    ec.blank_labels,
    ec.clean_snapshots,
    ec.flagged_snapshots,
    ec.latest_evm_date,
    CASE
        WHEN ec.total_evm_snapshots = 0 THEN 'not_rated'
        WHEN ec.clean_snapshots = ec.total_evm_snapshots AND ec.tracking_periods > 0 THEN 'high'
        WHEN ec.flagged_snapshots = 0 AND ec.tracking_periods > 0 THEN 'medium'
        ELSE 'low'
    END AS evm_data_coverage_rating,
    -- Authenticity (separate from health!)
    a.project_authenticity,
    a.tracking_authenticity,
    a.authenticity_note,
    -- Overall health (only when EVM data exists)
    CASE
        WHEN ec.total_evm_snapshots = 0 THEN 'not_rated'
        WHEN sp.schedule_rag_illustrative = 'green' AND cp.cost_rag_illustrative = 'green' THEN 'green'
        WHEN sp.schedule_rag_illustrative = 'red' OR cp.cost_rag_illustrative = 'red' THEN 'red'
        ELSE 'yellow'
    END AS overall_rag_illustrative,
    'Overall RAG is ILLUSTRATIVE ONLY, requires EVM data, uses SPI/CPI thresholds >=0.95 green, 0.90-0.95 yellow, <0.90 red. Projects without EVM = not_rated.' AS overall_rag_note
FROM clean.clean_projects_master pm
LEFT JOIN schedule_perf sp ON sp.project_code = pm.project_code
LEFT JOIN cost_perf cp ON cp.project_code = pm.project_code
LEFT JOIN risk_quality rq ON rq.project_code = pm.project_code
LEFT JOIN resource_coverage rc ON rc.project_code = pm.project_code
LEFT JOIN evm_coverage ec ON ec.project_code = pm.project_code
LEFT JOIN authenticity a ON a.project_code = pm.project_code;

COMMENT ON VIEW analytics.vw_project_health IS 'One row per project (231 rows). Separate indicators for schedule, cost, risk data quality, resource coverage, EVM coverage. Project authenticity kept separate from delivery performance. RAG classifications are ILLUSTRATIVE only - not approved. Projects without EVM data = not_rated (not zero performance). Configurable thresholds documented inline.';
