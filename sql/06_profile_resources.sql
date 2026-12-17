\pset pager off
\echo '=== PROJECT CODES ==='
SELECT count(*) AS rows,
       count(DISTINCT substring(project_code FROM '^(C[0-9]{4}-[0-9]+)')) AS projects,
       count(*) FILTER (WHERE substring(project_code FROM '^(C[0-9]{4}-[0-9]+)') IS NULL) AS malformed
FROM public.resources;

SELECT r.project_code, count(*) AS rows
FROM public.resources r
LEFT JOIN clean.clean_projects_master pm
  ON pm.project_code = substring(r.project_code FROM '^(C[0-9]{4}-[0-9]+)')
WHERE pm.project_code IS NULL
GROUP BY r.project_code;

\echo '=== ASSIGNED_TO SEGMENT SHAPES ==='
WITH s AS (
    SELECT r.project_code, r.id, btrim(seg) AS seg, ord
    FROM public.resources r
    CROSS JOIN LATERAL regexp_split_to_table(COALESCE(r.assigned_to,''), ';') WITH ORDINALITY AS t(seg, ord)
), n AS (
    SELECT * FROM s WHERE seg <> ''
)
SELECT CASE
         WHEN seg ~ '^[0-9]+$' THEN 'bare_id'
         WHEN seg ~ '^[0-9]+\[[0-9]+([.][0-9]+)? [^]]+\]$' THEN 'id_qty_name'
         WHEN seg ~ '^[0-9]+\[[^]]*\]$' THEN 'id_bracket_other'
         ELSE 'malformed'
       END AS shape,
       count(*) AS segments,
       count(DISTINCT project_code || '|' || id) AS resources,
       min(seg) AS example_min,
       max(seg) AS example_max
FROM n
GROUP BY 1
ORDER BY 2 DESC;

\echo '=== ASSIGNED_TO MALFORMED / BRACKET EXAMPLES ==='
WITH s AS (
    SELECT r.project_code, r.id, btrim(seg) AS seg
    FROM public.resources r
    CROSS JOIN LATERAL regexp_split_to_table(COALESCE(r.assigned_to,''), ';') AS t(seg)
)
SELECT project_code, id, seg
FROM s
WHERE seg <> ''
  AND seg !~ '^[0-9]+$'
  AND seg !~ '^[0-9]+\[[0-9]+([.][0-9]+)? [^]]+\]$'
ORDER BY project_code, id
LIMIT 40;

\echo '=== ASSIGNED_TO COUNTS ==='
WITH s AS (
    SELECT r.project_code, r.id, btrim(seg) AS seg
    FROM public.resources r
    CROSS JOIN LATERAL regexp_split_to_table(COALESCE(r.assigned_to,''), ';') AS t(seg)
), n AS (SELECT * FROM s WHERE seg <> '')
SELECT count(*) AS total_segments,
       count(DISTINCT seg) AS distinct_segments,
       count(*) FILTER (WHERE seg ~ '^[0-9]+$') AS bare_ids,
       count(*) FILTER (WHERE seg ~ '^[0-9]+\[[0-9]+([.][0-9]+)? [^]]+\]$') AS quantified,
       count(*) FILTER (WHERE seg !~ '^[0-9]+$' AND seg !~ '^[0-9]+\[[0-9]+([.][0-9]+)? [^]]+\]$') AS other
FROM n;

\echo '=== ASSIGNMENT QUANTITY / NAME EXAMPLES ==='
WITH s AS (
    SELECT r.project_code, r.id, r.name, btrim(seg) AS seg
    FROM public.resources r
    CROSS JOIN LATERAL regexp_split_to_table(COALESCE(r.assigned_to,''), ';') AS t(seg)
)
SELECT project_code, id, name, seg,
       (regexp_match(seg, '^([0-9]+)\['))[1] AS act_id,
       (regexp_match(seg, '^[0-9]+\[([0-9]+([.][0-9]+)?) '))[1] AS qty,
       (regexp_match(seg, '^[0-9]+\[[0-9]+([.][0-9]+)? ([^]]+)\]$'))[1] AS name_in_assignment
FROM s
WHERE seg ~ '^[0-9]+\[[0-9]+([.][0-9]+)? [^]]+\]$'
ORDER BY project_code, id
LIMIT 20;

\echo '=== ASSIGNMENT NAME MISMATCH ==='
WITH s AS (
    SELECT r.project_code, r.id, r.name, btrim(seg) AS seg,
           (regexp_match(btrim(seg), '^[0-9]+\[[0-9]+([.][0-9]+)? ([^]]+)\]$'))[2] AS name_in_assignment
    FROM public.resources r
    CROSS JOIN LATERAL regexp_split_to_table(COALESCE(r.assigned_to,''), ';') AS t(seg)
    WHERE btrim(seg) ~ '^[0-9]+\[[0-9]+([.][0-9]+)? [^]]+\]$'
)
SELECT count(*) AS quantified,
       count(*) FILTER (WHERE name_in_assignment IS DISTINCT FROM name) AS name_mismatch
FROM s;

\echo '=== ASSIGNMENT ACTIVITY MATCH ==='
WITH s AS (
    SELECT substring(r.project_code FROM '^(C[0-9]{4}-[0-9]+)') AS pc,
           r.id AS resource_id, btrim(seg) AS seg,
           (regexp_match(btrim(seg), '^([0-9]+)(\[|$)'))[1] AS act_id
    FROM public.resources r
    CROSS JOIN LATERAL regexp_split_to_table(COALESCE(r.assigned_to,''), ';') AS t(seg)
    WHERE btrim(seg) <> ''
)
SELECT count(*) AS segments,
       count(*) FILTER (WHERE act_id IS NULL) AS no_id,
       count(*) FILTER (WHERE act_id IS NOT NULL AND EXISTS (
           SELECT 1 FROM clean.clean_baseline_schedule b
           WHERE b.project_code = s.pc AND b.activity_id = s.act_id::int)) AS matched,
       count(*) FILTER (WHERE act_id IS NOT NULL AND NOT EXISTS (
           SELECT 1 FROM clean.clean_baseline_schedule b
           WHERE b.project_code = s.pc AND b.activity_id = s.act_id::int)) AS unmatched
FROM s;

\echo '=== UNMATCHED ACTIVITY SEGMENTS ==='
WITH s AS (
    SELECT substring(r.project_code FROM '^(C[0-9]{4}-[0-9]+)') AS pc,
           r.id AS resource_id, r.name, btrim(seg) AS seg,
           (regexp_match(btrim(seg), '^([0-9]+)(\[|$)'))[1] AS act_id
    FROM public.resources r
    CROSS JOIN LATERAL regexp_split_to_table(COALESCE(r.assigned_to,''), ';') AS t(seg)
    WHERE btrim(seg) <> ''
)
SELECT pc, resource_id, name, seg
FROM s
WHERE act_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM clean.clean_baseline_schedule b
    WHERE b.project_code = s.pc AND b.activity_id = s.act_id::int)
ORDER BY pc, resource_id, seg
LIMIT 40;

\echo '=== FINANCIAL NON-NUMERIC ==='
SELECT count(*) FILTER (WHERE btrim(cost_use)<>'' AND cost_use !~ '^[0-9]+([.][0-9]+)?$') AS bad_cost_use,
       count(*) FILTER (WHERE btrim(cost_unit)<>'' AND cost_unit !~ '^[0-9]+([.][0-9]+)?$') AS bad_cost_unit,
       count(*) FILTER (WHERE btrim(total_cost)<>'' AND total_cost !~ '^[0-9]+([.][0-9]+)?$') AS bad_total_cost
FROM public.resources;

\echo '=== COST_USE NONZERO ==='
SELECT cost_use, count(*) FROM public.resources WHERE btrim(cost_use)<>'' AND cost_use <> '0' GROUP BY 1 ORDER BY 1;

\echo '=== TOTAL COST ZERO / BLANK ==='
SELECT count(*) FILTER (WHERE total_cost='0') AS zero_total,
       count(*) FILTER (WHERE btrim(total_cost)='') AS blank_total,
       count(*) FILTER (WHERE total_cost ~ '^[0-9]+([.][0-9]+)?$' AND total_cost::numeric > 0) AS positive_total
FROM public.resources;

\echo '=== AVAILABILITY CLASS PROFILE ==='
WITH a AS (
    SELECT btrim(availability) AS a FROM public.resources
)
SELECT CASE
         WHEN a = '' THEN 'blank'
         WHEN a ~ '^[0-9]+([.][0-9]+)?$' THEN 'numeric_only'
         WHEN a ~ '^[0-9]+([.][0-9]+)? (people|people|persons|person|Person\(s\)|Persons|mensen|arbeiders|men|workers)$' THEN 'people_count'
         WHEN a ~ '^[0-9]+([.][0-9]+)? (mach|machines|Cranes|cranes|Lifts|lifts|lift|telehandler|polemachine|kranen|assembly crane|X-crane|pump and mixer)$' THEN 'machine_count'
         WHEN a ~ '^[0-9]+([.][0-9]+)? [0-9]+%$' THEN 'percentage'
         ELSE 'unclassified'
       END AS class, count(*) AS rows, min(a) AS example
FROM a
GROUP BY 1 ORDER BY 2 DESC;
