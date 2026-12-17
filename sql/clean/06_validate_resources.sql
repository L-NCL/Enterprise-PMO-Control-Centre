-- ============================================================
-- PHASE 6 VALIDATION: RESOURCES
-- Read-only validation report. No data is modified.
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off

\echo '============================================================'
\echo 'PHASE 6 VALIDATION: RESOURCES'
\echo '============================================================'

-- ------------------------------------------------------------
-- 1. Row counts and final preservation checksum
-- ------------------------------------------------------------
\echo ''
\echo '=== 1. ROW COUNTS ==='
SELECT 'raw' AS layer, count(*) AS rows FROM public.resources
UNION ALL
SELECT 'clean', count(*) FROM clean.clean_resources;

SELECT
    (SELECT count(*) FROM public.resources) AS raw_rows,
    (SELECT count(*) FROM clean.clean_resources) AS clean_rows,
    (SELECT count(*) FROM public.resources) - (SELECT count(*) FROM clean.clean_resources) AS difference;

\echo '--- Row-hash checksum (raw vs clean) ---'
WITH raw AS (
    SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) AS checksum
    FROM public.resources r
), clean AS (
    SELECT md5(string_agg(row_hash, '' ORDER BY row_hash)) AS checksum
    FROM clean.clean_resources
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
    (SELECT count(DISTINCT project_code) FROM clean.clean_resources) AS distinct_projects,
    (SELECT count(*) FROM clean.clean_projects_master) AS master_projects,
    count(*) FILTER (WHERE project_exists_in_master) AS rows_with_master,
    count(*) FILTER (WHERE NOT project_exists_in_master) AS rows_without_master
FROM clean.clean_resources;

\echo '--- Malformed project codes ---'
SELECT
    count(*) FILTER (WHERE project_code IS NULL) AS malformed_extracted_codes,
    count(*) FILTER (WHERE project_code_raw !~ '^C[0-9]{4}-[0-9]+ ') AS bad_raw_format
FROM clean.clean_resources;

\echo '--- Master projects with no resource rows ---'
SELECT pm.project_code, pm.project_name
FROM clean.clean_projects_master pm
WHERE NOT EXISTS (SELECT 1 FROM clean.clean_resources r WHERE r.project_code = pm.project_code)
ORDER BY pm.project_code;

-- ------------------------------------------------------------
-- 3. Resource ID uniqueness
-- ------------------------------------------------------------
\echo ''
\echo '=== 3. RESOURCE ID UNIQUENESS ==='
SELECT
    count(*) AS rows,
    count(resource_id) AS numeric_ids,
    count(DISTINCT resource_id) AS distinct_numeric_ids,
    count(*) FILTER (WHERE missing_resource_id) AS missing_ids,
    count(*) FILTER (WHERE is_duplicate_resource_id) AS duplicate_id_rows
FROM clean.clean_resources;

\echo '--- Duplicate (project_code, resource_id) pairs ---'
SELECT project_code, resource_id, count(*) AS rows
FROM clean.clean_resources
WHERE resource_id IS NOT NULL
GROUP BY project_code, resource_id
HAVING count(*) > 1
ORDER BY project_code, resource_id;

\echo '--- Rows with no resource ID ---'
SELECT project_code, id, name, resource_type, is_blank_summary_row
FROM clean.clean_resources
WHERE resource_id IS NULL
ORDER BY project_code;

-- ------------------------------------------------------------
-- 4. Resource type distribution
-- ------------------------------------------------------------
\echo ''
\echo '=== 4. RESOURCE TYPE DISTRIBUTION ==='
SELECT COALESCE(NULLIF(btrim(type), ''), '(blank)') AS raw_type, count(*) AS rows
FROM clean.clean_resources
GROUP BY 1
ORDER BY rows DESC, 1;

SELECT COALESCE(resource_type, '(missing)') AS standard_type, count(*) AS rows
FROM clean.clean_resources
GROUP BY 1
ORDER BY rows DESC, 1;

SELECT
    count(*) FILTER (WHERE resource_type_recognised) AS recognised,
    count(*) FILTER (WHERE NOT has_resource_type) AS missing,
    count(*) FILTER (WHERE has_resource_type AND NOT resource_type_recognised) AS unrecognised
FROM clean.clean_resources;

-- ------------------------------------------------------------
-- 5. Availability parsing success and failure
-- ------------------------------------------------------------
\echo ''
\echo '=== 5. AVAILABILITY PARSING ==='
SELECT availability_class, availability_parse_status, count(*) AS rows
FROM clean.clean_resources
GROUP BY availability_class, availability_parse_status
ORDER BY availability_class, availability_parse_status;

SELECT
    count(*) FILTER (WHERE availability_parse_status = 'parsed') AS parsed,
    count(*) FILTER (WHERE availability_parse_status = 'unclassified') AS unclassified,
    count(*) FILTER (WHERE availability_parse_status = 'missing') AS missing,
    round(100.0 * count(*) FILTER (WHERE availability_parse_status = 'parsed') / count(*), 2) AS parsed_pct
FROM clean.clean_resources;

\echo '--- Parsed capacity ranges by class ---'
SELECT availability_class,
       count(*) AS rows,
       min(availability_capacity) AS min_capacity,
       max(availability_capacity) AS max_capacity,
       count(*) FILTER (WHERE availability_percent IS NOT NULL) AS with_percent,
       min(availability_percent) AS min_percent,
       max(availability_percent) AS max_percent
FROM clean.clean_resources
WHERE availability_parse_status = 'parsed'
GROUP BY availability_class
ORDER BY availability_class;

\echo '--- Unclassified availability values (preserved raw) ---'
SELECT availability_raw, count(*) AS rows
FROM clean.clean_resources
WHERE availability_class = 'unclassified_text'
GROUP BY availability_raw
ORDER BY rows DESC, availability_raw;

-- ------------------------------------------------------------
-- 6. Financial conversion results
-- ------------------------------------------------------------
\echo ''
\echo '=== 6. FINANCIAL CONVERSION ==='
SELECT v.field,
       v.raw_nonblank,
       v.typed,
       v.nulls,
       v.invalid,
       v.zeros,
       v.min_value,
       v.max_value
FROM (
    SELECT 'Cost/Use' AS field,
           count(*) FILTER (WHERE NOT missing_cost_use) AS raw_nonblank,
           count(cost_use_value) AS typed,
           count(*) FILTER (WHERE missing_cost_use) AS nulls,
           count(*) FILTER (WHERE NOT missing_cost_use AND cost_use_value IS NULL) AS invalid,
           count(*) FILTER (WHERE cost_use_value = 0) AS zeros,
           min(cost_use_value) AS min_value,
           max(cost_use_value) AS max_value
    FROM clean.clean_resources
    UNION ALL
    SELECT 'Cost/Unit',
           count(*) FILTER (WHERE NOT missing_cost_unit),
           count(cost_unit_value),
           count(*) FILTER (WHERE missing_cost_unit),
           count(*) FILTER (WHERE NOT missing_cost_unit AND cost_unit_value IS NULL),
           count(*) FILTER (WHERE cost_unit_value = 0),
           min(cost_unit_value), max(cost_unit_value)
    FROM clean.clean_resources
    UNION ALL
    SELECT 'Total Cost',
           count(*) FILTER (WHERE NOT missing_total_cost),
           count(total_cost_value),
           count(*) FILTER (WHERE missing_total_cost),
           count(*) FILTER (WHERE NOT missing_total_cost AND total_cost_value IS NULL),
           count(*) FILTER (WHERE total_cost_value = 0),
           min(total_cost_value), max(total_cost_value)
    FROM clean.clean_resources
) v;

\echo '--- Total Cost reconciliation investigation ---'
SELECT
    count(*) AS rows_with_all_three,
    count(*) FILTER (WHERE total_cost_value > 0 AND cost_unit_value > 0) AS positive_total_and_rate,
    count(*) FILTER (WHERE total_cost_value = 0 AND cost_unit_value > 0) AS zero_total_positive_rate,
    count(*) FILTER (WHERE total_cost_value > 0 AND cost_unit_value = 0) AS positive_total_zero_rate,
    count(*) FILTER (WHERE total_cost_value > 0 AND cost_use_value > 0) AS positive_total_and_use
FROM clean.clean_resources
WHERE NOT missing_cost_use AND NOT missing_cost_unit AND NOT missing_total_cost;

-- ------------------------------------------------------------
-- 7. Missing values by field
-- ------------------------------------------------------------
\echo ''
\echo '=== 7. MISSING VALUES ==='
SELECT 'resource_id' AS field, count(*) FILTER (WHERE missing_resource_id) AS missing,
       round(100.0 * count(*) FILTER (WHERE missing_resource_id) / count(*), 2) AS pct
FROM clean.clean_resources
UNION ALL
SELECT 'resource_name', count(*) FILTER (WHERE missing_resource_name),
       round(100.0 * count(*) FILTER (WHERE missing_resource_name) / count(*), 2)
FROM clean.clean_resources
UNION ALL
SELECT 'resource_type', count(*) FILTER (WHERE missing_resource_type),
       round(100.0 * count(*) FILTER (WHERE missing_resource_type) / count(*), 2)
FROM clean.clean_resources
UNION ALL
SELECT 'availability', count(*) FILTER (WHERE missing_availability),
       round(100.0 * count(*) FILTER (WHERE missing_availability) / count(*), 2)
FROM clean.clean_resources
UNION ALL
SELECT 'cost_use', count(*) FILTER (WHERE missing_cost_use),
       round(100.0 * count(*) FILTER (WHERE missing_cost_use) / count(*), 2)
FROM clean.clean_resources
UNION ALL
SELECT 'cost_unit', count(*) FILTER (WHERE missing_cost_unit),
       round(100.0 * count(*) FILTER (WHERE missing_cost_unit) / count(*), 2)
FROM clean.clean_resources
UNION ALL
SELECT 'assigned_to', count(*) FILTER (WHERE missing_assigned_to),
       round(100.0 * count(*) FILTER (WHERE missing_assigned_to) / count(*), 2)
FROM clean.clean_resources
UNION ALL
SELECT 'total_cost', count(*) FILTER (WHERE missing_total_cost),
       round(100.0 * count(*) FILTER (WHERE missing_total_cost) / count(*), 2)
FROM clean.clean_resources;

-- ------------------------------------------------------------
-- 8. Resource assignments
-- ------------------------------------------------------------
\echo ''
\echo '=== 8. RESOURCE ASSIGNMENTS ==='
SELECT
    (SELECT count(*) FROM clean.clean_resource_activity_assignments) AS assignment_rows,
    (SELECT count(DISTINCT (project_code, resource_id)) FROM clean.clean_resource_activity_assignments) AS resources_with_assignments,
    (SELECT count(*) FROM clean.clean_resources WHERE NOT missing_assigned_to) AS resource_rows_with_text,
    (SELECT count(*) FROM clean.clean_resources WHERE has_assignments) AS resource_rows_parsed;

SELECT assignment_parse_status, count(*) AS segments,
       min(allocation_quantity) AS min_quantity,
       max(allocation_quantity) AS max_quantity,
       count(*) FILTER (WHERE allocation_quantity IS NULL) AS null_quantity,
       count(*) FILTER (WHERE allocation_quantity = 0) AS zero_quantity
FROM clean.clean_resource_activity_assignments
GROUP BY assignment_parse_status
ORDER BY assignment_parse_status;

\echo '--- Activity linkage ---'
SELECT
    count(*) AS segments,
    count(*) FILTER (WHERE activity_exists_in_baseline) AS matched,
    count(*) FILTER (WHERE NOT activity_exists_in_baseline) AS unmatched,
    count(*) FILTER (WHERE activity_id IS NULL) AS missing_activity_id
FROM clean.clean_resource_activity_assignments;

\echo '--- Unmatched assignments (should be empty) ---'
SELECT project_code, resource_id, resource_name, assignment_raw, activity_id
FROM clean.clean_resource_activity_assignments
WHERE NOT activity_exists_in_baseline
ORDER BY project_code, resource_id, segment_ordinal;

\echo '--- Assignment name mismatches ---'
SELECT project_code, resource_id, resource_name, assignment_raw, resource_name_in_assignment
FROM clean.clean_resource_activity_assignments
WHERE assignment_name_mismatch
ORDER BY project_code, resource_id, segment_ordinal;

\echo '--- Malformed assignments (should be empty) ---'
SELECT project_code, resource_id, assignment_raw
FROM clean.clean_resource_activity_assignments
WHERE assignment_parse_status = 'malformed'
ORDER BY project_code, resource_id, segment_ordinal;

\echo '--- Unit-marker F assignments ---'
SELECT project_code, resource_id, assignment_raw, allocation_quantity, allocation_unit_marker, resource_name_in_assignment
FROM clean.clean_resource_activity_assignments
WHERE allocation_unit_marker IS NOT NULL
ORDER BY project_code, resource_id, segment_ordinal
LIMIT 10;

-- ------------------------------------------------------------
-- 9. Overflow field investigation
-- ------------------------------------------------------------
\echo ''
\echo '=== 9. OVERFLOW FIELDS ==='
SELECT field_count, row_count, note
FROM staging.resources_csv_shape
ORDER BY field_count;

SELECT project_code_raw, id, name, total_cost, column_10, column_20,
       cost_share_pct, project_cost_grand_total, cost_share_matches_total, is_blank_summary_row
FROM clean.clean_resources
WHERE has_overflow_fields
ORDER BY resource_id NULLS LAST;

SELECT
    count(*) FILTER (WHERE btrim(column_10) <> '') AS column_10_nonempty,
    count(*) FILTER (WHERE btrim(column_11) <> '') AS column_11_nonempty,
    count(*) FILTER (WHERE btrim(column_12) <> '') AS column_12_nonempty,
    count(*) FILTER (WHERE btrim(column_13) <> '') AS column_13_nonempty,
    count(*) FILTER (WHERE btrim(column_14) <> '') AS column_14_nonempty,
    count(*) FILTER (WHERE btrim(column_15) <> '') AS column_15_nonempty,
    count(*) FILTER (WHERE btrim(column_16) <> '') AS column_16_nonempty,
    count(*) FILTER (WHERE btrim(column_17) <> '') AS column_17_nonempty,
    count(*) FILTER (WHERE btrim(column_18) <> '') AS column_18_nonempty,
    count(*) FILTER (WHERE btrim(column_19) <> '') AS column_19_nonempty,
    count(*) FILTER (WHERE btrim(column_20) <> '') AS column_20_nonempty
FROM clean.clean_resources;

-- ------------------------------------------------------------
-- 10. Final preservation check and verdict
-- ------------------------------------------------------------
\echo ''
\echo '=== 10. FINAL PRESERVATION CHECK AND VERDICT ==='
WITH checks AS (
    SELECT
        (SELECT count(*) FROM public.resources) AS raw_rows,
        (SELECT count(*) FROM clean.clean_resources) AS clean_rows,
        (SELECT count(*) FROM clean.clean_resources WHERE NOT project_exists_in_master) AS project_misses,
        (SELECT count(*) FROM clean.clean_resources
         WHERE (NOT missing_cost_use AND cost_use_value IS NULL)
            OR (NOT missing_cost_unit AND cost_unit_value IS NULL)
            OR (NOT missing_total_cost AND total_cost_value IS NULL)) AS invalid_financials,
        (SELECT count(*) FROM clean.clean_resource_activity_assignments
         WHERE assignment_parse_status = 'malformed') AS malformed_assignments,
        (SELECT count(*) FROM clean.clean_resource_activity_assignments
         WHERE NOT activity_exists_in_baseline) AS unmatched_assignments,
        (SELECT md5(string_agg(md5(r::text), '' ORDER BY md5(r::text))) FROM public.resources r) AS raw_checksum,
        (SELECT md5(string_agg(row_hash, '' ORDER BY row_hash)) FROM clean.clean_resources) AS clean_checksum
)
SELECT
    CASE
        WHEN raw_rows = clean_rows
         AND raw_checksum = clean_checksum
         AND project_misses = 0
         AND invalid_financials = 0
         AND malformed_assignments = 0
         AND unmatched_assignments = 0
        THEN 'PHASE 6 PASSED'
        ELSE 'PHASE 6 FAILED'
    END AS verdict,
    raw_rows,
    clean_rows,
    raw_checksum = clean_checksum AS checksum_match,
    project_misses,
    invalid_financials,
    malformed_assignments,
    unmatched_assignments
FROM checks;

\echo ''
\echo 'Note: 107 unclassified availability values, 60 missing availability values,'
\echo '17 missing types, 1 blank summary row, 1 assignment name mismatch and'
\echo '317 missing assigned-to strings are documented exceptions, not failures.'
\echo 'They are retained and flagged, never deleted or invented.'
\echo '============================================================'
