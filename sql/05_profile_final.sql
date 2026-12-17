\pset pager off
\echo '=== C2025-26 BLOCK EXAMPLES ==='
WITH base AS (
    SELECT substring(project_code FROM '^(C[0-9]{4}-[0-9]+)') AS pc,
           id, name, duration, description, optimistic o, most_probable mp, pessimistic p,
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
)
SELECT pc,id,duration,description,o,mp,p,arr[n-2] po,arr[n-1] pmp,arr[n] pp,name
FROM tail
WHERE pc = 'C2025-26'
ORDER BY id
LIMIT 30;

\echo '=== TAIL NON-EMPTY VALUE COUNT DISTRIBUTION ==='
WITH tail AS (
    SELECT (SELECT count(*) FROM (VALUES (column_19),(column_20),(column_21),(column_22),(column_23),
                                         (column_24),(column_25),(column_27),(column_28),(column_29),(column_30)) t(v)
            WHERE btrim(v) <> '') AS n
    FROM public.risk_analysis
)
SELECT n AS tail_values, count(*) AS rows
FROM tail
GROUP BY n
ORDER BY n;

\echo '=== RISK DATA CATEGORY COUNTS ==='
WITH base AS (
    SELECT COALESCE(NULLIF(btrim(description),''),'(blank)') AS d,
           COALESCE(optimistic,'') AS o,
           COALESCE(most_probable,'') AS mp,
           COALESCE(pessimistic,'') AS p,
           (SELECT count(*) FROM (VALUES (column_19),(column_20),(column_21),(column_22),(column_23),
                                         (column_24),(column_25),(column_27),(column_28),(column_29),(column_30)) t(v)
            WHERE btrim(v) <> '') AS tail_n
    FROM public.risk_analysis
)
SELECT CASE
         WHEN o='' AND mp='' AND p='' AND tail_n=0 THEN 'no_risk_data'
         WHEN tail_n=0 THEN 'named_only'
         WHEN o='' AND mp='' AND p='' THEN 'block_only'
         ELSE 'complete'
       END AS risk_data_status,
       count(*) AS rows
FROM base
GROUP BY 1
ORDER BY 1;

\echo '=== NAMED UNIT CATEGORY COUNTS ==='
WITH base AS (
    SELECT COALESCE(NULLIF(btrim(description),''),'(blank)') AS d,
           optimistic o, most_probable mp, pessimistic p
    FROM public.risk_analysis
)
SELECT CASE
         WHEN d IN ('standard - symmetric','standard - no risk','standard - skewed right','standard - skewed left','manual - relative') THEN 'percentage_standard_manual_relative'
         WHEN d = 'manual - absolute' THEN 'absolute_hours'
         WHEN d = '(blank)' AND (o ~ '^[0-9]+([.][0-9]+)?$' OR mp ~ '^[0-9]+([.][0-9]+)?$' OR p ~ '^[0-9]+([.][0-9]+)?$') THEN 'blank_numeric_unclassified'
         WHEN d = '(blank)' AND (o <> '' OR mp <> '' OR p <> '') THEN 'blank_text_unclassified'
         WHEN d = '(blank)' THEN 'blank_missing'
         ELSE 'other'
       END AS named_unit_category,
       count(*) AS rows
FROM base
GROUP BY 1
ORDER BY 1;

\echo '=== EXACT DUPLICATE ROWS ==='
WITH h AS (
    SELECT md5(t::text) AS row_hash, count(*) AS n
    FROM public.risk_analysis t
    GROUP BY 1
)
SELECT count(*) AS distinct_hashes,
       sum(n) AS total_rows,
       sum(n-1) AS extra_copies,
       count(*) FILTER (WHERE n > 1) AS duplicate_groups
FROM h;

\echo '=== DUPLICATE (PROJECT, ID) PAIRS ==='
SELECT project_code, id, count(*) AS n
FROM public.risk_analysis
GROUP BY project_code, id
HAVING count(*) > 1
ORDER BY project_code, id;

\echo '=== NON-HOUR DURATION FORMATS ==='
SELECT duration, count(*) AS n
FROM public.risk_analysis
WHERE duration <> '' AND duration !~ '^[0-9]+h$' AND duration <> '0'
GROUP BY duration
ORDER BY n DESC
LIMIT 20;

\echo '=== ROWS WITH BLOCK BUT NO NAMED VALUES, BY DESCRIPTION ==='
SELECT COALESCE(NULLIF(btrim(description),''),'(blank)') AS description, count(*) AS rows
FROM public.risk_analysis
WHERE COALESCE(optimistic,'')='' AND COALESCE(most_probable,'')='' AND COALESCE(pessimistic,'')=''
  AND (SELECT count(*) FROM (VALUES (column_19),(column_20),(column_21),(column_22),(column_23),
                                    (column_24),(column_25),(column_27),(column_28),(column_29),(column_30)) t(v)
       WHERE btrim(v) <> '') >= 3
GROUP BY 1
ORDER BY 2 DESC;
