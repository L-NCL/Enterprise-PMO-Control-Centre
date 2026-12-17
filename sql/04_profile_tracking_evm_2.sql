-- ============================================================
-- PHASE 4 PROFILING (ROUND 2): tracking_evm edge cases
-- Read-only investigation. No data changes.
-- ============================================================
\pset pager off

CREATE OR REPLACE FUNCTION pg_temp.to_num(t text) RETURNS numeric
LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE
    WHEN t ~ '^[+-]?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$' THEN t::numeric
  END
$$;

\echo '=== A. LABEL CLASS vs EMPTY DATES ==='
SELECT
 CASE
   WHEN COALESCE(name,'') = '' THEN '(blank label)'
   WHEN name = 'Actual Schedule' THEN 'Actual Schedule'
   ELSE 'Other tracking label'
 END AS label_class,
 COUNT(*) AS rows,
 COUNT(*) FILTER (WHERE COALESCE(start_tracking_period,'') = '') AS empty_start,
 COUNT(*) FILTER (WHERE COALESCE(status_date,'') = '') AS empty_status,
 COUNT(*) FILTER (WHERE COALESCE(earned_schedule_es,'') = '') AS empty_es
FROM public.tracking_evm
GROUP BY 1
ORDER BY 1;

\echo '=== B. BLANK-LABEL ROWS SAMPLE ==='
SELECT project_code, name, start_tracking_period, status_date,
       planned_value_pv, earned_value_ev, actual_cost_ac, earned_schedule_es,
       schedule_variance_sv, schedule_performance_index_spi,
       cost_variance_cv, cost_performance_index_cpi,
       schedule_variance_svt, schedule_performance_index_spit, p_factor
FROM public.tracking_evm
WHERE COALESCE(name,'') = ''
ORDER BY project_code
LIMIT 12;

\echo '=== C. ES NON-TIMESTAMP VALUES ==='
SELECT earned_schedule_es, COUNT(*) AS rows
FROM public.tracking_evm
WHERE earned_schedule_es !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T'
GROUP BY earned_schedule_es
ORDER BY rows DESC, earned_schedule_es;

\echo '=== D. ES NON-TIMESTAMP ROW SAMPLE ==='
SELECT project_code, name, status_date, earned_schedule_es, schedule_variance_svt, svt
FROM public.tracking_evm
WHERE earned_schedule_es !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T'
ORDER BY project_code, name
LIMIT 15;

\echo '=== E. CPI FAMILY COMPARISONS ==='
SELECT
 COUNT(*) FILTER (WHERE pg_temp.to_num(cpi) IS NOT NULL AND pg_temp.to_num(cost_performance_index_cpi) IS NOT NULL) AS cpi_vs_main_comparable,
 COUNT(*) FILTER (WHERE pg_temp.to_num(cpi) IS NOT NULL AND pg_temp.to_num(cost_performance_index_cpi) IS NOT NULL AND pg_temp.to_num(cpi) <> pg_temp.to_num(cost_performance_index_cpi)) AS cpi_vs_main_diff,
 COUNT(*) FILTER (WHERE pg_temp.to_num(cpi_1) IS NOT NULL AND pg_temp.to_num(cost_performance_index_cpi) IS NOT NULL) AS cpi1_vs_main_comparable,
 COUNT(*) FILTER (WHERE pg_temp.to_num(cpi_1) IS NOT NULL AND pg_temp.to_num(cost_performance_index_cpi) IS NOT NULL AND pg_temp.to_num(cpi_1) <> pg_temp.to_num(cost_performance_index_cpi)) AS cpi1_vs_main_diff,
 MIN(pg_temp.to_num(cpi_1)) AS min_cpi_1,
 MAX(pg_temp.to_num(cpi_1)) AS max_cpi_1
FROM public.tracking_evm;

\echo '=== F. CPI DIFFERENCE SAMPLE ==='
SELECT project_code, name,
       cost_performance_index_cpi AS cpi_main,
       cpi AS cpi_dup,
       cpi_1 AS cpi_1,
       cpi_threshold,
       spit, spit_1, spit_threshold
FROM public.tracking_evm
WHERE pg_temp.to_num(cpi_1) IS NOT NULL
  AND pg_temp.to_num(cost_performance_index_cpi) IS NOT NULL
  AND pg_temp.to_num(cpi_1) <> pg_temp.to_num(cost_performance_index_cpi)
ORDER BY project_code, name
LIMIT 20;

\echo '=== G. CPI DIFFERENCE PATTERN ==='
SELECT
 COUNT(*) AS differing_rows,
 COUNT(*) FILTER (WHERE pg_temp.to_num(cost_performance_index_cpi) < 1) AS main_cpi_below_1,
 COUNT(*) FILTER (WHERE pg_temp.to_num(cpi_1) = 1) AS cpi1_equals_1,
 MIN(pg_temp.to_num(cost_performance_index_cpi)) AS min_main_cpi,
 MAX(pg_temp.to_num(cost_performance_index_cpi)) AS max_main_cpi
FROM public.tracking_evm
WHERE pg_temp.to_num(cpi_1) IS NOT NULL
  AND pg_temp.to_num(cost_performance_index_cpi) IS NOT NULL
  AND pg_temp.to_num(cpi_1) <> pg_temp.to_num(cost_performance_index_cpi);

\echo '=== H. LAST-FIVE COLUMNS EMPTINESS ==='
SELECT
 COUNT(*) FILTER (WHERE COALESCE(svt,'') = '') AS svt_empty,
 COUNT(*) FILTER (WHERE COALESCE(cpi,'') = '') AS cpi_empty,
 COUNT(*) FILTER (WHERE COALESCE(cpi_1,'') = '') AS cpi_1_empty,
 COUNT(*) FILTER (WHERE COALESCE(spit_1,'') = '') AS spit_1_empty,
 COUNT(*) FILTER (WHERE COALESCE(svt,'') = '' AND COALESCE(cpi_1,'') = '' AND COALESCE(cpi_threshold,'') = '' AND COALESCE(spit_1,'') = '' AND COALESCE(spit_threshold,'') = '') AS all_last5_empty
FROM public.tracking_evm;

\echo '=== I. EMPTY-DATE ROWS BY PROJECT ==='
SELECT project_code, COUNT(*) AS rows
FROM public.tracking_evm
WHERE COALESCE(start_tracking_period,'') = ''
GROUP BY project_code
ORDER BY project_code;

\echo '=== J. ACTUAL SCHEDULE SAMPLE ==='
SELECT project_code, name, start_tracking_period, status_date,
       planned_value_pv, earned_value_ev, actual_cost_ac, earned_schedule_es
FROM public.tracking_evm
WHERE name = 'Actual Schedule'
ORDER BY project_code
LIMIT 5;

\echo '=== K. DUPLICATE BLANK-LABEL GROUPS ==='
SELECT project_code, COUNT(*) AS rows, COUNT(DISTINCT t::text) AS distinct_full_rows
FROM public.tracking_evm t
WHERE COALESCE(name,'') = ''
GROUP BY project_code
ORDER BY project_code;

\echo '=== L. SV(t) TEXT vs NUMERIC COMPARISON ==='
WITH p AS (
 SELECT schedule_variance_svt AS raw,
        pg_temp.to_num(svt) AS svt_num,
        CASE
          WHEN schedule_variance_svt ~ '^-?[0-9]+d( [0-9]+h)?$'
            OR schedule_variance_svt ~ '^-?[0-9]+h$'
          THEN
            (CASE WHEN left(schedule_variance_svt,1) = '-' THEN -1 ELSE 1 END) * (
              COALESCE((regexp_match(schedule_variance_svt, '([0-9]+)d'))[1]::numeric, 0) +
              COALESCE((regexp_match(schedule_variance_svt, '([0-9]+)h'))[1]::numeric, 0) / 8.0
            )
          WHEN schedule_variance_svt ~ '^[+-]?[0-9]+([.][0-9]+)?$'
          THEN schedule_variance_svt::numeric
        END AS parsed_days
 FROM public.tracking_evm
)
SELECT
 COUNT(*) FILTER (WHERE parsed_days IS NOT NULL AND svt_num IS NOT NULL) AS comparable_rows,
 COUNT(*) FILTER (WHERE parsed_days IS NOT NULL AND svt_num IS NOT NULL AND parsed_days <> svt_num) AS differing_rows,
 MAX(ABS(parsed_days - svt_num)) AS max_abs_diff
FROM p;

\echo '=== M. SV(t) MISMATCH SAMPLE (if any) ==='
WITH p AS (
 SELECT project_code, name, schedule_variance_svt AS raw,
        pg_temp.to_num(svt) AS svt_num,
        CASE
          WHEN schedule_variance_svt ~ '^-?[0-9]+d( [0-9]+h)?$'
            OR schedule_variance_svt ~ '^-?[0-9]+h$'
          THEN
            (CASE WHEN left(schedule_variance_svt,1) = '-' THEN -1 ELSE 1 END) * (
              COALESCE((regexp_match(schedule_variance_svt, '([0-9]+)d'))[1]::numeric, 0) +
              COALESCE((regexp_match(schedule_variance_svt, '([0-9]+)h'))[1]::numeric, 0) / 8.0
            )
          WHEN schedule_variance_svt ~ '^[+-]?[0-9]+([.][0-9]+)?$'
          THEN schedule_variance_svt::numeric
        END AS parsed_days
 FROM public.tracking_evm
)
SELECT *
FROM p
WHERE parsed_days IS NOT NULL AND svt_num IS NOT NULL AND parsed_days <> svt_num
LIMIT 10;
