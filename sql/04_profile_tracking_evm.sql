-- ============================================================
-- PHASE 4 PROFILING: tracking_evm
-- Read-only investigation. No data changes.
-- ============================================================
\pset pager off

\echo '=== 1. BASIC COUNTS ==='
SELECT COUNT(*) AS total_rows,
       COUNT(DISTINCT project_code) AS distinct_raw_project_strings,
       COUNT(DISTINCT name) AS distinct_labels
FROM public.tracking_evm;

SELECT name, COUNT(*) AS rows
FROM public.tracking_evm
GROUP BY name
ORDER BY rows DESC, name
LIMIT 20;

SELECT COUNT(*) AS actual_schedule_rows
FROM public.tracking_evm
WHERE name = 'Actual Schedule';

\echo '=== 2. PROJECT CODE FORMATS ==='
SELECT
 COUNT(*) FILTER (WHERE COALESCE(project_code,'') = '') AS empty_code,
 COUNT(*) FILTER (WHERE project_code ~ '^C[0-9]{4}-[0-9]+ .+$') AS code_plus_name,
 COUNT(*) FILTER (WHERE project_code ~ '^C[0-9]{4}-[0-9]+$') AS code_only,
 COUNT(*) FILTER (WHERE COALESCE(project_code,'') <> '' AND project_code !~ '^C[0-9]{4}-[0-9]+') AS other_format
FROM public.tracking_evm;

SELECT project_code, COUNT(*) AS rows
FROM public.tracking_evm
WHERE COALESCE(project_code,'') = '' OR project_code !~ '^C[0-9]{4}-[0-9]+'
GROUP BY project_code
ORDER BY rows DESC
LIMIT 10;

\echo '=== 3. DATE-ISH FORMATS ==='
SELECT 'start_tracking_period' AS column_name,
 COUNT(*) FILTER (WHERE COALESCE(start_tracking_period,'') = '') AS empty,
 COUNT(*) FILTER (WHERE start_tracking_period ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T') AS iso_ts,
 COUNT(*) FILTER (WHERE start_tracking_period ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$') AS date_only,
 COUNT(*) FILTER (WHERE start_tracking_period ~ '^[+-]?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$') AS numeric,
 COUNT(*) FILTER (WHERE COALESCE(start_tracking_period,'') <> ''
                    AND start_tracking_period !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T'
                    AND start_tracking_period !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
                    AND start_tracking_period !~ '^[+-]?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$') AS other
FROM public.tracking_evm
UNION ALL
SELECT 'status_date',
 COUNT(*) FILTER (WHERE COALESCE(status_date,'') = ''),
 COUNT(*) FILTER (WHERE status_date ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T'),
 COUNT(*) FILTER (WHERE status_date ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'),
 COUNT(*) FILTER (WHERE status_date ~ '^[+-]?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$'),
 COUNT(*) FILTER (WHERE COALESCE(status_date,'') <> ''
                    AND status_date !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T'
                    AND status_date !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
                    AND status_date !~ '^[+-]?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$')
FROM public.tracking_evm
UNION ALL
SELECT 'earned_schedule_es',
 COUNT(*) FILTER (WHERE COALESCE(earned_schedule_es,'') = ''),
 COUNT(*) FILTER (WHERE earned_schedule_es ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T'),
 COUNT(*) FILTER (WHERE earned_schedule_es ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'),
 COUNT(*) FILTER (WHERE earned_schedule_es ~ '^[+-]?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$'),
 COUNT(*) FILTER (WHERE COALESCE(earned_schedule_es,'') <> ''
                    AND earned_schedule_es !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T'
                    AND earned_schedule_es !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
                    AND earned_schedule_es !~ '^[+-]?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$')
FROM public.tracking_evm;

\echo '=== 4. EAC(t) FORECAST FORMATS ==='
SELECT col,
 COUNT(*) FILTER (WHERE val = '') AS empty,
 COUNT(*) FILTER (WHERE val ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T') AS iso_ts,
 COUNT(*) FILTER (WHERE val ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$') AS date_only,
 COUNT(*) FILTER (WHERE val ~ '^[+-]?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$') AS numeric,
 COUNT(*) FILTER (WHERE val <> ''
                    AND val !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T'
                    AND val !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
                    AND val !~ '^[+-]?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$') AS other
FROM (
 SELECT 'eact_pv_pf=1' AS col, COALESCE("eact_pv_pf=1",'') AS val FROM public.tracking_evm
 UNION ALL SELECT 'eact_pv_pf=spi', COALESCE("eact_pv_pf=spi",'') FROM public.tracking_evm
 UNION ALL SELECT 'eact_pv_pf=sci', COALESCE("eact_pv_pf=sci",'') FROM public.tracking_evm
 UNION ALL SELECT 'eact_ed_pf=1', COALESCE("eact_ed_pf=1",'') FROM public.tracking_evm
 UNION ALL SELECT 'eact_ed_pf=spi', COALESCE("eact_ed_pf=spi",'') FROM public.tracking_evm
 UNION ALL SELECT 'eact_ed_pf=spi_1', COALESCE("eact_ed_pf=spi_1",'') FROM public.tracking_evm
 UNION ALL SELECT 'eact_es_pf=1', COALESCE("eact_es_pf=1",'') FROM public.tracking_evm
 UNION ALL SELECT 'eact_es_pf=spit', COALESCE("eact_es_pf=spit",'') FROM public.tracking_evm
 UNION ALL SELECT 'eact_es_pf=scit', COALESCE("eact_es_pf=scit",'') FROM public.tracking_evm
) x
GROUP BY col
ORDER BY col;

\echo '=== 5. EAC COST FORECAST FORMATS ==='
SELECT col,
 COUNT(*) FILTER (WHERE val = '') AS empty,
 COUNT(*) FILTER (WHERE val ~ '^[+-]?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$') AS numeric,
 COUNT(*) FILTER (WHERE val <> '' AND val !~ '^[+-]?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$') AS other
FROM (
 SELECT 'eac_pf=1' AS col, COALESCE("eac_pf=1",'') AS val FROM public.tracking_evm
 UNION ALL SELECT 'eac_pf=cpi', COALESCE("eac_pf=cpi",'') FROM public.tracking_evm
 UNION ALL SELECT 'eac_pf=spi', COALESCE("eac_pf=spi",'') FROM public.tracking_evm
 UNION ALL SELECT 'eac_pf=spit', COALESCE("eac_pf=spit",'') FROM public.tracking_evm
 UNION ALL SELECT 'eac_pf=sci', COALESCE("eac_pf=sci",'') FROM public.tracking_evm
 UNION ALL SELECT 'eac_pf=scit', COALESCE("eac_pf=scit",'') FROM public.tracking_evm
 UNION ALL SELECT 'eac_pf=08*cpi+02*spi', COALESCE("eac_pf=08*cpi+02*spi",'') FROM public.tracking_evm
 UNION ALL SELECT 'eac_pf=08*cpi+02*spit', COALESCE("eac_pf=08*cpi+02*spit",'') FROM public.tracking_evm
) x
GROUP BY col
ORDER BY col;

\echo '=== 6. NUMERIC METRIC FORMATS ==='
SELECT col,
 COUNT(*) FILTER (WHERE val = '') AS empty,
 COUNT(*) FILTER (WHERE val ~ '^[+-]?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$') AS numeric,
 COUNT(*) FILTER (WHERE val <> '' AND val !~ '^[+-]?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$') AS other
FROM (
 SELECT 'planned_value_pv' AS col, COALESCE(planned_value_pv,'') AS val FROM public.tracking_evm
 UNION ALL SELECT 'earned_value_ev', COALESCE(earned_value_ev,'') FROM public.tracking_evm
 UNION ALL SELECT 'actual_cost_ac', COALESCE(actual_cost_ac,'') FROM public.tracking_evm
 UNION ALL SELECT 'schedule_variance_sv', COALESCE(schedule_variance_sv,'') FROM public.tracking_evm
 UNION ALL SELECT 'schedule_performance_index_spi', COALESCE(schedule_performance_index_spi,'') FROM public.tracking_evm
 UNION ALL SELECT 'cost_variance_cv', COALESCE(cost_variance_cv,'') FROM public.tracking_evm
 UNION ALL SELECT 'cost_performance_index_cpi', COALESCE(cost_performance_index_cpi,'') FROM public.tracking_evm
 UNION ALL SELECT 'schedule_performance_index_spit', COALESCE(schedule_performance_index_spit,'') FROM public.tracking_evm
 UNION ALL SELECT 'p_factor', COALESCE(p_factor,'') FROM public.tracking_evm
 UNION ALL SELECT 'spit', COALESCE(spit,'') FROM public.tracking_evm
 UNION ALL SELECT 'cpi', COALESCE(cpi,'') FROM public.tracking_evm
 UNION ALL SELECT 'spi', COALESCE(spi,'') FROM public.tracking_evm
 UNION ALL SELECT 'p_factor_1', COALESCE(p_factor_1,'') FROM public.tracking_evm
 UNION ALL SELECT 'svt', COALESCE(svt,'') FROM public.tracking_evm
 UNION ALL SELECT 'cpi_1', COALESCE(cpi_1,'') FROM public.tracking_evm
 UNION ALL SELECT 'cpi_threshold', COALESCE(cpi_threshold,'') FROM public.tracking_evm
 UNION ALL SELECT 'spit_1', COALESCE(spit_1,'') FROM public.tracking_evm
 UNION ALL SELECT 'spit_threshold', COALESCE(spit_threshold,'') FROM public.tracking_evm
) x
GROUP BY col
ORDER BY col;

\echo '=== 7. SV(t) TEXT PATTERNS ==='
SELECT schedule_variance_svt AS value, COUNT(*) AS rows
FROM public.tracking_evm
GROUP BY schedule_variance_svt
ORDER BY rows DESC, value
LIMIT 30;

SELECT
 COUNT(*) FILTER (WHERE COALESCE(schedule_variance_svt,'') = '') AS empty,
 COUNT(*) FILTER (WHERE schedule_variance_svt ~ '^-?[0-9]+d [0-9]+h$') AS days_hours,
 COUNT(*) FILTER (WHERE schedule_variance_svt ~ '^-?[0-9]+d$') AS days_only,
 COUNT(*) FILTER (WHERE schedule_variance_svt ~ '^-?[0-9]+h$') AS hours_only,
 COUNT(*) FILTER (WHERE schedule_variance_svt ~ '^[+-]?[0-9]+([.][0-9]+)?$') AS numeric,
 COUNT(*) FILTER (WHERE COALESCE(schedule_variance_svt,'') <> ''
                    AND schedule_variance_svt !~ '^-?[0-9]+d [0-9]+h$'
                    AND schedule_variance_svt !~ '^-?[0-9]+d$'
                    AND schedule_variance_svt !~ '^-?[0-9]+h$'
                    AND schedule_variance_svt !~ '^[+-]?[0-9]+([.][0-9]+)?$') AS other
FROM public.tracking_evm;

\echo '=== 8. COLUMN_42 / COLUMN_43 ==='
SELECT COUNT(*) FILTER (WHERE COALESCE(column_42,'') <> '') AS nonempty_42,
       COUNT(*) FILTER (WHERE COALESCE(column_43,'') <> '') AS nonempty_43
FROM public.tracking_evm;

SELECT project_code, name, column_42, column_43
FROM public.tracking_evm
WHERE COALESCE(column_42,'') <> '' OR COALESCE(column_43,'') <> ''
LIMIT 20;

\echo '=== 9. DUPLICATES ==='
SELECT COUNT(*) AS duplicate_project_label_groups
FROM (SELECT project_code, name FROM public.tracking_evm GROUP BY 1,2 HAVING COUNT(*) > 1) d;

SELECT project_code, name, COUNT(*) AS rows
FROM public.tracking_evm
GROUP BY 1,2
HAVING COUNT(*) > 1
ORDER BY rows DESC
LIMIT 10;

SELECT COUNT(*) AS duplicate_project_statusdate_groups
FROM (SELECT project_code, status_date FROM public.tracking_evm GROUP BY 1,2 HAVING COUNT(*) > 1) d;

\echo '=== 10. DERIVED FIELD COMPARISONS ==='
CREATE OR REPLACE FUNCTION pg_temp.to_num(t text) RETURNS numeric
LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE
    WHEN t ~ '^[+-]?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$' THEN t::numeric
  END
$$;

WITH pairs AS (
 SELECT 'cpi vs cpi_1' AS pair,
        pg_temp.to_num(cost_performance_index_cpi) AS a,
        pg_temp.to_num(cpi_1) AS b
 FROM public.tracking_evm
 UNION ALL
 SELECT 'spi vs spi',
        pg_temp.to_num(schedule_performance_index_spi),
        pg_temp.to_num(spi)
 FROM public.tracking_evm
 UNION ALL
 SELECT 'spit vs spit_1',
        pg_temp.to_num(schedule_performance_index_spit),
        pg_temp.to_num(spit_1)
 FROM public.tracking_evm
 UNION ALL
 SELECT 'p_factor vs p_factor_1',
        pg_temp.to_num(p_factor),
        pg_temp.to_num(p_factor_1)
 FROM public.tracking_evm
 UNION ALL
 SELECT 'spit vs schedule_performance_index_spit',
        pg_temp.to_num(spit),
        pg_temp.to_num(schedule_performance_index_spit)
 FROM public.tracking_evm
)
SELECT pair,
 COUNT(*) FILTER (WHERE a IS NOT NULL AND b IS NOT NULL) AS comparable_rows,
 COUNT(*) FILTER (WHERE a IS NOT NULL AND b IS NOT NULL AND a <> b) AS differing_rows,
 MAX(ABS(a - b)) AS max_abs_diff
FROM pairs
GROUP BY pair
ORDER BY pair;

\echo '=== 11. THRESHOLD CONSTANTS ==='
SELECT cpi_threshold, COUNT(*) AS rows
FROM public.tracking_evm
GROUP BY cpi_threshold
ORDER BY rows DESC;

SELECT spit_threshold, COUNT(*) AS rows
FROM public.tracking_evm
GROUP BY spit_threshold
ORDER BY rows DESC;

\echo '=== 12. FOREIGN KEY CHECK ==='
SELECT DISTINCT substring(project_code FROM '^(C[0-9]{4}-[0-9]+)') AS project_code
FROM public.tracking_evm
WHERE substring(project_code FROM '^(C[0-9]{4}-[0-9]+)') NOT IN (SELECT project_code FROM clean.clean_projects_master)
ORDER BY 1;
