-- ============================================================
-- PHASE 4: CLEAN TRACKING / EVM
-- Part 2: audit log entries (idempotent per table_name)
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off

DELETE FROM audit.audit_cleaning_log WHERE table_name = 'tracking_evm';

-- 1. Project-code extraction (one entry per distinct raw string)
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'tracking_evm', 'project_code', 'project_code', project_code, project_code_raw, project_code,
       'Extracted project code from combined string; original preserved in project_code_raw', 'INFO'
FROM (SELECT DISTINCT project_code_raw, project_code FROM clean.clean_tracking_evm) d
ORDER BY project_code;

-- 2. CSV record shape (variable-length records)
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'tracking_evm', 'csv_record_shape', 'csv_field_count', NULL,
       'csv_field_count=' || csv_field_count,
       'rows=' || row_count || COALESCE('; missing trailing: ' || missing_trailing_fields, ''),
       note, 'INFO'
FROM staging.tracking_evm_csv_shape
ORDER BY csv_field_count;

-- 3. Missing values (grouped by field family)
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'tracking_evm', src, 'NULL', NULL, 'rows_missing=' || missing_count,
       'rows_with_values=' || (1564 - missing_count),
       'Empty string converted to NULL; record retained', 'WARNING'
FROM (
    SELECT 'start_tracking_period' AS src, COUNT(*) FILTER (WHERE missing_start_tracking_period) AS missing_count FROM clean.clean_tracking_evm
    UNION ALL SELECT 'status_date', COUNT(*) FILTER (WHERE missing_status_date) FROM clean.clean_tracking_evm
    UNION ALL SELECT 'earned_schedule_es (all 9 EAC(t) date columns)', COUNT(*) FILTER (WHERE missing_eact) FROM clean.clean_tracking_evm
    UNION ALL SELECT 'all 8 EAC cost columns', COUNT(*) FILTER (WHERE missing_eac_cost) FROM clean.clean_tracking_evm
    UNION ALL SELECT 'PV, EV, AC, SV, SPI, CV, CPI, SPI(t), p_factor', COUNT(*) FILTER (WHERE missing_pv AND missing_ev AND missing_ac) FROM clean.clean_tracking_evm
    UNION ALL SELECT 'schedule_variance_svt (raw text)', COUNT(*) FILTER (WHERE missing_svt) FROM clean.clean_tracking_evm
) m
ORDER BY src;

-- 4. Incomplete blank-label records (one entry per record)
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'tracking_evm', 'name', 'record_type', project_code,
       'earned_schedule_es=' || COALESCE(NULLIF(earned_schedule_es_raw, ''), '(empty)'),
       'record_type=Blank Label; es_parse_status=' || es_parse_status,
       'Blank tracking label with no dates/metrics — record retained and flagged is_incomplete_record', 'WARNING'
FROM clean.clean_tracking_evm
WHERE is_incomplete_record
ORDER BY project_code;

-- 5. Earned Schedule conversion failures (one entry per record)
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'tracking_evm', 'earned_schedule_es', 'earned_schedule_es', project_code,
       earned_schedule_es_raw,
       CASE es_parse_status
           WHEN 'numeric_not_timestamp' THEN 'kept as earned_schedule_es_numeric=' || earned_schedule_es_numeric::text
           ELSE 'timestamp=NULL'
       END,
       CASE es_parse_status
           WHEN 'numeric_not_timestamp' THEN 'ES is numeric, not a date — kept as numeric ES, timestamp left NULL'
           ELSE 'ES is #NUM! — kept raw, timestamp left NULL'
       END,
       'WARNING'
FROM clean.clean_tracking_evm
WHERE es_parse_status IN ('numeric_not_timestamp', 'invalid')
ORDER BY project_code;

-- 6. SV(t) representation mismatches (one entry per record)
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'tracking_evm', 'schedule_variance_svt', 'svt', project_code,
       schedule_variance_svt_raw,
       'parsed_days=' || round(schedule_variance_svt_days, 4)::text || '; numeric_svt=' || svt_numeric::text,
       'SV(t) text parsed at 8h/day; differs from numeric svt — both preserved, not reconciled', 'WARNING'
FROM clean.clean_tracking_evm
WHERE svt_match IS FALSE
ORDER BY project_code, tracking_label;

-- 7. cpi_1 discrepancies (one entry per record)
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'tracking_evm', 'cost_performance_index_cpi', 'cpi_1', project_code,
       cost_performance_index_cpi::text, cpi_1::text,
       'cpi_1 differs from CPI (CPI<1, cpi_1=1); inconsistent derived field — preserved, not used in analysis', 'WARNING'
FROM clean.clean_tracking_evm
WHERE cpi_1 IS NOT NULL AND cost_performance_index_cpi IS NOT NULL
  AND cpi_1 <> cost_performance_index_cpi
ORDER BY project_code, tracking_label;

-- 8. Formula reconciliation summary
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'tracking_evm', 'PV/EV/AC/SV/SPI/CV/CPI', 'validation', NULL,
       'rows_checked=' || COUNT(*) FILTER (WHERE sv_formula_ok IS NOT NULL),
       'mismatches=' || COUNT(*) FILTER (WHERE sv_formula_ok IS FALSE OR spi_formula_ok IS FALSE OR cv_formula_ok IS FALSE OR cpi_formula_ok IS FALSE),
       'SV=EV-PV, SPI=EV/PV, CV=EV-AC, CPI=EV/AC validated with NULLIF and tolerance 1e-6; SPI/CPI undefined where PV/AC=0', 'INFO'
FROM clean.clean_tracking_evm;

-- 9. Foreign-key validation summary
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'tracking_evm', 'project_code', 'clean.clean_projects_master.project_code', NULL,
       'distinct_projects=' || COUNT(DISTINCT project_code),
       'missing_in_master=' || COUNT(*) FILTER (WHERE NOT project_exists_in_master),
       'All tracking project codes validated against clean.clean_projects_master', 'INFO'
FROM clean.clean_tracking_evm;

-- 10. Constant threshold fields
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'tracking_evm', 'cpi_threshold', 'cpi_threshold', NULL,
       'non_null=' || COUNT(cpi_threshold) || '; distinct=' || COUNT(DISTINCT cpi_threshold),
       'constant=1', 'Constant-value threshold field documented; original retained in RAW', 'INFO'
FROM clean.clean_tracking_evm
UNION ALL
SELECT 'tracking_evm', 'spit_threshold', 'spit_threshold', NULL,
       'non_null=' || COUNT(spit_threshold) || '; distinct=' || COUNT(DISTINCT spit_threshold),
       'constant=1', 'Constant-value threshold field documented; original retained in RAW', 'INFO'
FROM clean.clean_tracking_evm;

-- 11. Duplicate / derived fields documented
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'tracking_evm', 'cost_performance_index_cpi', 'cpi', NULL, 'differences=' || COUNT(*) FILTER (WHERE cpi IS NOT NULL AND cost_performance_index_cpi IS NOT NULL AND cpi <> cost_performance_index_cpi),
       'exact duplicate', 'Duplicate derived field preserved; identical to CPI where both present', 'INFO' FROM clean.clean_tracking_evm
UNION ALL
SELECT 'tracking_evm', 'schedule_performance_index_spi', 'spi', NULL, 'differences=' || COUNT(*) FILTER (WHERE spi IS NOT NULL AND schedule_performance_index_spi IS NOT NULL AND spi <> schedule_performance_index_spi),
       'exact duplicate', 'Duplicate derived field preserved; identical to SPI where both present', 'INFO' FROM clean.clean_tracking_evm
UNION ALL
SELECT 'tracking_evm', 'schedule_performance_index_spit', 'spit', NULL, 'differences=' || COUNT(*) FILTER (WHERE spit IS NOT NULL AND schedule_performance_index_spit IS NOT NULL AND spit <> schedule_performance_index_spit),
       'exact duplicate', 'Duplicate derived field preserved; identical to SPI(t) where both present', 'INFO' FROM clean.clean_tracking_evm
UNION ALL
SELECT 'tracking_evm', 'p_factor', 'p_factor_1', NULL, 'differences=' || COUNT(*) FILTER (WHERE p_factor_1 IS NOT NULL AND p_factor IS NOT NULL AND p_factor_1 <> p_factor),
       'exact duplicate', 'Duplicate derived field preserved; identical to p-factor where both present', 'INFO' FROM clean.clean_tracking_evm
UNION ALL
SELECT 'tracking_evm', 'schedule_performance_index_spit', 'spit_1', NULL, 'differences=' || COUNT(*) FILTER (WHERE spit_1 IS NOT NULL AND schedule_performance_index_spit IS NOT NULL AND spit_1 <> schedule_performance_index_spit),
       'exact duplicate', 'spit_1 identical to SPI(t) where both present; not thresholded; preserved', 'INFO' FROM clean.clean_tracking_evm;

-- 12. Date-validity anomalies (flag only)
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'tracking_evm', 'date_ordering', 'flag', NULL, 'start>status=' || COUNT(*) FILTER (WHERE start_after_status),
       'es>status=' || COUNT(*) FILTER (WHERE es_after_status),
       'Date-ordering anomalies flagged only (es_after_status, eact_before_status); no values altered', 'WARNING'
FROM clean.clean_tracking_evm
UNION ALL
SELECT 'tracking_evm', 'earliest EAC(t)', 'flag', NULL, 'rows_with_eact_before_status=' || COUNT(*) FILTER (WHERE eact_before_status),
       'rows_checked=' || COUNT(*) FILTER (WHERE eact_before_status IS NOT NULL),
       'EAC(t) forecasts earlier than status date flagged; no values altered', 'WARNING'
FROM clean.clean_tracking_evm;

-- 13. Exact duplicate records (flag only)
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'tracking_evm', 'full_row', 'is_exact_duplicate', NULL,
       'total_rows=' || COUNT(*) || '; distinct_rows=' || COUNT(DISTINCT row_hash),
       'duplicate_copies=' || (COUNT(*) - COUNT(DISTINCT row_hash)) || '; rows_in_duplicate_groups=' || COUNT(*) FILTER (WHERE is_exact_duplicate),
       'Exact duplicate copies retained and flagged; concentrated in C2019-08 blank-label records', 'WARNING'
FROM clean.clean_tracking_evm;

-- 14. Zero-denominator rows
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'tracking_evm', 'actual_cost_ac', 'CPI', NULL, 'ac_zero_rows=' || COUNT(*) FILTER (WHERE ac_zero),
       'cpi_null=' || COUNT(*) FILTER (WHERE cpi_formula_ok IS NULL),
       'CPI undefined where AC=0; no imputation applied', 'INFO'
FROM clean.clean_tracking_evm;

-- 15. Record-type classification summary
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'tracking_evm', 'name', 'record_type', NULL,
       'Actual Schedule=' || COUNT(*) FILTER (WHERE record_type = 'Actual Schedule') ||
       '; Tracking Period=' || COUNT(*) FILTER (WHERE record_type = 'Tracking Period') ||
       '; Blank Label=' || COUNT(*) FILTER (WHERE record_type = 'Blank Label'),
       'total=' || COUNT(*),
       'Records classified by tracking label; no records removed', 'INFO'
FROM clean.clean_tracking_evm;

\echo '=== AUDIT ENTRIES WRITTEN ==='
SELECT severity, COUNT(*) AS entries FROM audit.audit_cleaning_log WHERE table_name = 'tracking_evm' GROUP BY severity ORDER BY severity;
