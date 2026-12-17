\pset pager off
\echo '=== COLUMNS ==='
SELECT ordinal_position, column_name, data_type
FROM information_schema.columns
WHERE table_schema = 'public' AND table_name = 'tracking_evm'
ORDER BY ordinal_position;

\echo '=== SAMPLE: ACTUAL SCHEDULE ==='
\x on
SELECT * FROM public.tracking_evm WHERE name = 'Actual Schedule' LIMIT 1;
\x off

\echo '=== SAMPLE: BLANK LABEL ==='
\x on
SELECT * FROM public.tracking_evm WHERE name = '' LIMIT 1;
\x off

\echo '=== SAMPLE: NORMAL TRACKING ==='
\x on
SELECT * FROM public.tracking_evm WHERE name NOT IN ('', 'Actual Schedule') LIMIT 1;
\x off

\echo '=== AUDIT TABLE COLUMNS ==='
SELECT ordinal_position, column_name, data_type
FROM information_schema.columns
WHERE table_schema = 'audit' AND table_name = 'audit_cleaning_log'
ORDER BY ordinal_position;

\echo '=== CLEAN PROJECTS MASTER COLUMNS ==='
SELECT ordinal_position, column_name, data_type
FROM information_schema.columns
WHERE table_schema = 'clean' AND table_name = 'clean_projects_master'
ORDER BY ordinal_position;
