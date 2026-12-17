-- ============================================================
-- PHASE 3: CLEAN BASELINE SCHEDULE
-- Creates: clean.clean_baseline_schedule (25,647 activity rows)
--          audit.audit_cleaning_log entries
-- ============================================================

-- Ensure schemas exist
CREATE SCHEMA IF NOT EXISTS clean;
CREATE SCHEMA IF NOT EXISTS audit;

-- ============================================================
-- STEP 1: Create clean view for baseline_schedule
-- ============================================================
CREATE OR REPLACE VIEW clean.clean_baseline_schedule AS
WITH raw_activities AS (
    SELECT *
    FROM public.baseline_schedule
),
parsed AS (
    SELECT
        -- Project reference (includes project name)
        project_code AS project_code_raw,
        
        -- Extract clean project code (e.g., "C2011-01" from "C2011-01 Nursing Home Noordhinder")
        CASE 
            WHEN project_code ~ '^C\d{4}-\d+' THEN substring(project_code FROM '^(C\d{4}-\d+)')
            ELSE project_code
        END AS project_code,
        
        -- Activity identity
        id AS activity_id_raw,
        NULLIF(id, '')::INTEGER AS activity_id,
        name AS activity_name,
        wbs AS wbs_code,
        
        -- Predecessors/Successors (preserve original format)
        predecessors,
        successors,
        
        -- Dates: parse ISO format, weekday DD/MM/YY, empty→NULL; unparseable→NULL + flag
        CASE 
            WHEN btrim(baseline_start) = '' THEN NULL
            WHEN baseline_start ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}' THEN baseline_start::TIMESTAMPTZ
            WHEN baseline_start ~ '^[A-Za-z]{3} [0-9]{1,2}/[0-9]{1,2}/[0-9]{2}$'
                THEN to_timestamp(split_part(baseline_start, ' ', 2), 'DD/MM/YY')
            ELSE NULL
        END AS baseline_start,
        CASE 
            WHEN btrim(baseline_end) = '' THEN NULL
            WHEN baseline_end ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}' THEN baseline_end::TIMESTAMPTZ
            WHEN baseline_end ~ '^[A-Za-z]{3} [0-9]{1,2}/[0-9]{1,2}/[0-9]{2}$'
                THEN to_timestamp(split_part(baseline_end, ' ', 2), 'DD/MM/YY')
            ELSE NULL
        END AS baseline_end,
        
        -- Duration: parse value and unit (e.g., "766d", "1d", "4h", "0")
        duration AS duration_raw,
        CASE 
            WHEN duration = '' THEN NULL
            WHEN duration ~ '^\d+(\.\d+)?d$' THEN substring(duration FROM '^(\d+(\.\d+)?)d')::NUMERIC
            WHEN duration ~ '^\d+(\.\d+)?h$' THEN substring(duration FROM '^(\d+(\.\d+)?)h')::NUMERIC / 8.0  -- Convert hours to days (8h/day)
            WHEN duration ~ '^\d+(\.\d+)?$' THEN duration::NUMERIC  -- Assume days if no unit
            ELSE NULL
        END AS duration_days,
        CASE 
            WHEN duration ~ 'd$' THEN 'days'
            WHEN duration ~ 'h$' THEN 'hours'
            WHEN duration ~ '^\d+(\.\d+)?$' THEN 'days'
            ELSE 'unknown'
        END AS duration_unit,
        
        -- Resource demand: parse format like "Handlanger[2.00 #20]"
        resource_demand AS resource_demand_raw,
        CASE 
            WHEN resource_demand = '' THEN NULL
            ELSE resource_demand
        END AS resource_demand_parsed,
        
        -- Costs: conservative numeric parsing; raw strings preserved at the end
        clean.parse_numeric(resource_cost)::NUMERIC(18,4) AS resource_cost,
        clean.parse_numeric(fixed_cost)::NUMERIC(18,4) AS fixed_cost,
        clean.parse_numeric(cost_hour)::NUMERIC(18,4) AS cost_hour,
        clean.parse_numeric(variable_cost)::NUMERIC(18,4) AS variable_cost,
        clean.parse_numeric(total_cost)::NUMERIC(18,4) AS total_cost,
        
        -- Column 15: mostly empty, some 'x' flags (C2023-06)
        column_15 AS col_15_raw,
        CASE 
            WHEN column_15 = '' THEN NULL
            ELSE column_15
        END AS column_15,
        
        -- Column 16: numeric values plus occasional annotations; preserve raw and parse only numeric text
        column_16 AS col_16_raw,
        clean.parse_numeric(column_16)::NUMERIC(18,6) AS column_16,
        
        -- Column 17: numeric values plus occasional annotations; preserve raw and parse only numeric text
        column_17 AS col_17_raw,
        clean.parse_numeric(column_17)::NUMERIC(18,6) AS column_17,
        
        -- Column 19-22: mostly empty
        NULLIF(column_19, '') AS column_19,
        NULLIF(column_20, '') AS column_20,
        NULLIF(column_21, '') AS column_21,
        NULLIF(column_22, '') AS column_22,
        
        -- Column 23: activity notes (e.g., "langer", "Lang", "OS", "langer *3")
        column_23 AS col_23_raw,
        CASE 
            WHEN column_23 = '' THEN NULL
            ELSE column_23
        END AS activity_notes,
        
        -- Quality flags
        CASE WHEN baseline_start = '' THEN TRUE ELSE FALSE END AS missing_baseline_start,
        CASE WHEN baseline_end = '' THEN TRUE ELSE FALSE END AS missing_baseline_end,
        CASE WHEN duration = '' THEN TRUE ELSE FALSE END AS missing_duration,
        CASE WHEN resource_demand = '' THEN TRUE ELSE FALSE END AS missing_resource_demand,
        CASE WHEN resource_cost = '' THEN TRUE ELSE FALSE END AS missing_resource_cost,
        CASE WHEN total_cost = '' THEN TRUE ELSE FALSE END AS missing_total_cost,
        
        -- Parse status for mixed numeric/annotation columns
        CASE 
            WHEN btrim(column_16) = '' THEN 'missing'
            WHEN clean.parse_numeric(column_16) IS NOT NULL THEN 'parsed'
            ELSE 'non_numeric_text'
        END AS column_16_parse_status,
        CASE 
            WHEN btrim(column_17) = '' THEN 'missing'
            WHEN clean.parse_numeric(column_17) IS NOT NULL THEN 'parsed'
            ELSE 'non_numeric_text'
        END AS column_17_parse_status,
        
        -- Original date strings and parse status (preserve raw values)
        baseline_start AS baseline_start_raw,
        CASE 
            WHEN btrim(baseline_start) = '' THEN 'missing'
            WHEN baseline_start ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}' THEN 'parsed_iso'
            WHEN baseline_start ~ '^[A-Za-z]{3} [0-9]{1,2}/[0-9]{1,2}/[0-9]{2}$' THEN 'parsed_weekday_dmy'
            ELSE 'unparseable'
        END AS baseline_start_parse_status,
        baseline_end AS baseline_end_raw,
        CASE 
            WHEN btrim(baseline_end) = '' THEN 'missing'
            WHEN baseline_end ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}' THEN 'parsed_iso'
            WHEN baseline_end ~ '^[A-Za-z]{3} [0-9]{1,2}/[0-9]{1,2}/[0-9]{2}$' THEN 'parsed_weekday_dmy'
            ELSE 'unparseable'
        END AS baseline_end_parse_status,
        
        -- Original cost strings and parse status (preserve raw values)
        resource_cost AS resource_cost_raw,
        CASE 
            WHEN btrim(resource_cost) = '' THEN 'missing'
            WHEN clean.parse_numeric(resource_cost) IS NOT NULL THEN 'parsed'
            ELSE 'non_numeric_text'
        END AS resource_cost_parse_status,
        fixed_cost AS fixed_cost_raw,
        CASE 
            WHEN btrim(fixed_cost) = '' THEN 'missing'
            WHEN clean.parse_numeric(fixed_cost) IS NOT NULL THEN 'parsed'
            ELSE 'non_numeric_text'
        END AS fixed_cost_parse_status,
        cost_hour AS cost_hour_raw,
        CASE 
            WHEN btrim(cost_hour) = '' THEN 'missing'
            WHEN clean.parse_numeric(cost_hour) IS NOT NULL THEN 'parsed'
            ELSE 'non_numeric_text'
        END AS cost_hour_parse_status,
        variable_cost AS variable_cost_raw,
        CASE 
            WHEN btrim(variable_cost) = '' THEN 'missing'
            WHEN clean.parse_numeric(variable_cost) IS NOT NULL THEN 'parsed'
            ELSE 'non_numeric_text'
        END AS variable_cost_parse_status,
        total_cost AS total_cost_raw,
        CASE 
            WHEN btrim(total_cost) = '' THEN 'missing'
            WHEN clean.parse_numeric(total_cost) IS NOT NULL THEN 'parsed'
            ELSE 'non_numeric_text'
        END AS total_cost_parse_status
        
    FROM raw_activities
)
SELECT * FROM parsed;

-- ============================================================
-- STEP 2: Audit log for baseline_schedule cleaning
-- ============================================================
INSERT INTO audit.audit_cleaning_log (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 
    'baseline_schedule', 
    'project_code', 
    'project_code',
    project_code,
    project_code,
    CASE 
        WHEN project_code ~ '^C\d{4}-\d+' THEN substring(project_code FROM '^(C\d{4}-\d+)')
        ELSE project_code
    END,
    'Extracted clean project code (CYYYY-NN) from project_code_raw',
    'INFO'
FROM public.baseline_schedule
WHERE project_code != CASE 
    WHEN project_code ~ '^C\d{4}-\d+' THEN substring(project_code FROM '^(C\d{4}-\d+)')
    ELSE project_code
END;

INSERT INTO audit.audit_cleaning_log (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 
    'baseline_schedule', 
    'baseline_start', 
    'baseline_start',
    project_code,
    baseline_start,
    'NULL',
    'Empty baseline_start set to NULL',
    'WARNING'
FROM public.baseline_schedule
WHERE baseline_start = '';

INSERT INTO audit.audit_cleaning_log (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 
    'baseline_schedule', 
    'baseline_end', 
    'baseline_end',
    project_code,
    baseline_end,
    'NULL',
    'Empty baseline_end set to NULL',
    'WARNING'
FROM public.baseline_schedule
WHERE baseline_end = '';

INSERT INTO audit.audit_cleaning_log (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 
    'baseline_schedule', 
    'duration', 
    'duration_days',
    project_code,
    duration,
    'NULL',
    'Empty duration set to NULL',
    'WARNING'
FROM public.baseline_schedule
WHERE duration = '';

-- ============================================================
-- STEP 3: Validation queries
-- ============================================================
-- SELECT 'clean_baseline_schedule' AS view_name, COUNT(*) FROM clean.clean_baseline_schedule;
-- SELECT COUNT(DISTINCT project_code) FROM clean.clean_baseline_schedule;
-- SELECT missing_baseline_start, COUNT(*) FROM clean.clean_baseline_schedule GROUP BY 1;
-- SELECT missing_baseline_end, COUNT(*) FROM clean.clean_baseline_schedule GROUP BY 1;
-- SELECT missing_duration, COUNT(*) FROM clean.clean_baseline_schedule GROUP BY 1;
-- SELECT project_code, COUNT(*) FROM clean.clean_baseline_schedule GROUP BY 1 ORDER BY 1 LIMIT 20;
-- SELECT activity_id, activity_name, duration_days, duration_unit, baseline_start, baseline_end 
-- FROM clean.clean_baseline_schedule 
-- WHERE project_code = 'C2011-01' 
-- ORDER BY activity_id 
-- LIMIT 10;
-- SELECT project_code FROM clean.clean_baseline_schedule 
-- WHERE project_code NOT IN (SELECT project_code FROM clean.clean_projects_master)
-- GROUP BY project_code;