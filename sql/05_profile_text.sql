\pset pager off
\echo '=== C2024-02 TEXT DURATION ESTIMATES ==='
SELECT substring(project_code FROM '^(C[0-9]{4}-[0-9]+)') AS pc,
       id, name, duration, description, optimistic, most_probable, pessimistic,
       column_19,column_20,column_21,column_22,column_23,column_24,column_25,
       column_27,column_28,column_29,column_30
FROM public.risk_analysis
WHERE project_code LIKE 'C2024-02%'
  AND (optimistic ~ '[a-zA-Z]' OR most_probable ~ '[a-zA-Z]' OR pessimistic ~ '[a-zA-Z]')
ORDER BY id;

\echo '=== BLANK DESCRIPTION WITH NUMERIC NAMED VALUES ==='
SELECT substring(project_code FROM '^(C[0-9]{4}-[0-9]+)') AS pc,
       id, name, duration, description, optimistic, most_probable, pessimistic,
       column_19,column_20,column_21,column_22,column_23,column_24,column_25,
       column_27,column_28,column_29,column_30
FROM public.risk_analysis
WHERE btrim(description) = ''
  AND (optimistic ~ '^[0-9]' OR most_probable ~ '^[0-9]' OR pessimistic ~ '^[0-9]')
ORDER BY pc, id;

\echo '=== C2019-19 ID 6 ==='
SELECT project_code, id, name, duration, description, optimistic, most_probable, pessimistic,
       column_19,column_20,column_21,column_22,column_23,column_24,column_25,
       column_27,column_28,column_29,column_30
FROM public.risk_analysis
WHERE project_code LIKE 'C2019-19%' AND id = '6';
