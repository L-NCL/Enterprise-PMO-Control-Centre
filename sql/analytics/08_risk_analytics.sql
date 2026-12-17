-- ============================================================
-- PHASE 8: SQL ANALYTICAL LAYER
-- Task 4: Risk Analytics
-- analytics.vw_risk_performance
-- Grain: One row per risk activity record
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off

DROP VIEW IF EXISTS analytics.vw_risk_performance;

CREATE VIEW analytics.vw_risk_performance AS
WITH risk AS (
    SELECT
        ra.project_code,
        ra.activity_id,
        ra.activity_name,
        ra.duration_hours,
        ra.duration_parse_status,
        ra.optimistic_value,
        ra.most_probable_value,
        ra.pessimistic_value,
        ra.named_value_unit,
        ra.optimistic_pct,
        ra.most_probable_pct,
        ra.pessimistic_pct,
        ra.optimistic_pct_of_most_probable,
        ra.pessimistic_pct_of_most_probable,
        ra.pct_block_present,
        ra.pct_block_tail_value_count,
        ra.pct_block_optimistic,
        ra.pct_block_most_probable,
        ra.pct_block_pessimistic,
        ra.pct_block_positions,
        ra.pct_block_status,
        ra.pct_block_diff_optimistic,
        ra.pct_block_diff_most_probable,
        ra.pct_block_diff_pessimistic,
        ra.risk_data_status,
        ra.is_project_summary,
        ra.is_unidentified_row,
        ra.has_missing_duration,
        ra.has_zero_duration,
        ra.has_text_duration_estimates,
        ra.has_absolute_hours_block,
        ra.has_missing_description,
        ra.has_invalid_named_value,
        ra.has_non_monotonic_named,
        ra.is_incomplete_record,
        ra.missing_project_code,
        ra.missing_activity_id,
        ra.missing_activity_name,
        ra.missing_duration,
        ra.missing_description,
        ra.missing_optimistic,
        ra.missing_most_probable,
        ra.missing_pessimistic,
        ra.activity_exists_in_baseline,
        ra.baseline_activity_name,
        ra.baseline_duration_days,
        ra.baseline_row_count,
        ra.duration_matches_baseline,
        ra.duration_ratio_vs_baseline,
        ra.row_hash,
        ra.duplicate_group_size,
        ra.duplicate_rank,
        ra.is_duplicate,
        ra.is_duplicate_copy,
        -- Absolute hours for manual_absolute profiles (only here, not duplicated)
        ra.optimistic_hours,
        ra.most_probable_hours,
        ra.pessimistic_hours
    FROM clean.clean_risk_analysis ra
    WHERE ra.activity_id > 0 AND NOT ra.is_project_summary  -- Exclude summaries
)
SELECT
    *,
    -- Risk model classification
    CASE
        WHEN pct_block_present AND pct_block_tail_value_count >= 3
             AND pct_block_status = 'exact'
        THEN 'standard_profile'
        WHEN has_absolute_hours_block
        THEN 'manual_absolute'
        WHEN optimistic_pct IS NOT NULL AND most_probable_pct IS NOT NULL AND pessimistic_pct IS NOT NULL
        THEN 'manual_relative'
        WHEN optimistic_value IS NOT NULL AND most_probable_value IS NOT NULL AND pessimistic_value IS NOT NULL
        THEN 'default_estimates'
        ELSE 'unclassified'
    END AS risk_model_classification,
    -- Reconciliation status
    CASE
        WHEN activity_exists_in_baseline AND duration_matches_baseline THEN 'reconciled'
        WHEN activity_exists_in_baseline AND NOT duration_matches_baseline THEN 'duration_mismatch'
        WHEN activity_exists_in_baseline AND baseline_row_count > 1 THEN 'multiple_baseline_matches'
        WHEN NOT activity_exists_in_baseline THEN 'unmatched_baseline'
        ELSE 'unknown'
    END AS reconciliation_status,
    -- Data quality flags
    CASE
        WHEN is_duplicate_copy THEN 'duplicate'
        WHEN is_unidentified_row THEN 'unidentified'
        WHEN has_invalid_named_value THEN 'invalid_named_value'
        WHEN has_non_monotonic_named THEN 'non_monotonic'
        WHEN is_incomplete_record THEN 'incomplete'
        WHEN has_missing_duration THEN 'missing_duration'
        WHEN has_zero_duration THEN 'zero_duration'
        WHEN NOT pct_block_present AND NOT has_absolute_hours_block THEN 'no_estimate_block'
        ELSE 'clean'
    END AS risk_quality_flag
FROM risk;

COMMENT ON VIEW analytics.vw_risk_performance IS 'One row per risk activity (activity_id > 0, excluding 224 project summaries). 80/100/120 are duration multipliers (0.8x, 1.0x, 1.2x), NOT probabilities. Scenario durations calculated only when validated. Default/missing/unreconciled records distinguishable. No invented risk probabilities or scores.';
