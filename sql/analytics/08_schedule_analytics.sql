-- ============================================================
-- PHASE 8: SQL ANALYTICAL LAYER
-- Task 2: Schedule Performance Analytics
-- analytics.vw_schedule_performance
-- Grain: One row per valid project activity
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off

DROP VIEW IF EXISTS analytics.vw_schedule_performance;

CREATE VIEW analytics.vw_schedule_performance AS
WITH baseline AS (
    SELECT
        bs.project_code,
        bs.activity_id,
        bs.activity_name,
        bs.wbs_code,
        bs.predecessors,
        bs.successors,
        bs.baseline_start,
        bs.baseline_end,
        bs.duration_days,
        bs.duration_unit,
        bs.resource_demand_parsed AS resource_demand,
        bs.resource_cost,
        bs.fixed_cost,
        bs.cost_hour,
        bs.variable_cost,
        bs.total_cost,
        bs.missing_baseline_start,
        bs.missing_baseline_end,
        bs.missing_duration,
        bs.missing_resource_demand,
        bs.missing_resource_cost,
        bs.missing_total_cost,
        bs.column_16_parse_status,
        bs.column_17_parse_status,
        bs.baseline_start_parse_status,
        bs.baseline_end_parse_status,
        bs.resource_cost_parse_status,
        bs.fixed_cost_parse_status,
        bs.cost_hour_parse_status,
        bs.variable_cost_parse_status,
        bs.total_cost_parse_status,
        -- Activity classification
        CASE
            WHEN bs.activity_id = 0 THEN 'project_summary'
            WHEN bs.activity_id IS NULL THEN 'unidentified'
            ELSE 'activity'
        END AS activity_class,
        -- Dependency validation flags
        CASE
            WHEN bs.predecessors IS NULL OR bs.predecessors = '' THEN true
            ELSE false
        END AS missing_predecessors,
        CASE
            WHEN bs.successors IS NULL OR bs.successors = '' THEN true
            ELSE false
        END AS missing_successors,
        -- WBS validation
        CASE
            WHEN bs.wbs_code IS NULL OR bs.wbs_code = '' THEN true
            ELSE false
        END AS missing_wbs
    FROM clean.clean_baseline_schedule bs
    WHERE bs.activity_id > 0  -- Only regular activities, exclude summaries and nulls
)
SELECT
    project_code,
    activity_id,
    activity_name,
    wbs_code,
    predecessors,
    successors,
    baseline_start,
    baseline_end,
    duration_days,
    duration_unit,
    resource_demand,
    resource_cost,
    fixed_cost,
    cost_hour,
    variable_cost,
    total_cost,
    activity_class,
    -- Data quality flags
    missing_baseline_start,
    missing_baseline_end,
    missing_duration,
    missing_resource_demand,
    missing_resource_cost,
    missing_total_cost,
    missing_predecessors,
    missing_successors,
    missing_wbs,
    -- Parse status indicators
    column_16_parse_status,
    column_17_parse_status,
    baseline_start_parse_status,
    baseline_end_parse_status,
    resource_cost_parse_status,
    fixed_cost_parse_status,
    cost_hour_parse_status,
    variable_cost_parse_status,
    total_cost_parse_status,
    -- Dependency validation status
    CASE
        WHEN missing_predecessors AND missing_successors THEN 'isolated'
        WHEN missing_predecessors THEN 'no_predecessors'
        WHEN missing_successors THEN 'no_successors'
        ELSE 'connected'
    END AS dependency_status
FROM baseline;

COMMENT ON VIEW analytics.vw_schedule_performance IS 'One row per valid project activity (activity_id > 0). Project summary rows (activity_id=0) and unidentified rows (activity_id IS NULL) are excluded. No invented completion dates or progress percentages.';
