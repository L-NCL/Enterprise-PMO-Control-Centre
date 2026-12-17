-- ============================================================
-- PHASE 4 PROFILING (ROUND 3): calendars, formulas, ordering
-- Read-only investigation. No data changes.
-- ============================================================
\pset pager off

CREATE OR REPLACE FUNCTION pg_temp.to_num(t text) RETURNS numeric
LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE
    WHEN t ~ '^[+-]?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$' THEN t::numeric
  END
$$;

\echo '=== A. IMPLIED HOURS PER DAY FOR SV(t) HOUR COMPONENTS ==='
WITH p AS (
 SELECT project_code,
        schedule_variance_svt AS raw,
        pg_temp.to_num(svt) AS svt_num,
        COALESCE((regexp_match(schedule_variance_svt, '([0-9]+)d'))[1]::numeric, 0) AS days_part,
        COALESCE((regexp_match(schedule_variance_svt, '([0-9]+)h'))[1]::numeric, 0) AS hours_part
 FROM public.tracking_evm
 WHERE schedule_variance_svt ~ '^-?[0-9]+d( [0-9]+h)?$'
    OR schedule_variance_svt ~ '^-?[0-9]+h$'
)
SELECT project_code,
       COUNT(*) FILTER (WHERE hours_part > 0 AND svt_num IS NOT NULL) AS hour_rows,
       MIN(ROUND(hours_part / NULLIF(ABS(svt_num) - days_part, 0), 6)) AS min_h,
       MAX(ROUND(hours_part / NULLIF(ABS(svt_num) - days_part, 0), 6)) AS max_h,
       ARRAY_AGG(DISTINCT ROUND(hours_part / NULLIF(ABS(svt_num) - days_part, 0), 6)) AS h_values
FROM p
WHERE hours_part > 0
  AND svt_num IS NOT NULL
  AND ABS(svt_num) > days_part
GROUP BY project_code
ORDER BY project_code;

\echo '=== B. SV(t) MATCH USING PROJECT-SPECIFIC HOURS/DAY ==='
WITH p AS (
 SELECT project_code,
        schedule_variance_svt AS raw,
        pg_temp.to_num(svt) AS svt_num,
        COALESCE((regexp_match(schedule_variance_svt, '([0-9]+)d'))[1]::numeric, 0) AS days_part,
        COALESCE((regexp_match(schedule_variance_svt, '([0-9]+)h'))[1]::numeric, 0) AS hours_part
 FROM public.tracking_evm
 WHERE schedule_variance_svt ~ '^-?[0-9]+d( [0-9]+h)?$'
    OR schedule_variance_svt ~ '^-?[0-9]+h$'
),
h AS (
 SELECT project_code,
        MAX(hours_part / NULLIF(ABS(svt_num) - days_part, 0)) AS hours_per_day
 FROM p
 WHERE hours_part > 0 AND svt_num IS NOT NULL AND ABS(svt_num) > days_part
 GROUP BY project_code
),
parsed AS (
 SELECT p.*,
        COALESCE(h.hours_per_day, 8) AS hours_per_day,
        (CASE WHEN left(p.raw, 1) = '-' THEN -1 ELSE 1 END) *
        (p.days_part + p.hours_part / COALESCE(h.hours_per_day, 8)) AS parsed_days
 FROM p
 LEFT JOIN h USING (project_code)
)
SELECT
 COUNT(*) FILTER (WHERE svt_num IS NOT NULL) AS comparable_rows,
 COUNT(*) FILTER (WHERE svt_num IS NOT NULL AND ABS(parsed_days - svt_num) > 1e-9) AS differing_rows,
 MAX(ABS(parsed_days - svt_num)) AS max_abs_diff
FROM parsed;

\echo '=== C. CPI_1 THRESHOLD RULE CHECK ==='
SELECT
 COUNT(*) FILTER (WHERE pg_temp.to_num(cpi_1) IS NOT NULL) AS cpi1_rows,
 COUNT(*) FILTER (WHERE pg_temp.to_num(cpi_1) IS NOT NULL
                    AND pg_temp.to_num(cost_performance_index_cpi) IS NOT NULL
                    AND pg_temp.to_num(cpi_1) <> GREATEST(pg_temp.to_num(cost_performance_index_cpi),
                                                           pg_temp.to_num(cpi_threshold))) AS rule_violations
FROM public.tracking_evm;

\echo '=== D. FORMULA RECONCILIATION ==='
WITH v AS (
 SELECT pg_temp.to_num(planned_value_pv) AS pv,
        pg_temp.to_num(earned_value_ev) AS ev,
        pg_temp.to_num(actual_cost_ac) AS ac,
        pg_temp.to_num(schedule_variance_sv) AS sv,
        pg_temp.to_num(schedule_performance_index_spi) AS spi,
        pg_temp.to_num(cost_variance_cv) AS cv,
        pg_temp.to_num(cost_performance_index_cpi) AS cpi
 FROM public.tracking_evm
 WHERE COALESCE(planned_value_pv,'') <> ''
)
SELECT
 COUNT(*) AS rows,
 COUNT(*) FILTER (WHERE pv = 0) AS pv_zero,
 COUNT(*) FILTER (WHERE ac = 0) AS ac_zero,
 COUNT(*) FILTER (WHERE ABS(sv - (ev - pv)) > 1e-6 + 1e-9 * ABS(ev - pv)) AS sv_mismatch,
 MAX(ABS(sv - (ev - pv))) AS sv_max_diff,
 COUNT(*) FILTER (WHERE pv <> 0 AND ABS(spi - ev / pv) > 1e-6 + 1e-9 * ABS(ev / pv)) AS spi_mismatch,
 MAX(ABS(spi - ev / NULLIF(pv, 0))) AS spi_max_diff,
 COUNT(*) FILTER (WHERE ABS(cv - (ev - ac)) > 1e-6 + 1e-9 * ABS(ev - ac)) AS cv_mismatch,
 MAX(ABS(cv - (ev - ac))) AS cv_max_diff,
 COUNT(*) FILTER (WHERE ac <> 0 AND ABS(cpi - ev / ac) > 1e-6 + 1e-9 * ABS(ev / ac)) AS cpi_mismatch,
 MAX(ABS(cpi - ev / NULLIF(ac, 0))) AS cpi_max_diff
FROM v;

\echo '=== E. DATE ORDERING ==='
WITH d AS (
 SELECT start_tracking_period::timestamptz AS start_ts,
        status_date::timestamptz AS status_ts,
        earned_schedule_es::timestamptz AS es_ts,
        "eact_pv_pf=1"::timestamptz AS eact_ts
 FROM public.tracking_evm
 WHERE start_tracking_period ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T'
   AND status_date ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T'
   AND earned_schedule_es ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T'
   AND "eact_pv_pf=1" ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T'
)
SELECT COUNT(*) AS rows,
       COUNT(*) FILTER (WHERE start_ts > status_ts) AS start_after_status,
       COUNT(*) FILTER (WHERE es_ts > status_ts) AS es_after_status,
       COUNT(*) FILTER (WHERE eact_ts < status_ts) AS eact_before_status
FROM d;

\echo '=== F. RECORD TYPES ==='
SELECT CASE
         WHEN name = 'Actual Schedule' THEN 'Actual Schedule'
         WHEN COALESCE(name,'') = '' THEN 'Blank label'
         ELSE 'Tracking period'
       END AS record_type,
       COUNT(*) AS rows
FROM public.tracking_evm
GROUP BY 1
ORDER BY 1;

\echo '=== G. TRACKING COVERAGE vs MASTER ==='
SELECT
 COUNT(DISTINCT substring(project_code FROM '^(C[0-9]{4}-[0-9]+)')) AS tracking_projects,
 (SELECT COUNT(*) FROM clean.clean_projects_master) AS master_projects,
 (SELECT COUNT(*) FROM clean.clean_projects_master pm
   WHERE pm.project_code NOT IN (
     SELECT substring(t.project_code FROM '^(C[0-9]{4}-[0-9]+)')
     FROM public.tracking_evm t
   )) AS master_without_tracking
FROM public.tracking_evm;

\echo '=== H. EXACT DUPLICATE ROWS ==='
SELECT COUNT(*) AS total_rows,
       COUNT(DISTINCT t::text) AS distinct_full_rows
FROM public.tracking_evm t;

\echo '=== I. ACTUAL SCHEDULE COVERAGE ==='
SELECT COUNT(*) AS actual_schedule_rows,
       COUNT(DISTINCT project_code) AS projects
FROM public.tracking_evm
WHERE name = 'Actual Schedule';

\echo '=== J. ES NUMERIC VALUES BY PROJECT ==='
SELECT project_code, COUNT(*) AS rows,
       MIN(earned_schedule_es) AS min_raw,
       MAX(earned_schedule_es) AS max_raw
FROM public.tracking_evm
WHERE earned_schedule_es ~ '^[+-]?[0-9]+([.][0-9]+)?$'
GROUP BY project_code
ORDER BY project_code;
