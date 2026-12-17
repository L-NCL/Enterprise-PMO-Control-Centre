-- ============================================================
-- PHASE 8: SQL ANALYTICAL LAYER
-- Task 5: Resource Analytics
-- analytics.vw_resource_performance
-- Grain: One row per project resource
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off

DROP VIEW IF EXISTS analytics.vw_resource_performance;

CREATE VIEW analytics.vw_resource_performance AS
WITH resource AS (
    SELECT
        r.project_code,
        r.resource_id,
        r.resource_name,
        r.resource_type,
        r.resource_type_raw,
        r.resource_type_recognised,
        r.has_resource_type,
        r.availability_raw,
        r.availability_class,
        r.availability_capacity,
        r.availability_unit,
        r.availability_percent,
        r.availability_parse_status,
        r.has_unclassified_availability,
        r.has_unspecified_availability_unit,
        r.cost_use_value,
        r.cost_unit_value,
        r.total_cost_value,
        r.cost_use_is_zero,
        r.cost_unit_is_zero,
        r.total_cost_is_zero,
        r.missing_cost_use,
        r.missing_cost_unit,
        r.missing_total_cost,
        r.assigned_to AS assigned_to_raw,
        r.has_assignments,
        r.assignment_count,
        r.missing_assigned_to,
        r.is_blank_summary_row,
        r.is_unidentified_row,
        r.is_duplicate_resource_id,
        r.row_hash
    FROM clean.clean_resources r
    WHERE NOT r.is_blank_summary_row  -- Exclude the C2016-42 blank summary row
)
SELECT
    *,
    -- Availability summary
    CASE
        WHEN availability_class = 'missing' THEN 'missing'
        WHEN availability_class = 'unclassified_text' THEN 'unclassified'
        ELSE availability_class
    END AS availability_status,
    -- Cost summary
    CASE
        WHEN missing_cost_use AND missing_cost_unit AND missing_total_cost THEN 'all_missing'
        WHEN total_cost_value IS NOT NULL AND total_cost_value > 0 THEN 'has_total_cost'
        WHEN cost_use_value IS NOT NULL OR cost_unit_value IS NOT NULL THEN 'has_rates_only'
        ELSE 'no_cost_data'
    END AS cost_status,
    -- Assignment summary
    CASE
        WHEN has_assignments THEN 'has_assignments'
        WHEN missing_assigned_to THEN 'no_assignment_text'
        ELSE 'empty_assignments'
    END AS assignment_status
FROM resource;

COMMENT ON VIEW analytics.vw_resource_performance IS 'One row per project resource (807 rows, excluding 1 blank summary row). Missing quantities preserved as NULL. No planned demand called actual utilisation. No assumed cost reconciliation.';
