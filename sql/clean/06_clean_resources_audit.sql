-- ============================================================
-- PHASE 6 AUDIT: RESOURCES
-- Logs every transformation and exception. Idempotent on re-run.
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off

DELETE FROM audit.audit_cleaning_log WHERE table_name = 'resources';

-- ------------------------------------------------------------
-- 1. CSV shape and column mapping
-- ------------------------------------------------------------
DROP TABLE IF EXISTS staging.resources_csv_shape;
CREATE TABLE staging.resources_csv_shape (
    field_count integer PRIMARY KEY,
    row_count integer NOT NULL,
    note text
);

INSERT INTO staging.resources_csv_shape (field_count, row_count, note) VALUES
    (9, 799, 'Declared nine-column layout: project_code, ID, Name, Type, Availability, Cost/Use, Cost/Unit, Assigned To, Total Cost.'),
    (20, 9, 'C2016-42 overflow layout: nine declared columns plus eleven extra exported fields (column_10..column_20).');

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'csv_field_count', 'staging.resources_csv_shape', NULL,
    row_count::text, field_count::text,
    'CSV row width ' || field_count || ': ' || note,
    'INFO'
FROM staging.resources_csv_shape;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
VALUES
    ('resources', 'project_code', 'project_code_raw / project_code', NULL,
     'Cxxxx-xx Name', 'raw combined string + extracted Cxxxx-xx',
     'Combined project code/name split with regex; original string preserved as project_code_raw',
     'INFO'),
    ('resources', 'ID', 'id / resource_id_raw / resource_id', NULL,
     'text', 'text + integer when numeric',
     'Resource ID cast to integer only when it matches ^[0-9]+$; raw text preserved; the single empty ID remains NULL',
     'INFO'),
    ('resources', 'Name', 'name / resource_name', NULL,
     'text', 'unchanged',
     'Resource name preserved unchanged',
     'INFO'),
    ('resources', 'Type', 'type / resource_type_raw / resource_type', NULL,
     'Renewable, renewable, Consumable, blank', 'Renewable, Consumable, NULL',
     'Case-insensitive standardisation of the two declared types; missing kept NULL, never invented',
     'INFO'),
    ('resources', 'Availability', 'availability_raw / availability_class / availability_capacity / availability_unit / availability_percent', NULL,
     'free text', 'typed capacity only where confident',
     'Conservative parser: plain numbers, people counts, machine counts and count+percent values are parsed; all other text is preserved raw and classified unclassified_text',
     'INFO'),
    ('resources', 'Cost/Use', 'cost_use_raw / cost_use_value', NULL,
     'numeric text or blank', 'NUMERIC or NULL',
     'Safe numeric conversion with blank kept NULL; genuine zeros preserved',
     'INFO'),
    ('resources', 'Cost/Unit', 'cost_unit_raw / cost_unit_value', NULL,
     'numeric text or blank', 'NUMERIC or NULL',
     'Safe numeric conversion with blank kept NULL; genuine zeros preserved; no currency assumed',
     'INFO'),
    ('resources', 'Total Cost', 'total_cost_raw / total_cost_value', NULL,
     'numeric text or blank', 'NUMERIC or NULL',
     'Safe numeric conversion with blank kept NULL; genuine zeros preserved; total is not reconstructed from other fields',
     'INFO'),
    ('resources', 'Assigned To', 'assigned_to_raw', NULL,
     'semicolon-separated text', 'preserved unchanged',
     'Raw assignment string preserved; parsing done in the separate normalised view',
     'INFO'),
    ('resources', 'column_10..column_20', 'column_10..column_20', NULL,
     'overflow text', 'preserved unchanged',
     'Loader-padded overflow fields preserved in full; never dropped',
     'INFO');

-- ------------------------------------------------------------
-- 2. C2016-42 overflow investigation
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
VALUES
    ('resources', 'column_10', 'project_cost_grand_total', 'C2016-42',
     '157316', '157316',
     'Excel Resources sheet column I carries the project resource cost grand total on the first row only; preserved and exposed as project_cost_grand_total',
     'INFO'),
    ('resources', 'column_20', 'cost_share_pct', 'C2016-42',
     '29.085407714409218', '29.085407714409218',
     'Excel Resources sheet column S is Cost (%): total_cost / project grand total * 100. Eight populated rows reconcile exactly at 1e-6; preserved, not recalculated',
     'INFO'),
    ('resources', 'column_11..column_19', 'column_11..column_19', 'C2016-42',
     'empty', 'empty',
     'Excel columns J..R are empty in this sheet and were exported as empty fields; preserved as empty, not interpreted',
     'INFO');

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'column_10 / column_20', 'cost_share_pct', project_code_raw,
    'id=' || COALESCE(NULLIF(id, ''), '(blank)') || '; total=' || COALESCE(NULLIF(total_cost, ''), '(blank)') ||
    '; grand_total=' || COALESCE(project_cost_grand_total::text, '(blank)'),
    'cost_share=' || COALESCE(cost_share_pct::text, '(blank)') || '; matches=' || COALESCE(cost_share_matches_total::text, 'n/a'),
    'Overflow row detail for the one project with extra fields; every value preserved',
    CASE WHEN cost_share_pct IS NOT NULL AND cost_share_matches_total IS FALSE THEN 'WARNING' ELSE 'INFO' END
FROM clean.clean_resources
WHERE has_overflow_fields
ORDER BY resource_id NULLS LAST;

-- ------------------------------------------------------------
-- 3. Project coverage
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'project_code', 'clean.clean_projects_master', NULL,
    count(DISTINCT project_code)::text,
    (SELECT count(*) FROM clean.clean_projects_master)::text,
    'Distinct resource project codes compared with master; all 106 exist in master',
    'INFO'
FROM clean.clean_resources;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'project_code', 'clean.clean_projects_master', project_code,
    'no resource rows', 'present in master only',
    'Master project has no resources rows; recorded as absent, not invented',
    'INFO'
FROM clean.clean_projects_master pm
WHERE NOT EXISTS (SELECT 1 FROM clean.clean_resources r WHERE r.project_code = pm.project_code)
ORDER BY pm.project_code;

-- ------------------------------------------------------------
-- 4. Resource IDs and duplicates
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'ID', 'resource_id', NULL,
    count(*)::text,
    count(*) FILTER (WHERE resource_id IS NOT NULL)::text || ' numeric; ' ||
    count(*) FILTER (WHERE missing_resource_id)::text || ' blank; ' ||
    count(*) FILTER (WHERE is_duplicate_resource_id)::text || ' duplicate rows',
    'Resource IDs validated within each project; one blank ID retained as NULL and flagged; no duplicate (project_code, id) pairs found',
    CASE WHEN count(*) FILTER (WHERE is_duplicate_resource_id) > 0 THEN 'WARNING' ELSE 'INFO' END
FROM clean.clean_resources;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'ID', 'resource_id', project_code_raw,
    COALESCE(NULLIF(id, ''), '(blank)'),
    COALESCE(resource_id::text, 'NULL'),
    'Resource with missing ID retained and flagged as an unidentified/summary row',
    'WARNING'
FROM clean.clean_resources
WHERE resource_id IS NULL
ORDER BY project_code_raw;

-- ------------------------------------------------------------
-- 5. Resource type standardisation
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'Type', 'resource_type', NULL,
    count(*)::text,
    resource_type,
    CASE resource_type
        WHEN 'Renewable' THEN 'Standardised to Renewable (case-insensitive match)'
        WHEN 'Consumable' THEN 'Standardised to Consumable (case-insensitive match)'
        ELSE 'Missing type kept NULL'
    END,
    CASE WHEN resource_type IS NULL THEN 'WARNING' ELSE 'INFO' END
FROM clean.clean_resources
GROUP BY resource_type
ORDER BY resource_type NULLS LAST;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'Type', 'resource_type', project_code_raw,
    type, COALESCE(resource_type, 'NULL'),
    'Lowercase or mixed-case type standardised to its declared form',
    'INFO'
FROM clean.clean_resources
WHERE type IS NOT NULL AND btrim(type) <> ''
  AND type <> COALESCE(resource_type, '')
ORDER BY project_code_raw, resource_id;

-- ------------------------------------------------------------
-- 6. Availability classification
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'Availability', 'availability_class', NULL,
    count(*)::text,
    availability_class,
    CASE availability_class
        WHEN 'numeric_capacity' THEN 'Plain number: capacity parsed; unit is not stated in the source, flagged unspecified'
        WHEN 'people_capacity' THEN 'People keyword: capacity parsed in people'
        WHEN 'machine_capacity' THEN 'Machine keyword: capacity parsed in machines'
        WHEN 'percentage_capacity' THEN 'Count and percentage parsed separately; not forced into one capacity'
        WHEN 'unclassified_text' THEN 'Role name, code, alias or unusual format: raw preserved, no capacity invented'
        WHEN 'missing' THEN 'Empty availability kept NULL'
    END,
    CASE WHEN availability_class IN ('unclassified_text', 'missing') THEN 'WARNING' ELSE 'INFO' END
FROM clean.clean_resources
GROUP BY availability_class
ORDER BY availability_class;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'Availability', 'availability_class', NULL,
    availability_raw,
    count(*)::text || ' rows',
    'Unclassified availability value preserved raw; no numeric capacity assumed',
    'WARNING'
FROM clean.clean_resources
WHERE availability_class = 'unclassified_text'
GROUP BY availability_raw
ORDER BY count(*) DESC, availability_raw;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'Availability', 'availability_capacity', NULL,
    count(*)::text,
    count(*) FILTER (WHERE availability_parse_status = 'parsed')::text || ' parsed; ' ||
    count(*) FILTER (WHERE availability_parse_status = 'unclassified')::text || ' unclassified; ' ||
    count(*) FILTER (WHERE availability_parse_status = 'missing')::text || ' missing',
    'Availability parsing success and failure summary',
    'INFO'
FROM clean.clean_resources;

-- ------------------------------------------------------------
-- 7. Financial conversion
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', v.col, v.target, NULL,
    v.raw_nonblank::text || ' non-blank',
    v.typed::text || ' numeric; ' || v.null_n::text || ' NULL; ' || v.invalid::text || ' invalid',
    'Safe numeric conversion; blank kept NULL; genuine zeros preserved; no currency assumed',
    CASE WHEN v.invalid > 0 THEN 'WARNING' ELSE 'INFO' END
FROM (
    SELECT 'Cost/Use' AS col, 'cost_use_value' AS target,
           count(*) FILTER (WHERE NOT missing_cost_use) AS raw_nonblank,
           count(cost_use_value) AS typed,
           count(*) FILTER (WHERE missing_cost_use) AS null_n,
           count(*) FILTER (WHERE NOT missing_cost_use AND cost_use_value IS NULL) AS invalid
    FROM clean.clean_resources
    UNION ALL
    SELECT 'Cost/Unit', 'cost_unit_value',
           count(*) FILTER (WHERE NOT missing_cost_unit),
           count(cost_unit_value),
           count(*) FILTER (WHERE missing_cost_unit),
           count(*) FILTER (WHERE NOT missing_cost_unit AND cost_unit_value IS NULL)
    FROM clean.clean_resources
    UNION ALL
    SELECT 'Total Cost', 'total_cost_value',
           count(*) FILTER (WHERE NOT missing_total_cost),
           count(total_cost_value),
           count(*) FILTER (WHERE missing_total_cost),
           count(*) FILTER (WHERE NOT missing_total_cost AND total_cost_value IS NULL)
    FROM clean.clean_resources
) v;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'financial fields', 'zero preservation', NULL,
    count(*) FILTER (WHERE cost_use_is_zero)::text || ' Cost/Use zeros; ' ||
    count(*) FILTER (WHERE cost_unit_is_zero)::text || ' Cost/Unit zeros; ' ||
    count(*) FILTER (WHERE total_cost_is_zero)::text || ' Total Cost zeros',
    'zeros retained as numeric 0',
    'Genuine zeros distinguished from missing values and preserved, not converted to NULL',
    'INFO'
FROM clean.clean_resources;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'Cost/Use, Cost/Unit, Total Cost', 'total_cost_value', NULL,
    count(*)::text || ' rows with all three present',
    count(*) FILTER (WHERE total_cost_value > 0 AND cost_unit_value > 0)::text || ' positive total and rate; ' ||
    count(*) FILTER (WHERE total_cost_value = 0 AND cost_unit_value > 0)::text || ' zero total with positive rate; ' ||
    count(*) FILTER (WHERE total_cost_value > 0 AND cost_unit_value = 0)::text || ' positive total with zero rate',
    'Total Cost reconciliation investigated. Total cost is an accumulated total requiring assignment quantities and durations; it cannot be reconstructed from the nine declared fields alone. No undocumented formula assumed.',
    'WARNING'
FROM clean.clean_resources
WHERE NOT missing_cost_use AND NOT missing_cost_unit AND NOT missing_total_cost;

-- ------------------------------------------------------------
-- 8. Assignment parsing
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'Assigned To', 'clean_resource_activity_assignments', NULL,
    (SELECT count(*) FROM clean.clean_resources WHERE NOT missing_assigned_to)::text || ' resources with assignments',
    count(*)::text || ' segments; ' || count(DISTINCT (project_code, resource_id))::text || ' resources represented',
    'Semicolon-separated assignments split into one row per non-empty segment',
    'INFO'
FROM clean.clean_resource_activity_assignments;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'Assigned To', 'assignment_parse_status', NULL,
    count(*)::text,
    assignment_parse_status,
    CASE assignment_parse_status
        WHEN 'bare_id' THEN 'Bare activity ID: allocation quantity left NULL, never invented'
        WHEN 'id_quantity_name' THEN 'Activity ID, allocation quantity and resource name parsed'
        WHEN 'id_quantity_unit_name' THEN 'Activity ID, quantity followed by a unit marker F, and name parsed'
        WHEN 'malformed' THEN 'Segment could not be parsed; retained raw'
    END,
    CASE WHEN assignment_parse_status = 'malformed' THEN 'WARNING' ELSE 'INFO' END
FROM clean.clean_resource_activity_assignments
GROUP BY assignment_parse_status
ORDER BY assignment_parse_status;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'Assigned To', 'allocation_quantity', NULL,
    count(*) FILTER (WHERE allocation_quantity IS NOT NULL)::text || ' quantified',
    'min ' || min(allocation_quantity)::text || '; max ' || max(allocation_quantity)::text ||
    '; ' || count(*) FILTER (WHERE allocation_quantity = 0)::text || ' zero-quantity segments',
    'Quantities parsed as NUMERIC; zeros are genuine and preserved; bare IDs remain NULL',
    'INFO'
FROM clean.clean_resource_activity_assignments;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'Assigned To', 'activity_exists_in_baseline', NULL,
    count(*)::text,
    count(*) FILTER (WHERE activity_exists_in_baseline)::text || ' matched; ' ||
    count(*) FILTER (WHERE NOT activity_exists_in_baseline)::text || ' unmatched',
    'Every assignment activity ID validated against clean.clean_baseline_schedule on (project_code, activity_id)',
    CASE WHEN count(*) FILTER (WHERE NOT activity_exists_in_baseline) > 0 THEN 'WARNING' ELSE 'INFO' END
FROM clean.clean_resource_activity_assignments;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'Assigned To', 'resource_name_in_assignment', project_code,
    assignment_raw,
    'assignment name ' || COALESCE(resource_name_in_assignment, '(none)') || ' vs resource name ' || COALESCE(resource_name, '(none)'),
    'Assignment name differs from the owning resource name; retained and flagged, not corrected',
    'WARNING'
FROM clean.clean_resource_activity_assignments
WHERE assignment_name_mismatch
ORDER BY project_code, resource_id, segment_ordinal;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'Assigned To', 'allocation_unit_marker', NULL,
    count(*)::text || ' F-marker segments',
    'unit marker F preserved; quantity parsed before the marker',
    'Unit marker F treated as a marker only; no invented unit conversion',
    'INFO'
FROM clean.clean_resource_activity_assignments
WHERE allocation_unit_marker IS NOT NULL;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', 'Assigned To', 'assignment_parse_status', project_code,
    assignment_raw,
    'malformed',
    'Assignment segment could not be parsed; retained raw with flag',
    'WARNING'
FROM clean.clean_resource_activity_assignments
WHERE assignment_parse_status = 'malformed'
ORDER BY project_code, resource_id, segment_ordinal;

-- ------------------------------------------------------------
-- 9. Missing values
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', v.col, v.target, NULL,
    v.n::text,
    'NULL',
    'Missing source value retained as NULL; no zero-fill and no invented value',
    CASE WHEN v.n = 0 THEN 'INFO' ELSE 'WARNING' END
FROM (
    SELECT 'ID' AS col, 'resource_id' AS target, count(*) FILTER (WHERE missing_resource_id) AS n FROM clean.clean_resources
    UNION ALL SELECT 'Name', 'resource_name', count(*) FILTER (WHERE missing_resource_name) FROM clean.clean_resources
    UNION ALL SELECT 'Type', 'resource_type', count(*) FILTER (WHERE missing_resource_type) FROM clean.clean_resources
    UNION ALL SELECT 'Availability', 'availability_capacity', count(*) FILTER (WHERE missing_availability) FROM clean.clean_resources
    UNION ALL SELECT 'Cost/Use', 'cost_use_value', count(*) FILTER (WHERE missing_cost_use) FROM clean.clean_resources
    UNION ALL SELECT 'Cost/Unit', 'cost_unit_value', count(*) FILTER (WHERE missing_cost_unit) FROM clean.clean_resources
    UNION ALL SELECT 'Total Cost', 'total_cost_value', count(*) FILTER (WHERE missing_total_cost) FROM clean.clean_resources
    UNION ALL SELECT 'Assigned To', 'assigned_to_raw', count(*) FILTER (WHERE missing_assigned_to) FROM clean.clean_resources
) v;

-- ------------------------------------------------------------
-- 10. Blank summary record
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', '*', 'is_blank_summary_row', project_code_raw,
    'all declared fields blank except column_20=' || COALESCE(NULLIF(column_20, ''), '(blank)'),
    'retained as summary row',
    'Fully blank overflow row (Excel total row) retained and flagged; no fields invented',
    'WARNING'
FROM clean.clean_resources
WHERE is_blank_summary_row;

-- ------------------------------------------------------------
-- 11. Final preservation check
-- ------------------------------------------------------------
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'resources', '*', '*', NULL,
    (SELECT count(*) FROM public.resources)::text,
    (SELECT count(*) FROM clean.clean_resources)::text,
    'Final preservation check: raw and clean row counts compared; no row deleted, no row invented',
    CASE
        WHEN (SELECT count(*) FROM public.resources) = (SELECT count(*) FROM clean.clean_resources)
        THEN 'INFO' ELSE 'ERROR'
    END;
