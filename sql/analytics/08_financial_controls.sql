-- ============================================================
-- PHASE 8: SQL ANALYTICAL LAYER
-- Task 7: Financial Controls
-- analytics.vw_financial_controls
-- Financial consistency investigation and flagging
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off

DROP VIEW IF EXISTS analytics.vw_financial_controls;

CREATE VIEW analytics.vw_financial_controls AS
WITH
-- Master BAC
master_bac AS (
    SELECT
        project_code,
        budget_at_completion AS bac
    FROM clean.clean_projects_master
    WHERE budget_at_completion IS NOT NULL
),
-- Baseline activity cost totals
baseline_costs AS (
    SELECT
        project_code,
        sum(total_cost) FILTER (WHERE activity_id > 0 AND total_cost IS NOT NULL) AS baseline_activity_cost_sum,
        count(*) FILTER (WHERE activity_id > 0 AND total_cost IS NOT NULL) AS activities_with_cost,
        count(*) FILTER (WHERE activity_id > 0 AND total_cost = 0) AS activities_zero_cost,
        count(*) FILTER (WHERE activity_id > 0 AND total_cost IS NULL) AS activities_null_cost
    FROM clean.clean_baseline_schedule
    GROUP BY project_code
),
-- Resource cost totals
resource_costs AS (
    SELECT
        project_code,
        sum(total_cost_value) FILTER (WHERE total_cost_value IS NOT NULL) AS resource_total_cost,
        count(*) FILTER (WHERE total_cost_value IS NOT NULL) AS resources_with_cost,
        count(*) FILTER (WHERE total_cost_value = 0) AS resources_zero_cost,
        count(*) FILTER (WHERE total_cost_value IS NULL) AS resources_null_cost
    FROM clean.clean_resources
    WHERE NOT is_blank_summary_row
    GROUP BY project_code
),
-- EVM latest actual cost
evm_latest AS (
    SELECT
        te.project_code,
        te.ac AS latest_ac,
        te.status_date AS latest_status_date,
        te.pv AS latest_pv,
        te.ev AS latest_ev
    FROM analytics.vw_latest_project_status te
    WHERE te.record_type = 'Tracking Period'
),
-- Combined financial view
financial AS (
    SELECT
        pm.project_code,
        pm.project_name,
        mb.bac,
        bc.baseline_activity_cost_sum,
        bc.activities_with_cost,
        bc.activities_zero_cost,
        bc.activities_null_cost,
        rc.resource_total_cost,
        rc.resources_with_cost,
        rc.resources_zero_cost,
        rc.resources_null_cost,
        el.latest_ac,
        el.latest_pv,
        el.latest_ev,
        el.latest_status_date,
        -- Baseline vs BAC
        CASE
            WHEN mb.bac IS NULL THEN 'no_bac'
            WHEN bc.baseline_activity_cost_sum IS NULL THEN 'no_baseline_cost'
            WHEN bc.baseline_activity_cost_sum > mb.bac THEN 'baseline_exceeds_bac'
            WHEN bc.baseline_activity_cost_sum = mb.bac THEN 'baseline_equals_bac'
            ELSE 'baseline_below_bac'
        END AS baseline_vs_bac_flag,
        -- Baseline vs BAC ratio
        CASE
            WHEN mb.bac IS NOT NULL AND mb.bac <> 0 AND bc.baseline_activity_cost_sum IS NOT NULL
            THEN round(bc.baseline_activity_cost_sum / mb.bac, 4)
        END AS baseline_to_bac_ratio,
        -- Resource vs BAC
        CASE
            WHEN mb.bac IS NULL THEN 'no_bac'
            WHEN rc.resource_total_cost IS NULL THEN 'no_resource_cost'
            WHEN rc.resource_total_cost > mb.bac THEN 'resource_exceeds_bac'
            WHEN rc.resource_total_cost = mb.bac THEN 'resource_equals_bac'
            ELSE 'resource_below_bac'
        END AS resource_vs_bac_flag,
        -- Resource vs BAC ratio
        CASE
            WHEN mb.bac IS NOT NULL AND mb.bac <> 0 AND rc.resource_total_cost IS NOT NULL
            THEN round(rc.resource_total_cost / mb.bac, 4)
        END AS resource_to_bac_ratio,
        -- EVM AC vs BAC
        CASE
            WHEN mb.bac IS NULL THEN 'no_bac'
            WHEN el.latest_ac IS NULL THEN 'no_evm_ac'
            WHEN el.latest_ac > mb.bac THEN 'evm_ac_exceeds_bac'
            WHEN el.latest_ac = mb.bac THEN 'evm_ac_equals_bac'
            ELSE 'evm_ac_below_bac'
        END AS evm_ac_vs_bac_flag,
        -- EVM AC vs BAC ratio
        CASE
            WHEN mb.bac IS NOT NULL AND mb.bac <> 0 AND el.latest_ac IS NOT NULL
            THEN round(el.latest_ac / mb.bac, 4)
        END AS evm_ac_to_bac_ratio,
        -- Baseline vs EVM EV (approximate)
        CASE
            WHEN bc.baseline_activity_cost_sum IS NOT NULL AND el.latest_ev IS NOT NULL AND el.latest_ev <> 0
            THEN round(bc.baseline_activity_cost_sum / el.latest_ev, 4)
        END AS baseline_to_ev_ratio,
        -- Resource vs Baseline
        CASE
            WHEN bc.baseline_activity_cost_sum IS NOT NULL AND rc.resource_total_cost IS NOT NULL AND rc.resource_total_cost <> 0
            THEN round(bc.baseline_activity_cost_sum / rc.resource_total_cost, 4)
        END AS baseline_to_resource_ratio
    FROM clean.clean_projects_master pm
    LEFT JOIN master_bac mb ON mb.project_code = pm.project_code
    LEFT JOIN baseline_costs bc ON bc.project_code = pm.project_code
    LEFT JOIN resource_costs rc ON rc.project_code = pm.project_code
    LEFT JOIN evm_latest el ON el.project_code = pm.project_code
)
SELECT
    *,
    -- Overall financial flags
    CASE
        WHEN baseline_vs_bac_flag = 'baseline_exceeds_bac' THEN 'baseline_over_budget'
        WHEN resource_vs_bac_flag = 'resource_exceeds_bac' THEN 'resource_over_budget'
        WHEN evm_ac_vs_bac_flag = 'evm_ac_exceeds_bac' THEN 'evm_over_budget'
        ELSE 'within_budget'
    END AS overall_budget_flag,
    -- Data quality note
    'Financial measures from different grains: BAC (project), baseline cost (activity), resource cost (resource), EVM AC (snapshot). Not directly additive. Differences flagged for investigation, not interpreted as overspending.' AS financial_note
FROM financial;

COMMENT ON VIEW analytics.vw_financial_controls IS 'One row per project (231 rows). Flags financial inconsistencies across BAC, baseline activity costs, resource costs, and EVM actual costs. Measures at different grains - not directly additive. Differences flagged for investigation, not interpreted as overspending.';
