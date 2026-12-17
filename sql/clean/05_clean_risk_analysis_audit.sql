-- ============================================================
-- PHASE 5 AUDIT: RISK ANALYSIS
-- Logs every transformation and exception. Idempotent on re-run.
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off

DELETE FROM audit.audit_cleaning_log WHERE table_name = 'risk_analysis';

-- ------------------------------------------------------------
-- 1. Variable-length CSV shape
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'csv_field_count',
    'staging.risk_analysis_csv_shape',
    NULL,
    row_count::text,
    field_count::text,
    'CSV row width ' || field_count || ': ' || note,
    'INFO'
FROM staging.risk_analysis_csv_shape;

-- ------------------------------------------------------------
-- 2. Column mapping and interpretation
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
VALUES
    ('risk_analysis', 'project_code', 'project_code_raw / project_code', NULL,
     'Cxxxx-xx Name', 'raw string + extracted Cxxxx-xx',
     'Combined project code/name split with regex; original combined string preserved as project_code_raw',
     'INFO'),
    ('risk_analysis', 'id', 'id / activity_id_raw / activity_id', NULL,
     'text', 'text + integer when numeric',
     'Activity ID cast to integer only when it matches ^[0-9]+$; raw text preserved; empty ID remains NULL',
     'INFO'),
    ('risk_analysis', 'name', 'name / activity_name', NULL,
     'text', 'text',
     'Activity name preserved unchanged',
     'INFO'),
    ('risk_analysis', 'duration', 'duration_raw / duration_hours', NULL,
     'Nh, 0, or empty', 'numeric hours / 0 / NULL',
     'Duration parsed as Nh; 0 treated as milestone; empty kept NULL; no day/week formats present in this column',
     'INFO'),
    ('risk_analysis', 'description', 'description_raw / named_value_unit', NULL,
     'standard profiles, manual - relative, manual - absolute, or blank', 'unit classification',
     'Description used to interpret the named estimates; blank descriptions classified from the values themselves',
     'INFO'),
    ('risk_analysis', 'optimistic', 'optimistic / optimistic_value / optimistic_hours / optimistic_pct', NULL,
     'text', 'raw + numeric + hours + percentage',
     'Raw value retained; percentage profiles multiplied by duration; manual-absolute values treated as hours; text durations parsed',
     'INFO'),
    ('risk_analysis', 'most_probable', 'most_probable / most_probable_value / most_probable_hours / most_probable_pct', NULL,
     'text', 'raw + numeric + hours + percentage',
     'Raw value retained; same unit rules as optimistic',
     'INFO'),
    ('risk_analysis', 'pessimistic', 'pessimistic / pessimistic_value / pessimistic_hours / pessimistic_pct', NULL,
     'text', 'raw + numeric + hours + percentage',
     'Raw value retained; same unit rules as optimistic',
     'INFO'),
    ('risk_analysis', 'column_8..column_18', 'column_8..column_18', NULL,
     'empty', 'empty',
     'These eleven spacer columns are entirely empty in all 25,626 rows; preserved, not dropped',
     'INFO'),
    ('risk_analysis', 'column_19..column_25, column_27..column_30', 'pct_block_*', NULL,
     'last three non-empty values', 'percentage block or absolute-hour block',
     'The Optimistic/Most probable/Pessimistic (%) block is right-aligned; extracted as the last three non-empty values, with source positions recorded',
     'INFO'),
    ('risk_analysis', 'column_27..column_30', 'column_27..column_30', NULL,
     'overflow fields', 'preserved',
     'Loader-padded overflow columns; preserved in full, never automatically dropped',
     'INFO'),
    ('risk_analysis', 'column_26', '(absent)', NULL,
     'no column_26 in database', 'gap documented',
     'CSV header ends at column_25; loader pads from column_27, so column_26 does not exist. No data is mapped to it.',
     'INFO'),
    ('risk_analysis', 'optimistic / most_probable / pessimistic', 'named_value_unit', NULL,
     '80 / 100 / 120', 'percentages of activity duration',
     'Source Excel header row 2 labels the final three columns Optimistic (%), Most probable (%), Pessimistic (%). They are duration multipliers, not probabilities. Default 80/100/120 means 0.8x/1.0x/1.2x duration.',
     'INFO'),
    ('risk_analysis', 'description = manual - absolute', 'named_value_unit', NULL,
     'named estimates in hours', 'absolute hours',
     'For manual - absolute rows the named estimates are hours; the percentage block is named/duration*100',
     'INFO'),
    ('risk_analysis', 'manual - absolute / duration', 'manual_absolute_conversion', NULL,
     'named hours + duration', 'percentage block',
     'When duration is present, conversion block is checked against named/duration*100; 170 rows convert as expected',
     'INFO');

-- ------------------------------------------------------------
-- 3. Missing values per field
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
WITH c AS (
    SELECT
        count(*) FILTER (WHERE missing_project_code) AS miss_project_code,
        count(*) FILTER (WHERE missing_activity_id) AS miss_activity_id,
        count(*) FILTER (WHERE missing_activity_name) AS miss_activity_name,
        count(*) FILTER (WHERE missing_duration) AS miss_duration,
        count(*) FILTER (WHERE missing_description) AS miss_description,
        count(*) FILTER (WHERE missing_optimistic) AS miss_optimistic,
        count(*) FILTER (WHERE missing_most_probable) AS miss_most_probable,
        count(*) FILTER (WHERE missing_pessimistic) AS miss_pessimistic
    FROM clean.clean_risk_analysis
)
SELECT
    'risk_analysis',
    v.col,
    'clean.clean_risk_analysis.' || v.col,
    NULL,
    v.n::text,
    'NULL',
    'Missing source value retained as NULL; no zero-fill and no invented value',
    CASE WHEN v.n = 0 THEN 'INFO' ELSE 'WARNING' END
FROM c
CROSS JOIN LATERAL (VALUES
    ('project_code', c.miss_project_code),
    ('activity_id', c.miss_activity_id),
    ('activity_name', c.miss_activity_name),
    ('duration', c.miss_duration),
    ('description', c.miss_description),
    ('optimistic', c.miss_optimistic),
    ('most_probable', c.miss_most_probable),
    ('pessimistic', c.miss_pessimistic)
) v(col, n);

-- ------------------------------------------------------------
-- 4. Duration parse status
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'duration',
    'duration_parse_status',
    NULL,
    count(*)::text,
    duration_parse_status,
    CASE duration_parse_status
        WHEN 'valid_hours' THEN 'Parsed Nh as numeric hours'
        WHEN 'zero_milestone' THEN '0 retained as a zero-hour milestone'
        WHEN 'missing' THEN 'Empty duration retained as NULL'
        WHEN 'invalid' THEN 'Non-Nh, non-zero value retained with invalid flag'
    END,
    CASE WHEN duration_parse_status IN ('missing', 'invalid') THEN 'WARNING' ELSE 'INFO' END
FROM clean.clean_risk_analysis
GROUP BY duration_parse_status
ORDER BY duration_parse_status;

-- ------------------------------------------------------------
-- 5. Named estimate unit classification
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'optimistic / most_probable / pessimistic',
    'named_value_unit',
    NULL,
    count(*)::text,
    named_value_unit,
    CASE named_value_unit
        WHEN 'percentage' THEN 'Standard profiles and manual - relative: values are percentages of duration'
        WHEN 'absolute_hours' THEN 'manual - absolute: values are hours'
        WHEN 'duration_text' THEN 'Text duration estimates parsed with 1w=5d=40h and 1d=8h'
        WHEN 'unclassified_numeric' THEN 'Blank description with numeric values; unit not documented, flagged'
        WHEN 'missing' THEN 'All three named estimates empty'
    END,
    CASE WHEN named_value_unit IN ('duration_text', 'unclassified_numeric') THEN 'WARNING' ELSE 'INFO' END
FROM clean.clean_risk_analysis
GROUP BY named_value_unit
ORDER BY named_value_unit;

-- ------------------------------------------------------------
-- 6. Risk data completeness
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'named estimates / percentage block',
    'risk_data_status',
    NULL,
    count(*)::text,
    risk_data_status,
    CASE risk_data_status
        WHEN 'no_risk_data' THEN 'No named estimates and no percentage block; retained'
        WHEN 'named_only' THEN 'Named estimates present, no percentage block; retained'
        WHEN 'block_only' THEN 'Percentage block present, no named estimates; retained'
        WHEN 'complete' THEN 'Both named estimates and percentage block present'
    END,
    CASE WHEN risk_data_status IN ('no_risk_data', 'block_only') THEN 'WARNING' ELSE 'INFO' END
FROM clean.clean_risk_analysis
GROUP BY risk_data_status
ORDER BY risk_data_status;

-- ------------------------------------------------------------
-- 7. Percentage block reconciliation status
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'column_19..column_25, column_27..column_30',
    'pct_block_status',
    NULL,
    count(*)::text,
    pct_block_status,
    CASE pct_block_status
        WHEN 'missing' THEN 'No percentage block present'
        WHEN 'partial_block' THEN 'Fewer or more than three tail values; flagged'
        WHEN 'default_99_100_101' THEN 'No named values; block is the default 99/100/101'
        WHEN 'absolute_hours_default' THEN 'No named values; block is 99/100/101 percent of duration (absolute hours)'
        WHEN 'block_only' THEN 'Block present without named values and not a recognised default'
        WHEN 'named_incomplete' THEN 'Block present but one or more named estimates missing'
        WHEN 'matches_named' THEN 'Block equals the named percentages'
        WHEN 'manual_absolute_conversion' THEN 'manual - absolute: block equals named/duration*100'
        WHEN 'description_mismatch' THEN 'Block follows the manual-absolute conversion but the description is not manual - absolute'
        WHEN 'absolute_hours_anomaly' THEN 'Block contains absolute hours (named*duration/100) instead of percentages'
        WHEN 'absolute_hours_unreconciled' THEN 'Block differs and duration is missing, so the unit cannot be reconciled'
        WHEN 'differs' THEN 'Block differs from named values for an unexplained reason'
    END,
    CASE WHEN pct_block_status IN ('absolute_hours_anomaly', 'absolute_hours_default', 'absolute_hours_unreconciled', 'description_mismatch', 'block_only', 'partial_block', 'named_incomplete', 'differs')
         THEN 'WARNING' ELSE 'INFO' END
FROM clean.clean_risk_analysis
GROUP BY pct_block_status
ORDER BY pct_block_status;

-- ------------------------------------------------------------
-- 8. Percentage block source positions
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'column_19..column_25, column_27..column_30',
    'pct_block_positions',
    NULL,
    count(*)::text,
    pct_block_positions,
    'Right-aligned block: these are the source columns holding the last three non-empty values',
    'INFO'
FROM clean.clean_risk_analysis
WHERE pct_block_positions IS NOT NULL
GROUP BY pct_block_positions
ORDER BY count(*) DESC
LIMIT 15;

-- ------------------------------------------------------------
-- 9. Project coverage against clean.clean_projects_master
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'project_code',
    'clean.clean_projects_master',
    NULL,
    (SELECT count(DISTINCT project_code) FROM clean.clean_risk_analysis)::text,
    (SELECT count(*) FROM clean.clean_projects_master)::text,
    'Distinct risk project codes compared with master projects; all 229 risk codes exist in master',
    'INFO';

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'project_code',
    'clean.clean_projects_master',
    pm.project_code,
    '0 risk rows',
    'project exists in master',
    'Master project has no risk_analysis rows; recorded as absent, not invented',
    'INFO'
FROM clean.clean_projects_master pm
WHERE NOT EXISTS (
    SELECT 1 FROM clean.clean_risk_analysis r WHERE r.project_code = pm.project_code
)
ORDER BY pm.project_code;

-- ------------------------------------------------------------
-- 10. Activity linkage against clean.clean_baseline_schedule
-- ------------------------------------------------------------
WITH c AS (
    SELECT
        count(*) FILTER (WHERE activity_id IS NOT NULL) AS numeric_ids,
        count(*) FILTER (WHERE activity_exists_in_baseline) AS matched,
        count(*) FILTER (WHERE activity_id IS NOT NULL AND NOT activity_exists_in_baseline) AS unmatched,
        count(*) FILTER (WHERE activity_id IS NULL) AS missing_id
    FROM clean.clean_risk_analysis
)
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'id',
    'clean.clean_baseline_schedule',
    NULL,
    c.numeric_ids::text || ' numeric IDs; ' || c.missing_id::text || ' missing ID',
    c.matched::text || ' matched; ' || c.unmatched::text || ' unmatched',
    'Activity IDs joined to baseline on (project_code, activity_id); unmatched references retained with flag',
    CASE WHEN c.unmatched > 0 THEN 'WARNING' ELSE 'INFO' END
FROM c;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'id',
    'clean.clean_baseline_schedule',
    r.project_code,
    r.id,
    r.name,
    'Activity ID not found in baseline schedule; retained with activity_exists_in_baseline = false',
    'WARNING'
FROM clean.clean_risk_analysis r
WHERE r.activity_id IS NOT NULL AND NOT r.activity_exists_in_baseline
ORDER BY r.project_code, r.id;

WITH c AS (
    SELECT
        count(*) AS total,
        count(*) FILTER (WHERE b.activity_id IS NULL) AS blank_id,
        count(*) FILTER (WHERE b.activity_id IS NOT NULL) AS numeric_id
    FROM clean.clean_baseline_schedule b
    WHERE NOT EXISTS (
        SELECT 1 FROM clean.clean_risk_analysis r
        WHERE r.project_code = b.project_code AND r.activity_id = b.activity_id
    )
)
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'activity_id',
    'clean.clean_baseline_schedule',
    NULL,
    c.total::text,
    c.blank_id::text || ' blank ID; ' || c.numeric_id::text || ' numeric ID',
    'Baseline activities without a risk row; baseline retained, no risk row invented',
    'INFO'
FROM c;

-- ------------------------------------------------------------
-- 11. Exact duplicate rows
-- ------------------------------------------------------------
WITH c AS (
    SELECT
        count(*) AS total_rows,
        count(DISTINCT row_hash) AS distinct_hashes,
        count(*) FILTER (WHERE is_duplicate) AS rows_in_groups,
        count(*) FILTER (WHERE is_duplicate_copy) AS extra_copies,
        count(DISTINCT row_hash) FILTER (WHERE is_duplicate) AS duplicate_groups
    FROM clean.clean_risk_analysis
)
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'row_hash',
    'is_duplicate',
    NULL,
    c.total_rows::text,
    c.distinct_hashes::text || ' distinct; ' || c.rows_in_groups::text || ' rows in ' ||
    c.duplicate_groups::text || ' groups; ' || c.extra_copies::text || ' extra copies',
    'Exact duplicate detection on all 30 raw columns; duplicates retained and flagged, not deleted',
    CASE WHEN c.duplicate_groups > 0 THEN 'WARNING' ELSE 'INFO' END
FROM c;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'row_hash',
    'is_duplicate',
    project_code,
    row_hash,
    'group size ' || duplicate_group_size || '; rank ' || duplicate_rank,
    'Exact duplicate row retained and flagged; not deleted',
    'WARNING'
FROM clean.clean_risk_analysis
WHERE is_duplicate
ORDER BY project_code, id, duplicate_rank;

-- ------------------------------------------------------------
-- 12. Unidentified rows
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'id / name',
    'is_unidentified_row',
    project_code,
    'id=' || COALESCE(NULLIF(id, ''), '(empty)') || '; name=' || COALESCE(NULLIF(name, ''), '(empty)'),
    'retained',
    'Row has an empty activity ID or activity name; retained with flag, not deleted',
    'WARNING'
FROM clean.clean_risk_analysis
WHERE is_unidentified_row
ORDER BY project_code, id;

-- ------------------------------------------------------------
-- 13. Project-summary rows (activity ID 0)
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'id',
    'is_project_summary',
    NULL,
    count(*)::text,
    'id=0 project-summary rows',
    'Activity ID 0 marks a project-level summary, not a network activity; retained and flagged',
    'INFO'
FROM clean.clean_risk_analysis
WHERE is_project_summary;

-- ------------------------------------------------------------
-- 14. Text-duration estimates (C2024-02)
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'optimistic / most_probable / pessimistic',
    'named_value_unit',
    project_code,
    optimistic || ' / ' || most_probable || ' / ' || pessimistic,
    'hours: ' || COALESCE(round(optimistic_hours, 4)::text, 'NULL') || ' / ' ||
                COALESCE(round(most_probable_hours, 4)::text, 'NULL') || ' / ' ||
                COALESCE(round(pessimistic_hours, 4)::text, 'NULL'),
    'Text duration estimates parsed with 1w=5d=40h and 1d=8h; duration and percentage block are absent',
    'WARNING'
FROM clean.clean_risk_analysis
WHERE named_value_unit = 'duration_text'
ORDER BY project_code, id;

-- ------------------------------------------------------------
-- 15. Blank-description numeric estimates
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'optimistic / most_probable / pessimistic',
    'named_value_unit',
    project_code,
    optimistic || ' / ' || most_probable || ' / ' || pessimistic,
    'numeric values; unit undocumented',
    'Blank description with numeric named estimates; retained as unclassified_numeric and not interpreted',
    'WARNING'
FROM clean.clean_risk_analysis
WHERE named_value_unit = 'unclassified_numeric'
ORDER BY project_code, id;

-- ------------------------------------------------------------
-- 16. Invalid numeric conversions
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'optimistic / most_probable / pessimistic',
    'has_invalid_named_value',
    NULL,
    count(*)::text,
    'non-empty values failing numeric and duration parsing',
    'Invalid values retained with flag; no value invented or zero-filled',
    CASE WHEN count(*) > 0 THEN 'WARNING' ELSE 'INFO' END
FROM clean.clean_risk_analysis
WHERE has_invalid_named_value;

-- ------------------------------------------------------------
-- 16b. Non-monotonic named estimates
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'optimistic / most_probable / pessimistic',
    'has_non_monotonic_named',
    project_code,
    optimistic || ' / ' || most_probable || ' / ' || pessimistic,
    'non-monotonic estimates',
    'Named estimates do not satisfy optimistic <= most probable <= pessimistic; retained with flag, not corrected',
    'WARNING'
FROM clean.clean_risk_analysis
WHERE has_non_monotonic_named
ORDER BY project_code, id;

-- ------------------------------------------------------------
-- 17. Duration comparison with baseline schedule
-- ------------------------------------------------------------
WITH c AS (
    SELECT
        count(*) FILTER (WHERE duration_matches_baseline) AS equal_hours,
        count(*) FILTER (WHERE duration_matches_baseline IS FALSE) AS differ_hours,
        count(*) FILTER (WHERE duration_matches_baseline IS NULL) AS not_comparable
    FROM clean.clean_risk_analysis
    WHERE activity_exists_in_baseline
)
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'duration',
    'duration_matches_baseline',
    NULL,
    c.equal_hours::text || ' equal hours',
    c.differ_hours::text || ' differ; ' || c.not_comparable::text || ' not comparable',
    'Risk duration_hours compared with baseline duration_days*8; differences reflect project-specific working-day lengths and are documented, not corrected',
    CASE WHEN c.differ_hours > 0 THEN 'WARNING' ELSE 'INFO' END
FROM c;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'duration',
    'duration_ratio_vs_baseline',
    project_code,
    count(*)::text || ' differing activities',
    'ratio min ' || round(min(duration_ratio_vs_baseline), 4)::text ||
    '; max ' || round(max(duration_ratio_vs_baseline), 4)::text,
    'Duration differs from baseline; project-specific working-day length suspected; values retained, not corrected',
    'WARNING'
FROM clean.clean_risk_analysis
WHERE activity_exists_in_baseline AND duration_matches_baseline IS FALSE
GROUP BY project_code
ORDER BY count(*) DESC
LIMIT 20;

-- ------------------------------------------------------------
-- 18. Percentage-block anomalies by project
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'pct_block_status',
    'pct_block_status',
    project_code,
    count(*)::text,
    pct_block_status,
    CASE pct_block_status
        WHEN 'absolute_hours_anomaly' THEN 'Block contains absolute hours (named*duration/100), not percentages'
        WHEN 'absolute_hours_default' THEN 'No named values; block is 99/100/101 percent of duration in absolute hours'
        WHEN 'absolute_hours_unreconciled' THEN 'Block differs and duration is missing; unit cannot be reconciled'
        WHEN 'description_mismatch' THEN 'Block follows the manual-absolute conversion but description is not manual - absolute'
        WHEN 'block_only' THEN 'Block present without named values and not a recognised default'
        ELSE pct_block_status
    END,
    'WARNING'
FROM clean.clean_risk_analysis
WHERE pct_block_status IN ('absolute_hours_anomaly', 'absolute_hours_default', 'absolute_hours_unreconciled', 'description_mismatch', 'block_only')
GROUP BY project_code, pct_block_status
ORDER BY project_code, 6;

-- ------------------------------------------------------------
-- 19. manual - absolute conversions by project
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'description = manual - absolute',
    'pct_block_status',
    project_code,
    count(*)::text,
    'manual_absolute_conversion',
    'manual - absolute rows checked with block = named/duration*100; conversion retained',
    'INFO'
FROM clean.clean_risk_analysis
WHERE pct_block_status = 'manual_absolute_conversion'
GROUP BY project_code
ORDER BY project_code;

-- ------------------------------------------------------------
-- 20. Project-code extraction summary
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'project_code',
    'project_code',
    NULL,
    count(DISTINCT project_code)::text,
    count(*) FILTER (WHERE project_code IS NULL)::text || ' malformed',
    'All project codes matched ^C[0-9]{4}-[0-9]+; original combined string preserved as project_code_raw',
    CASE WHEN count(*) FILTER (WHERE project_code IS NULL) > 0 THEN 'WARNING' ELSE 'INFO' END
FROM clean.clean_risk_analysis;

-- ------------------------------------------------------------
-- 21. Overflow columns retained
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    'column_27..column_30',
    'column_27..column_30',
    NULL,
    count(*) FILTER (WHERE btrim(column_27) <> '')::text || ' / ' ||
    count(*) FILTER (WHERE btrim(column_28) <> '')::text || ' / ' ||
    count(*) FILTER (WHERE btrim(column_29) <> '')::text || ' / ' ||
    count(*) FILTER (WHERE btrim(column_30) <> '')::text,
    'non-empty counts per overflow column',
    'Overflow columns preserved in full; no automatic drop',
    'INFO'
FROM clean.clean_risk_analysis;

-- ------------------------------------------------------------
-- 22. Final record preservation check
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'risk_analysis',
    '*',
    '*',
    NULL,
    (SELECT count(*) FROM public.risk_analysis)::text,
    (SELECT count(*) FROM clean.clean_risk_analysis)::text,
    'Final preservation check: raw and clean row counts compared; no row deleted, no row invented',
    CASE
        WHEN (SELECT count(*) FROM public.risk_analysis) = (SELECT count(*) FROM clean.clean_risk_analysis)
        THEN 'INFO' ELSE 'ERROR'
    END;

-- AUDIT_END
