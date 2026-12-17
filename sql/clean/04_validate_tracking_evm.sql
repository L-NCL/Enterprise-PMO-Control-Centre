-- ============================================================
-- PHASE 4 VALIDATION REPORT: clean.clean_tracking_evm
-- ============================================================
\pset pager off
\echo '=== 1. ROW COUNTS ==='
SELECT
    (SELECT COUNT(*) FROM public.tracking_evm) AS raw_rows,
    (SELECT COUNT(*) FROM clean.clean_tracking_evm) AS clean_rows,
    (SELECT COUNT(*) FROM public.tracking_evm) - (SELECT COUNT(*) FROM clean.clean_tracking_evm) AS lost_rows;

\echo '=== 2. PROJECT COVERAGE ==='
SELECT
    COUNT(DISTINCT project_code) AS tracking_projects,
    (SELECT COUNT(*) FROM clean.clean_projects_master) AS master_projects,
    (SELECT COUNT(*) FROM clean.clean_projects_master pm
      WHERE NOT EXISTS (SELECT 1 FROM clean.clean_tracking_evm t WHERE t.project_code = pm.project_code)) AS master_projects_without_tracking,
    COUNT(*) FILTER (WHERE NOT project_exists_in_master) AS rows_with_unknown_project
FROM clean.clean_tracking_evm;

\echo '=== 3. RECORD TYPES ==='
SELECT record_type, COUNT(*) AS rows, COUNT(DISTINCT project_code) AS projects
FROM clean.clean_tracking_evm GROUP BY record_type ORDER BY rows DESC;

\echo '=== 4. MISSING METRICS ==='
SELECT
    COUNT(*) FILTER (WHERE missing_start_tracking_period) AS miss_start,
    COUNT(*) FILTER (WHERE missing_status_date) AS miss_status,
    COUNT(*) FILTER (WHERE missing_es) AS miss_es,
    COUNT(*) FILTER (WHERE missing_eact) AS miss_eact,
    COUNT(*) FILTER (WHERE missing_eac_cost) AS miss_eac_cost,
    COUNT(*) FILTER (WHERE missing_pv) AS miss_pv,
    COUNT(*) FILTER (WHERE missing_ev) AS miss_ev,
    COUNT(*) FILTER (WHERE missing_ac) AS miss_ac,
    COUNT(*) FILTER (WHERE missing_sv) AS miss_sv,
    COUNT(*) FILTER (WHERE missing_spi) AS miss_spi,
    COUNT(*) FILTER (WHERE missing_cv) AS miss_cv,
    COUNT(*) FILTER (WHERE missing_cpi) AS miss_cpi,
    COUNT(*) FILTER (WHERE missing_spit) AS miss_spit,
    COUNT(*) FILTER (WHERE missing_p_factor) AS miss_pf,
    COUNT(*) FILTER (WHERE missing_svt) AS miss_svt,
    COUNT(*) FILTER (WHERE is_incomplete_record) AS incomplete_records
FROM clean.clean_tracking_evm;

\echo '=== 5. ES PARSE STATUS ==='
SELECT es_parse_status, COUNT(*) FROM clean.clean_tracking_evm GROUP BY 1 ORDER BY 2 DESC;

\echo '=== 6. DATE VALIDITY ==='
SELECT
    COUNT(*) FILTER (WHERE start_after_status) AS start_after_status,
    COUNT(*) FILTER (WHERE es_after_status) AS es_after_status,
    COUNT(*) FILTER (WHERE eact_before_status) AS any_eact_before_status,
    COUNT(*) FILTER (WHERE start_tracking_period IS NOT NULL AND status_date IS NOT NULL) AS both_dates_present
FROM clean.clean_tracking_evm;

\echo '=== 7. DUPLICATES ==='
SELECT COUNT(*) AS total_rows, COUNT(DISTINCT row_hash) AS distinct_rows,
       COUNT(*) - COUNT(DISTINCT row_hash) AS duplicate_copies,
       COUNT(*) FILTER (WHERE is_exact_duplicate) AS rows_in_duplicate_groups
FROM clean.clean_tracking_evm;

\echo '=== 8. FORMULA RECONCILIATION (tolerance 1e-6) ==='
SELECT
    COUNT(*) FILTER (WHERE sv_formula_ok) AS sv_ok,
    COUNT(*) FILTER (WHERE sv_formula_ok IS FALSE) AS sv_fail,
    COUNT(*) FILTER (WHERE spi_formula_ok) AS spi_ok,
    COUNT(*) FILTER (WHERE spi_formula_ok IS FALSE) AS spi_fail,
    COUNT(*) FILTER (WHERE cv_formula_ok) AS cv_ok,
    COUNT(*) FILTER (WHERE cv_formula_ok IS FALSE) AS cv_fail,
    COUNT(*) FILTER (WHERE cpi_formula_ok) AS cpi_ok,
    COUNT(*) FILTER (WHERE cpi_formula_ok IS FALSE) AS cpi_fail,
    COUNT(*) FILTER (WHERE pv_zero) AS pv_zero,
    COUNT(*) FILTER (WHERE ac_zero) AS ac_zero
FROM clean.clean_tracking_evm;

\echo '=== 9. MAX ABSOLUTE FORMULA DIFFERENCES ==='
SELECT
    round(MAX(ABS(sv_diff)), 10) AS max_sv_diff,
    round(MAX(ABS(spi_diff)), 12) AS max_spi_diff,
    round(MAX(ABS(cv_diff)), 10) AS max_cv_diff,
    round(MAX(ABS(cpi_diff)), 12) AS max_cpi_diff
FROM clean.clean_tracking_evm;

\echo '=== 10. SV(t) RECONCILIATION ==='
SELECT svt_parse_status, COUNT(*) AS rows,
       COUNT(*) FILTER (WHERE svt_match) AS match_numeric,
       COUNT(*) FILTER (WHERE svt_match IS FALSE) AS mismatch,
       round(MAX(ABS(svt_diff_days)), 4) AS max_abs_diff_days
FROM clean.clean_tracking_evm GROUP BY 1 ORDER BY 2 DESC;

\echo '=== 11. DERIVED FIELDS ==='
SELECT
    COUNT(*) FILTER (WHERE cpi IS NOT NULL AND cost_performance_index_cpi IS NOT NULL AND cpi <> cost_performance_index_cpi) AS cpi_dup_diff,
    COUNT(*) FILTER (WHERE spi IS NOT NULL AND schedule_performance_index_spi IS NOT NULL AND spi <> schedule_performance_index_spi) AS spi_dup_diff,
    COUNT(*) FILTER (WHERE spit IS NOT NULL AND schedule_performance_index_spit IS NOT NULL AND spit <> schedule_performance_index_spit) AS spit_dup_diff,
    COUNT(*) FILTER (WHERE p_factor_1 IS NOT NULL AND p_factor IS NOT NULL AND p_factor_1 <> p_factor) AS pf_dup_diff,
    COUNT(*) FILTER (WHERE spit_1 IS NOT NULL AND schedule_performance_index_spit IS NOT NULL AND spit_1 <> schedule_performance_index_spit) AS spit1_diff,
    COUNT(*) FILTER (WHERE cpi_1 IS NOT NULL AND cost_performance_index_cpi IS NOT NULL AND cpi_1 <> cost_performance_index_cpi) AS cpi1_diff,
    COUNT(DISTINCT cpi_threshold) AS cpi_thr_distinct,
    COUNT(DISTINCT spit_threshold) AS spit_thr_distinct
FROM clean.clean_tracking_evm;

\echo '=== 12. CSV SHAPE DOCUMENTATION ==='
SELECT csv_field_count, row_count, missing_trailing_fields FROM staging.tracking_evm_csv_shape ORDER BY csv_field_count;

\echo '=== 13. AUDIT LOG SUMMARY (Phase 4) ==='
SELECT severity, COUNT(*) AS entries FROM audit.audit_cleaning_log WHERE table_name = 'tracking_evm' GROUP BY 1 ORDER BY 1;

\echo '=== 14. SAMPLE: ONE ACTUAL SCHEDULE RECORD ==='
\x on
SELECT project_code, tracking_label, record_type, start_tracking_period, status_date, earned_schedule_es,
       planned_value_pv, earned_value_ev, actual_cost_ac, schedule_performance_index_spi, cost_performance_index_cpi
FROM clean.clean_tracking_evm WHERE is_actual_schedule ORDER BY project_code LIMIT 1;
\x off

\echo '=== 15. VALIDATION VERDICT ==='
SELECT CASE
    WHEN (SELECT COUNT(*) FROM clean.clean_tracking_evm) = (SELECT COUNT(*) FROM public.tracking_evm)
     AND (SELECT COUNT(*) FROM clean.clean_tracking_evm WHERE NOT project_exists_in_master) = 0
     AND (SELECT COUNT(*) FROM clean.clean_tracking_evm WHERE sv_formula_ok IS FALSE OR spi_formula_ok IS FALSE OR cv_formula_ok IS FALSE OR cpi_formula_ok IS FALSE) = 0
    THEN 'PHASE 4 PASSED — no rows lost, all project FKs valid, all formulas reconcile'
    ELSE 'PHASE 4 FAILED — review counts above'
END AS verdict;
