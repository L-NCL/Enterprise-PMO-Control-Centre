\pset pager off
CREATE OR REPLACE FUNCTION pg_temp.to_num(t text) RETURNS numeric
LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE
    WHEN t ~ '^[+-]?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$' THEN t::numeric
  END
$$;

\echo '=== A. ALL SV(t) MISMATCHES (8h/day parse) ==='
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
SELECT project_code, name, raw, svt_num, parsed_days,
       parsed_days - svt_num AS diff
FROM p
WHERE svt_num IS NOT NULL AND parsed_days IS NOT NULL
  AND ABS(parsed_days - svt_num) > 1e-9
ORDER BY ABS(parsed_days - svt_num) DESC;

\echo '=== B. C2018-08 HOURS ROWS ==='
SELECT project_code, name, schedule_variance_svt AS raw, svt, schedule_performance_index_spit, spit
FROM public.tracking_evm
WHERE project_code LIKE 'C2018-08%'
  AND (schedule_variance_svt ~ 'h' OR svt ~ '\.')
ORDER BY name
LIMIT 40;

\echo '=== C. CPI_1 vs GREATEST(CPI,1) WITH TOLERANCE ==='
SELECT
 COUNT(*) FILTER (WHERE pg_temp.to_num(cpi_1) IS NOT NULL) AS cpi1_rows,
 COUNT(*) FILTER (WHERE pg_temp.to_num(cpi_1) IS NOT NULL
                    AND pg_temp.to_num(cost_performance_index_cpi) IS NOT NULL
                    AND ABS(pg_temp.to_num(cpi_1) - GREATEST(pg_temp.to_num(cost_performance_index_cpi), 1)) > 1e-6) AS violations_1e6,
 MAX(ABS(pg_temp.to_num(cpi_1) - GREATEST(pg_temp.to_num(cost_performance_index_cpi), 1))) AS max_rule_diff
FROM public.tracking_evm;

\echo '=== D. SPI(t)_1 vs GREATEST(SPI(t),1) WITH TOLERANCE ==='
SELECT
 COUNT(*) FILTER (WHERE pg_temp.to_num(spit_1) IS NOT NULL) AS spit1_rows,
 COUNT(*) FILTER (WHERE pg_temp.to_num(spit_1) IS NOT NULL
                    AND pg_temp.to_num(schedule_performance_index_spit) IS NOT NULL
                    AND ABS(pg_temp.to_num(spit_1) - GREATEST(pg_temp.to_num(schedule_performance_index_spit), 1)) > 1e-6) AS violations_1e6,
 COUNT(*) FILTER (WHERE pg_temp.to_num(spit_1) IS NOT NULL
                    AND pg_temp.to_num(schedule_performance_index_spit) IS NOT NULL
                    AND pg_temp.to_num(spit_1) < 1) AS spit1_below_1
FROM public.tracking_evm;

\echo '=== E. SV(t) NUMERIC DISTRIBUTION BY RAW HOURS ==='
SELECT
 COUNT(*) FILTER (WHERE schedule_variance_svt ~ 'h' AND pg_temp.to_num(svt) IS NOT NULL) AS hour_text_rows,
 COUNT(*) FILTER (WHERE schedule_variance_svt ~ 'h' AND pg_temp.to_num(svt) IS NULL) AS hour_text_no_svt,
 COUNT(*) FILTER (WHERE schedule_variance_svt ~ 'd' AND pg_temp.to_num(svt) IS NOT NULL) AS day_text_rows,
 COUNT(*) FILTER (WHERE schedule_variance_svt ~ 'd' AND pg_temp.to_num(svt) IS NULL) AS day_text_no_svt
FROM public.tracking_evm;
