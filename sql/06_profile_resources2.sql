\pset pager off
\echo '=== ASSIGNMENT NAME CHECK (group 2) ==='
WITH s AS (
    SELECT r.project_code, r.id, r.name, btrim(seg) AS seg,
           (regexp_match(btrim(seg), '^[0-9]+\[[0-9]+([.][0-9]+)? (.+)\]$'))[2] AS name_in_assignment
    FROM public.resources r
    CROSS JOIN LATERAL regexp_split_to_table(COALESCE(r.assigned_to,''), ';') AS t(seg)
    WHERE btrim(seg) ~ '^[0-9]+\[[0-9]+([.][0-9]+)? .+\]$'
)
SELECT count(*) AS quantified,
       count(*) FILTER (WHERE name_in_assignment IS DISTINCT FROM name) AS name_mismatch,
       min(name_in_assignment) AS sample_name
FROM s;

SELECT project_code, id, name, seg, name_in_assignment
FROM (
    SELECT r.project_code, r.id, r.name, btrim(seg) AS seg,
           (regexp_match(btrim(seg), '^[0-9]+\[[0-9]+([.][0-9]+)? (.+)\]$'))[2] AS name_in_assignment
    FROM public.resources r
    CROSS JOIN LATERAL regexp_split_to_table(COALESCE(r.assigned_to,''), ';') AS t(seg)
    WHERE btrim(seg) ~ '^[0-9]+\[[0-9]+([.][0-9]+)? .+\]$'
) x
WHERE name_in_assignment IS DISTINCT FROM name
ORDER BY project_code, id, seg;

\echo '=== ASSIGNMENT QUANTITY STATS ==='
WITH s AS (
    SELECT btrim(seg) AS seg
    FROM public.resources r
    CROSS JOIN LATERAL regexp_split_to_table(COALESCE(r.assigned_to,''), ';') AS t(seg)
    WHERE btrim(seg) ~ '^[0-9]+\[[0-9]+([.][0-9]+)? .+\]$'
)
SELECT count(*) AS quantified,
       count(*) FILTER (WHERE (regexp_match(seg, '^[0-9]+\[([0-9]+([.][0-9]+)?) '))[1]::numeric = 0) AS zero_qty,
       min((regexp_match(seg, '^[0-9]+\[([0-9]+([.][0-9]+)?) '))[1]::numeric) AS min_qty,
       max((regexp_match(seg, '^[0-9]+\[([0-9]+([.][0-9]+)?) '))[1]::numeric) AS max_qty,
       count(*) FILTER (WHERE (regexp_match(seg, '^[0-9]+\[([0-9]+([.][0-9]+)?) '))[1] ~ '\.') AS decimal_qty,
       count(*) FILTER (WHERE seg ~ '\[[0-9]+([.][0-9]+)?F ') AS f_marker
FROM s;

\echo '=== F-MARKER SEGMENTS ==='
SELECT project_code, id, name, count(*) AS segments,
       min(seg) AS first_seg, max(seg) AS last_seg
FROM public.resources r
CROSS JOIN LATERAL regexp_split_to_table(COALESCE(r.assigned_to,''), ';') AS t(seg)
WHERE btrim(seg) ~ '\[[0-9]+([.][0-9]+)?F '
GROUP BY 1,2,3;

\echo '=== C2016-42 OVERFLOW ROWS ==='
SELECT id, name, type, availability, cost_use, cost_unit, total_cost,
       column_10, column_20
FROM public.resources
WHERE substring(project_code FROM '^(C[0-9]{4}-[0-9]+)') = 'C2016-42'
ORDER BY id NULLS LAST;

\echo '=== C2016-42 GRAND TOTAL CONSISTENCY ==='
WITH g AS (
    SELECT max(clean.safe_numeric(column_10)) AS grand_total
    FROM public.resources
    WHERE substring(project_code FROM '^(C[0-9]{4}-[0-9]+)') = 'C2016-42'
), x AS (
    SELECT clean.safe_numeric(total_cost) AS tc, clean.safe_numeric(column_20) AS pct
    FROM public.resources
    WHERE substring(project_code FROM '^(C[0-9]{4}-[0-9]+)') = 'C2016-42'
)
SELECT g.grand_total,
       count(*) FILTER (WHERE x.pct IS NOT NULL) AS pct_rows,
       count(*) FILTER (WHERE x.pct IS NOT NULL AND abs(x.pct - x.tc / g.grand_total * 100) <= 1e-6) AS exact,
       count(*) FILTER (WHERE x.pct IS NOT NULL AND abs(x.pct - x.tc / g.grand_total * 100) > 1e-6) AS mismatch
FROM g, x
GROUP BY g.grand_total;

\echo '=== AVAILABILITY UNCLASSIFIED DISTINCT VALUES ==='
WITH a AS (SELECT btrim(availability) AS a FROM public.resources)
SELECT a, count(*) FROM a
WHERE a <> ''
  AND a !~ '^[0-9]+([.][0-9]+)?$'
  AND a !~* '^[0-9]+([.][0-9]+)? (people|persons|person|person\(s\)|mensen|arbeiders|men|workers)$'
  AND a !~* '^[0-9]+([.][0-9]+)? (mach|machines|cranes|lifts|lift|telehandler|polemachine|kranen|assembly crane|x-crane|pump and mixer)$'
  AND a !~ '^[0-9]+([.][0-9]+)? [0-9]+%$'
GROUP BY 1 ORDER BY 1;

\echo '=== AVAILABILITY PEOPLE CLASS DISTINCT ==='
WITH a AS (SELECT btrim(availability) AS a FROM public.resources)
SELECT a, count(*) FROM a
WHERE a ~* '^[0-9]+([.][0-9]+)? (people|persons|person|person\(s\)|mensen|arbeiders|men|workers)$'
GROUP BY 1 ORDER BY 1;

\echo '=== AVAILABILITY MACHINE CLASS DISTINCT ==='
WITH a AS (SELECT btrim(availability) AS a FROM public.resources)
SELECT a, count(*) FROM a
WHERE a ~* '^[0-9]+([.][0-9]+)? (mach|machines|cranes|lifts|lift|telehandler|polemachine|kranen|assembly crane|x-crane|pump and mixer)$'
GROUP BY 1 ORDER BY 1;

\echo '=== TOTAL COST RECONCILIATION CANDIDATES ==='
SELECT count(*) AS rows,
       count(*) FILTER (WHERE total_cost::numeric > 0 AND cost_use::numeric = 0 AND cost_unit::numeric = 0) AS positive_total_zero_rates,
       count(*) FILTER (WHERE total_cost::numeric = 0 AND cost_unit::numeric > 0) AS zero_total_positive_rate,
       count(*) FILTER (WHERE total_cost::numeric > 0 AND cost_unit::numeric > 0) AS positive_both,
       count(*) FILTER (WHERE total_cost::numeric = 0 AND cost_use::numeric > 0) AS zero_total_positive_use
FROM public.resources
WHERE btrim(total_cost) <> '' AND btrim(cost_use) <> '' AND btrim(cost_unit) <> '';

\echo '=== TYPE RAW VALUE CHECK ==='
SELECT '[' || type || ']' AS type_raw, count(*) FROM public.resources GROUP BY type ORDER BY count(*) DESC;
