\pset pager off
\echo '=== EXACT BLOCK ANOMALY COUNTS PER PROJECT ==='
WITH base AS (
    SELECT substring(project_code FROM '^(C[0-9]{4}-[0-9]+)') AS pc,
           id, name, duration, description,
           clean.safe_numeric(optimistic) AS o,
           clean.safe_numeric(most_probable) AS mp,
           clean.safe_numeric(pessimistic) AS p,
           column_19,column_20,column_21,column_22,column_23,column_24,column_25,
           column_27,column_28,column_29,column_30
    FROM public.risk_analysis
), tail AS (
    SELECT b.*, a.arr, array_length(a.arr,1) AS n
    FROM base b
    CROSS JOIN LATERAL (
        SELECT array_agg(v ORDER BY pos) AS arr
        FROM (VALUES (20,b.column_19),(21,b.column_20),(22,b.column_21),(23,b.column_22),
                     (24,b.column_23),(25,b.column_24),(26,b.column_25),(27,b.column_27),
                     (28,b.column_28),(29,b.column_29),(30,b.column_30)) t(pos,v)
        WHERE btrim(v) <> ''
    ) a
), calc AS (
    SELECT t.*,
           CASE WHEN duration ~ '^[0-9]+h$' THEN (regexp_match(duration,'^([0-9]+)h$'))[1]::numeric END AS dur_h,
           arr[n-2]::numeric AS bo,
           arr[n-1]::numeric AS bmp,
           arr[n]::numeric AS bp
    FROM tail t
    WHERE n = 3
), cls AS (
    SELECT c.*,
           (o IS NOT NULL AND mp IS NOT NULL AND p IS NOT NULL
            AND abs(bo-o)<=1e-6 AND abs(bmp-mp)<=1e-6 AND abs(bp-p)<=1e-6) AS matches_named,
           (bo=99 AND bmp=100 AND bp=101) AS is_default_99_100_101,
           (o IS NOT NULL AND mp IS NOT NULL AND p IS NOT NULL AND dur_h IS NOT NULL AND dur_h > 0
            AND abs(bo - o*dur_h/100) <= 1 AND abs(bmp - mp*dur_h/100) <= 1 AND abs(bp - p*dur_h/100) <= 1) AS abs_from_named,
           (o IS NOT NULL AND mp IS NOT NULL AND p IS NOT NULL AND dur_h IS NOT NULL AND dur_h > 0
            AND abs(bo - o/dur_h*100) <= 1 AND abs(bmp - mp/dur_h*100) <= 1 AND abs(bp - p/dur_h*100) <= 1) AS manual_abs_conversion
    FROM calc c
)
SELECT pc,
       count(*) AS block_rows,
       count(*) FILTER (WHERE o IS NULL AND mp IS NULL AND p IS NULL) AS block_no_named,
       count(*) FILTER (WHERE o IS NOT NULL OR mp IS NOT NULL OR p IS NOT NULL) AS block_with_named,
       count(*) FILTER (WHERE matches_named) AS matches_named,
       count(*) FILTER (WHERE is_default_99_100_101) AS default_99_100_101,
       count(*) FILTER (WHERE abs_from_named) AS abs_from_named,
       count(*) FILTER (WHERE manual_abs_conversion) AS manual_abs_conversion,
       count(*) FILTER (WHERE o IS NOT NULL AND mp IS NOT NULL AND p IS NOT NULL
                        AND NOT matches_named AND NOT abs_from_named AND NOT manual_abs_conversion) AS named_present_differs
FROM cls
GROUP BY pc
HAVING count(*) FILTER (WHERE o IS NOT NULL AND mp IS NOT NULL AND p IS NOT NULL
                        AND NOT matches_named AND NOT abs_from_named AND NOT manual_abs_conversion) > 0
    OR count(*) FILTER (WHERE abs_from_named) > 0
    OR count(*) FILTER (WHERE manual_abs_conversion) > 0
ORDER BY named_present_differs DESC, pc;

\echo '=== TOTAL BLOCK ROWS AND CLASSIFICATION ==='
WITH base AS (
    SELECT duration,
           clean.safe_numeric(optimistic) AS o,
           clean.safe_numeric(most_probable) AS mp,
           clean.safe_numeric(pessimistic) AS p,
           column_19,column_20,column_21,column_22,column_23,column_24,column_25,
           column_27,column_28,column_29,column_30
    FROM public.risk_analysis
), tail AS (
    SELECT b.*, a.arr, array_length(a.arr,1) AS n
    FROM base b
    CROSS JOIN LATERAL (
        SELECT array_agg(v ORDER BY pos) AS arr
        FROM (VALUES (20,b.column_19),(21,b.column_20),(22,b.column_21),(23,b.column_22),
                     (24,b.column_23),(25,b.column_24),(26,b.column_25),(27,b.column_27),
                     (28,b.column_28),(29,b.column_29),(30,b.column_30)) t(pos,v)
        WHERE btrim(v) <> ''
    ) a
), calc AS (
    SELECT t.*,
           CASE WHEN duration ~ '^[0-9]+h$' THEN (regexp_match(duration,'^([0-9]+)h$'))[1]::numeric END AS dur_h,
           arr[n-2]::numeric AS bo, arr[n-1]::numeric AS bmp, arr[n]::numeric AS bp
    FROM tail t WHERE n = 3
)
SELECT count(*) AS block_rows,
       count(*) FILTER (WHERE o IS NULL AND mp IS NULL AND p IS NULL) AS block_no_named,
       count(*) FILTER (WHERE o IS NOT NULL OR mp IS NOT NULL OR p IS NOT NULL) AS block_with_named,
       count(*) FILTER (WHERE o IS NOT NULL AND mp IS NOT NULL AND p IS NOT NULL
                        AND abs(bo-o)<=1e-6 AND abs(bmp-mp)<=1e-6 AND abs(bp-p)<=1e-6) AS matches_named,
       count(*) FILTER (WHERE bo=99 AND bmp=100 AND bp=101) AS default_99_100_101,
       count(*) FILTER (WHERE o IS NOT NULL AND mp IS NOT NULL AND p IS NOT NULL AND dur_h > 0
                        AND abs(bo - o*dur_h/100) <= 1 AND abs(bmp - mp*dur_h/100) <= 1 AND abs(bp - p*dur_h/100) <= 1) AS abs_from_named,
       count(*) FILTER (WHERE o IS NOT NULL AND mp IS NOT NULL AND p IS NOT NULL AND dur_h > 0
                        AND abs(bo - o/dur_h*100) <= 1 AND abs(bmp - mp/dur_h*100) <= 1 AND abs(bp - p/dur_h*100) <= 1) AS manual_abs_conversion
FROM calc;
