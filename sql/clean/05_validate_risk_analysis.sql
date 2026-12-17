-- ============================================================
-- PHASE 5 VALIDATION: RISK ANALYSIS
-- Read-only validation report. No data is modified.
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off

\echo '============================================================'
\echo 'PHASE 5 VALIDATION: RISK ANALYSIS'
\echo '============================================================'

-- ------------------------------------------------------------
-- 1. Row counts and final preservation checksum
-- ------------------------------------------------------------
\echo ''
\echo '=== 1. ROW COUNTS ==='
SELECT 'raw' AS layer, count(*) AS rows FROM public.risk_analysis
UNION ALL
SELECT 'clean', count(*) FROM clean.clean_risk_analysis;

SELECT
    (SELECT count(*) FROM public.risk_analysis) AS raw_rows,
    (SELECT count(*) FROM clean.clean_risk_analysis) AS clean_rows,
    (SELECT count(*) FROM public.risk_analysis) - (SELECT count(*) FROM clean.clean_risk_analysis) AS difference;

\echo '--- Row-hash checksum (raw vs clean) ---'
WITH raw AS (
    SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) AS checksum
    FROM public.risk_analysis r
), clean AS (
    SELECT md5(string_agg(row_hash, '' ORDER BY row_hash)) AS checksum
    FROM clean.clean_risk_analysis
)
SELECT raw.checksum AS raw_checksum, clean.checksum AS clean_checksum,
       raw.checksum = clean.checksum AS checksum_match
FROM raw, clean;

-- ------------------------------------------------------------
-- 2. Project coverage
-- ------------------------------------------------------------
\echo ''
\echo '=== 2. PROJECT COVERAGE ==='
SELECT
    (SELECT count(DISTINCT project_code) FROM clean.clean_risk_analysis) AS distinct_projects,
    (SELECT count(*) FROM clean.clean_projects_master) AS master_projects,
    count(*) FILTER (WHERE project_exists_in_master) AS rows_with_master,
    count(*) FILTER (WHERE NOT project_exists_in_master) AS rows_without_master
FROM clean.clean_risk_analysis;

\echo '--- Master projects with no risk rows ---'
SELECT pm.project_code, pm.project_name
FROM clean.clean_projects_master pm
WHERE NOT EXISTS (
    SELECT 1 FROM clean.clean_risk_analysis r WHERE r.project_code = pm.project_code
)
ORDER BY pm.project_code;

\echo '--- Malformed project codes ---'
SELECT
    count(*) FILTER (WHERE project_code IS NULL) AS malformed_extracted_codes,
    count(*) FILTER (WHERE project_code_raw !~ '^C[0-9]{4}-[0-9]+ ') AS bad_raw_format
FROM clean.clean_risk_analysis;

-- ------------------------------------------------------------
-- 3. Activity counts
-- ------------------------------------------------------------
\echo ''
\echo '=== 3. ACTIVITY COUNTS ==='
SELECT
    count(DISTINCT activity_id) AS distinct_numeric_ids,
    count(DISTINCT id) AS distinct_raw_ids,
    count(*) FILTER (WHERE activity_id IS NULL) AS missing_ids,
    count(*) FILTER (WHERE is_project_summary) AS project_summary_rows,
    count(DISTINCT (project_code, activity_id)) AS distinct_project_activity,
    count(*) FILTER (WHERE NOT is_project_summary) AS non_summary_rows
FROM clean.clean_risk_analysis;

\echo '--- Duplicate (project_code, activity_id) pairs ---'
SELECT project_code, activity_id, count(*) AS rows
FROM clean.clean_risk_analysis
WHERE activity_id IS NOT NULL
GROUP BY project_code, activity_id
HAVING count(*) > 1
ORDER BY project_code, activity_id;

-- ------------------------------------------------------------
-- 4. Missing values per important field
-- ------------------------------------------------------------
\echo ''
\echo '=== 4. MISSING VALUES ==='
SELECT 'project_code' AS field, count(*) FILTER (WHERE missing_project_code) AS missing,
       round(100.0 * count(*) FILTER (WHERE missing_project_code) / count(*), 2) AS pct
FROM clean.clean_risk_analysis
UNION ALL
SELECT 'activity_id', count(*) FILTER (WHERE missing_activity_id),
       round(100.0 * count(*) FILTER (WHERE missing_activity_id) / count(*), 2)
FROM clean.clean_risk_analysis
UNION ALL
SELECT 'activity_name', count(*) FILTER (WHERE missing_activity_name),
       round(100.0 * count(*) FILTER (WHERE missing_activity_name) / count(*), 2)
FROM clean.clean_risk_analysis
UNION ALL
SELECT 'duration', count(*) FILTER (WHERE missing_duration),
       round(100.0 * count(*) FILTER (WHERE missing_duration) / count(*), 2)
FROM clean.clean_risk_analysis
UNION ALL
SELECT 'description', count(*) FILTER (WHERE missing_description),
       round(100.0 * count(*) FILTER (WHERE missing_description) / count(*), 2)
FROM clean.clean_risk_analysis
UNION ALL
SELECT 'optimistic', count(*) FILTER (WHERE missing_optimistic),
       round(100.0 * count(*) FILTER (WHERE missing_optimistic) / count(*), 2)
FROM clean.clean_risk_analysis
UNION ALL
SELECT 'most_probable', count(*) FILTER (WHERE missing_most_probable),
       round(100.0 * count(*) FILTER (WHERE missing_most_probable) / count(*), 2)
FROM clean.clean_risk_analysis
UNION ALL
SELECT 'pessimistic', count(*) FILTER (WHERE missing_pessimistic),
       round(100.0 * count(*) FILTER (WHERE missing_pessimistic) / count(*), 2)
FROM clean.clean_risk_analysis
UNION ALL
SELECT 'percentage block', count(*) FILTER (WHERE NOT pct_block_present),
       round(100.0 * count(*) FILTER (WHERE NOT pct_block_present) / count(*), 2)
FROM clean.clean_risk_analysis;

-- ------------------------------------------------------------
-- 5. Invalid conversions and data-quality exceptions
-- ------------------------------------------------------------
\echo ''
\echo '=== 5. INVALID CONVERSIONS / QUALITY FLAGS ==='
SELECT
    count(*) FILTER (WHERE duration_parse_status = 'invalid') AS invalid_duration,
    count(*) FILTER (WHERE has_invalid_named_value) AS invalid_named_values,
    count(*) FILTER (WHERE has_non_monotonic_named) AS non_monotonic_named,
    count(*) FILTER (WHERE is_incomplete_record) AS incomplete_records,
    count(*) FILTER (WHERE is_unidentified_row) AS unidentified_rows
FROM clean.clean_risk_analysis;

\echo '--- Non-monotonic named estimates (O > MP or MP > P) ---'
SELECT project_code, id, description_raw, optimistic, most_probable, pessimistic
FROM clean.clean_risk_analysis
WHERE has_non_monotonic_named
ORDER BY project_code, id;

\echo '--- Invalid named values (should be empty) ---'
SELECT project_code, id, optimistic, most_probable, pessimistic
FROM clean.clean_risk_analysis
WHERE has_invalid_named_value
ORDER BY project_code, id;

-- ------------------------------------------------------------
-- 6. Percentage and multiplier range analysis
-- ------------------------------------------------------------
\echo ''
\echo '=== 6. PERCENTAGE / MULTIPLIER RANGES ==='
\echo 'Interpretation: 80/100/120 means 0.8x / 1.0x / 1.2x activity duration, not probabilities.'
SELECT named_value_unit,
       count(*) AS rows,
       min(optimistic_value) AS min_optimistic,
       max(optimistic_value) AS max_optimistic,
       min(most_probable_value) AS min_most_probable,
       max(most_probable_value) AS max_most_probable,
       min(pessimistic_value) AS min_pessimistic,
       max(pessimistic_value) AS max_pessimistic
FROM clean.clean_risk_analysis
WHERE named_value_unit IN ('percentage', 'absolute_hours')
GROUP BY named_value_unit
ORDER BY named_value_unit;

\echo '--- Text-duration estimates parsed to hours ---'
SELECT count(*) AS rows,
       min(optimistic_hours) AS min_optimistic_hours,
       max(optimistic_hours) AS max_optimistic_hours,
       min(most_probable_hours) AS min_most_probable_hours,
       max(most_probable_hours) AS max_most_probable_hours,
       min(pessimistic_hours) AS min_pessimistic_hours,
       max(pessimistic_hours) AS max_pessimistic_hours
FROM clean.clean_risk_analysis
WHERE named_value_unit = 'duration_text';

\echo '--- Percentage-block ranges ---'
SELECT count(*) AS rows,
       min(pct_block_optimistic) AS min_o,
       max(pct_block_optimistic) AS max_o,
       min(pct_block_most_probable) AS min_mp,
       max(pct_block_most_probable) AS max_mp,
       min(pct_block_pessimistic) AS min_p,
       max(pct_block_pessimistic) AS max_p
FROM clean.clean_risk_analysis
WHERE pct_block_present;

\echo '--- Most common block triplets ---'
SELECT pct_block_optimistic AS optimistic,
       pct_block_most_probable AS most_probable,
       pct_block_pessimistic AS pessimistic,
       count(*) AS rows
FROM clean.clean_risk_analysis
WHERE pct_block_present
GROUP BY 1, 2, 3
ORDER BY rows DESC
LIMIT 10;

\echo '--- Monotonicity check (percentage rows) ---'
SELECT count(*) AS percentage_rows,
       count(*) FILTER (WHERE optimistic_value > most_probable_value OR most_probable_value > pessimistic_value) AS non_monotonic_rows
FROM clean.clean_risk_analysis
WHERE named_value_unit = 'percentage';

-- ------------------------------------------------------------
-- 7. Duplicate analysis
-- ------------------------------------------------------------
\echo ''
\echo '=== 7. DUPLICATE ANALYSIS ==='
SELECT count(*) AS total_rows,
       count(DISTINCT row_hash) AS distinct_hashes,
       count(*) FILTER (WHERE is_duplicate) AS rows_in_duplicate_groups,
       count(*) FILTER (WHERE is_duplicate_copy) AS extra_copies,
       count(DISTINCT row_hash) FILTER (WHERE is_duplicate) AS duplicate_groups
FROM clean.clean_risk_analysis;

\echo '--- Exact duplicate rows (retained and flagged) ---'
SELECT project_code, id, name, row_hash, duplicate_group_size, duplicate_rank
FROM clean.clean_risk_analysis
WHERE is_duplicate
ORDER BY project_code, id, duplicate_rank;

\echo '--- Activity ID 0: legitimate project-level summaries, not duplicates ---'
SELECT count(*) AS project_summary_rows
FROM clean.clean_risk_analysis
WHERE is_project_summary;

-- ------------------------------------------------------------
-- 8. Unmatched project and activity references
-- ------------------------------------------------------------
\echo ''
\echo '=== 8. UNMATCHED REFERENCES ==='
SELECT count(*) FILTER (WHERE NOT project_exists_in_master) AS project_fk_misses,
       count(*) FILTER (WHERE activity_id IS NOT NULL AND NOT activity_exists_in_baseline) AS activity_fk_misses,
       count(*) FILTER (WHERE activity_id IS NULL) AS missing_activity_ids
FROM clean.clean_risk_analysis;

\echo '--- Activity IDs not found in baseline schedule ---'
SELECT project_code, id, name
FROM clean.clean_risk_analysis
WHERE activity_id IS NOT NULL AND NOT activity_exists_in_baseline
ORDER BY project_code, id;

\echo '--- Rows with no activity ID ---'
SELECT project_code, id, name
FROM clean.clean_risk_analysis
WHERE activity_id IS NULL
ORDER BY project_code;

\echo '--- Baseline rows with no risk row ---'
SELECT count(*) AS baseline_rows_without_risk,
       count(*) FILTER (WHERE activity_id IS NULL) AS blank_id_rows,
       count(*) FILTER (WHERE activity_id IS NOT NULL) AS numeric_id_rows
FROM clean.clean_baseline_schedule b
WHERE NOT EXISTS (
    SELECT 1 FROM clean.clean_risk_analysis r
    WHERE r.project_code = b.project_code AND r.activity_id = b.activity_id
);

\echo '--- Duration comparison (risk hours vs baseline days * 8) ---'
SELECT duration_matches_baseline, count(*) AS rows
FROM clean.clean_risk_analysis
WHERE activity_exists_in_baseline
GROUP BY duration_matches_baseline
ORDER BY duration_matches_baseline;

\echo '--- Projects with the most duration differences ---'
SELECT project_code,
       count(*) AS differing_activities,
       round(min(duration_ratio_vs_baseline), 4) AS min_ratio,
       round(max(duration_ratio_vs_baseline), 4) AS max_ratio
FROM clean.clean_risk_analysis
WHERE activity_exists_in_baseline AND duration_matches_baseline IS FALSE
GROUP BY project_code
ORDER BY differing_activities DESC
LIMIT 15;

-- ------------------------------------------------------------
-- 9. Overflow, spacer and unidentified column analysis
-- ------------------------------------------------------------
\echo ''
\echo '=== 9. OVERFLOW / UNIDENTIFIED COLUMNS ==='
SELECT field_count, row_count, note
FROM staging.risk_analysis_csv_shape
ORDER BY field_count;

SELECT
    (SELECT count(*) FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'risk_analysis') AS db_columns,
    (SELECT count(*) FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'risk_analysis' AND column_name = 'column_26') AS column_26_exists;

\echo '--- Empty spacer columns and overflow usage ---'
SELECT
    count(*) FILTER (WHERE btrim(column_8) <> '' OR btrim(column_9) <> '' OR btrim(column_10) <> ''
                      OR btrim(column_11) <> '' OR btrim(column_12) <> '' OR btrim(column_13) <> ''
                      OR btrim(column_14) <> '' OR btrim(column_15) <> '' OR btrim(column_16) <> ''
                      OR btrim(column_17) <> '' OR btrim(column_18) <> '') AS spacer_nonempty,
    count(*) FILTER (WHERE btrim(column_27) <> '') AS column_27_nonempty,
    count(*) FILTER (WHERE btrim(column_28) <> '') AS column_28_nonempty,
    count(*) FILTER (WHERE btrim(column_29) <> '') AS column_29_nonempty,
    count(*) FILTER (WHERE btrim(column_30) <> '') AS column_30_nonempty
FROM clean.clean_risk_analysis;

\echo '--- Tail non-empty value count distribution ---'
SELECT pct_block_tail_value_count AS tail_n, count(*) AS rows
FROM clean.clean_risk_analysis
GROUP BY pct_block_tail_value_count
ORDER BY pct_block_tail_value_count;

\echo '--- Percentage-block source positions (top 10) ---'
SELECT pct_block_positions, count(*) AS rows
FROM clean.clean_risk_analysis
WHERE pct_block_positions IS NOT NULL
GROUP BY pct_block_positions
ORDER BY rows DESC
LIMIT 10;

\echo '--- Unidentified rows ---'
SELECT project_code, id, name, is_project_summary
FROM clean.clean_risk_analysis
WHERE is_unidentified_row
ORDER BY project_code, id;

-- ------------------------------------------------------------
-- 10. Percentage-block reconciliation
-- ------------------------------------------------------------
\echo ''
\echo '=== 10. PERCENTAGE-BLOCK RECONCILIATION ==='
SELECT pct_block_status, count(*) AS rows
FROM clean.clean_risk_analysis
GROUP BY pct_block_status
ORDER BY pct_block_status;

\echo '--- Block anomalies by project ---'
SELECT project_code, pct_block_status, count(*) AS rows
FROM clean.clean_risk_analysis
WHERE pct_block_status IN ('absolute_hours_anomaly', 'absolute_hours_default',
                           'absolute_hours_unreconciled', 'description_mismatch', 'block_only')
GROUP BY project_code, pct_block_status
ORDER BY project_code, pct_block_status;

\echo '--- manual - absolute conversion rows ---'
SELECT count(*) AS manual_absolute_conversion_rows
FROM clean.clean_risk_analysis
WHERE pct_block_status = 'manual_absolute_conversion';

\echo '--- C2019-19 id 6: description mismatch detail ---'
SELECT project_code, id, description_raw, optimistic, most_probable, pessimistic, duration_raw,
       pct_block_optimistic, pct_block_most_probable, pct_block_pessimistic, pct_block_status
FROM clean.clean_risk_analysis
WHERE project_code = 'C2019-19' AND id = '6';

-- ------------------------------------------------------------
-- 11. Final preservation check and verdict
-- ------------------------------------------------------------
\echo ''
\echo '=== 11. FINAL PRESERVATION CHECK AND VERDICT ==='
WITH checks AS (
    SELECT
        (SELECT count(*) FROM public.risk_analysis) AS raw_rows,
        (SELECT count(*) FROM clean.clean_risk_analysis) AS clean_rows,
        (SELECT count(*) FROM clean.clean_risk_analysis WHERE NOT project_exists_in_master) AS project_misses,
        (SELECT count(*) FROM clean.clean_risk_analysis WHERE has_invalid_named_value) AS invalid_named,
        (SELECT count(*) FROM clean.clean_risk_analysis WHERE duration_parse_status = 'invalid') AS invalid_duration,
        (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.risk_analysis r) AS raw_checksum,
        (SELECT md5(string_agg(row_hash, '' ORDER BY row_hash)) FROM clean.clean_risk_analysis) AS clean_checksum
)
SELECT
    CASE
        WHEN raw_rows = clean_rows
         AND raw_checksum = clean_checksum
         AND project_misses = 0
         AND invalid_named = 0
         AND invalid_duration = 0
        THEN 'PHASE 5 PASSED'
        ELSE 'PHASE 5 FAILED'
    END AS verdict,
    raw_rows,
    clean_rows,
    raw_checksum = clean_checksum AS checksum_match,
    project_misses,
    invalid_named,
    invalid_duration
FROM checks;

\echo ''
\echo 'Note: 2 exact duplicate groups, 2 unmatched activity IDs, 1 missing activity ID,'
\echo '5 non-monotonic estimate rows, 323 absolute-hours/description block flags and 27 block-only rows'
\echo 'are documented exceptions, not validation failures. They are retained and flagged, never deleted or corrected by force.'
\echo '============================================================'
