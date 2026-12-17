-- ============================================================
-- PHASE 7 REPAIR: BASELINE NUMERIC, DATE AND COST PARSING
-- Recreates the baseline view with conservative parsers.
-- RAW data is never modified. Audit is idempotent.
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off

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
        
        -- Dates: parse ISO format, weekday DD/MM/YY, emptyÃ¢â€ â€™NULL; unparseableÃ¢â€ â€™NULL + flag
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

-- Phase 7 repair audit (idempotent)
-- ------------------------------------------------------------
DELETE FROM audit.audit_cleaning_log
WHERE table_name = 'baseline_schedule'
  AND source_column IN ('column_16', 'column_17', 'column_16, column_17',
                        'baseline_start', 'baseline_end', 'baseline_start, baseline_end',
                        'resource_cost', 'fixed_cost', 'cost_hour', 'variable_cost', 'total_cost', 'cost fields')
  AND rule_applied LIKE 'Phase 7 repair:%';

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'baseline_schedule', 'column_16', 'column_16', project_code,
    COALESCE(col_16_raw, '(blank)'),
    COALESCE(column_16::text, 'NULL') || ' (' || column_16_parse_status || ')',
    'Phase 7 repair: numeric text parsed; annotation preserved in col_16_raw and excluded from numeric column; no value invented',
    CASE WHEN column_16_parse_status = 'non_numeric_text' THEN 'WARNING' ELSE 'INFO' END
FROM clean.clean_baseline_schedule
WHERE column_16_parse_status = 'non_numeric_text';

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'baseline_schedule', 'column_17', 'column_17', project_code,
    COALESCE(col_17_raw, '(blank)'),
    COALESCE(column_17::text, 'NULL') || ' (' || column_17_parse_status || ')',
    'Phase 7 repair: numeric text parsed; annotation preserved in col_17_raw and excluded from numeric column; no value invented',
    CASE WHEN column_17_parse_status = 'non_numeric_text' THEN 'WARNING' ELSE 'INFO' END
FROM clean.clean_baseline_schedule
WHERE column_17_parse_status = 'non_numeric_text';

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'baseline_schedule', 'column_16, column_17', 'numeric parse status', NULL,
    '25,647 activity rows',
    count(*) FILTER (WHERE column_16_parse_status = 'parsed')::text || ' column_16 parsed; ' ||
    count(*) FILTER (WHERE column_16_parse_status = 'non_numeric_text')::text || ' column_16 annotations; ' ||
    count(*) FILTER (WHERE column_17_parse_status = 'parsed')::text || ' column_17 parsed; ' ||
    count(*) FILTER (WHERE column_17_parse_status = 'non_numeric_text')::text || ' column_17 annotations',
    'Phase 7 repair: summary - mixed numeric/annotation columns handled without dropping rows',
    'INFO'
FROM clean.clean_baseline_schedule;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
VALUES
    ('baseline_schedule', 'baseline_start', 'baseline_start', NULL,
     'ISO date, weekday DD/MM/YY, numeric/non-date text',
     'TIMESTAMPTZ or NULL',
     'Phase 7 repair: ISO dates and weekday DD/MM/YY dates parsed; numeric/non-date text set NULL and flagged; raw strings preserved in baseline_start_raw; no date invented',
     'INFO'),
    ('baseline_schedule', 'baseline_end', 'baseline_end', NULL,
     'ISO date, weekday DD/MM/YY, numeric/non-date text',
     'TIMESTAMPTZ or NULL',
     'Phase 7 repair: ISO dates and weekday DD/MM/YY dates parsed; numeric/non-date text set NULL and flagged; raw strings preserved in baseline_end_raw; no date invented',
     'INFO');

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'baseline_schedule', 'baseline_start', 'baseline_start', project_code,
    COALESCE(baseline_start_raw, '(blank)'),
    'NULL (unparseable)',
    'Phase 7 repair: date text is numeric/non-date and cannot be interpreted; NULL retained and flagged; no date invented',
    'WARNING'
FROM clean.clean_baseline_schedule
WHERE baseline_start_parse_status = 'unparseable';

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'baseline_schedule', 'baseline_end', 'baseline_end', project_code,
    COALESCE(baseline_end_raw, '(blank)'),
    'NULL (unparseable)',
    'Phase 7 repair: date text is numeric/non-date and cannot be interpreted; NULL retained and flagged; no date invented',
    'WARNING'
FROM clean.clean_baseline_schedule
WHERE baseline_end_parse_status = 'unparseable';

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'baseline_schedule', 'baseline_start, baseline_end', 'date parse status', NULL,
    '25,647 activity rows',
    count(*) FILTER (WHERE baseline_start_parse_status = 'parsed_iso')::text || ' start ISO; ' ||
    count(*) FILTER (WHERE baseline_start_parse_status = 'parsed_weekday_dmy')::text || ' start weekday DD/MM/YY; ' ||
    count(*) FILTER (WHERE baseline_start_parse_status = 'unparseable')::text || ' start unparseable; ' ||
    count(*) FILTER (WHERE baseline_end_parse_status = 'parsed_iso')::text || ' end ISO; ' ||
    count(*) FILTER (WHERE baseline_end_parse_status = 'parsed_weekday_dmy')::text || ' end weekday DD/MM/YY; ' ||
    count(*) FILTER (WHERE baseline_end_parse_status = 'unparseable')::text || ' end unparseable',
    'Phase 7 repair: summary - mixed date formats handled without dropping rows',
    'INFO'
FROM clean.clean_baseline_schedule;

-- Cost parse audit
INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'baseline_schedule', 'resource_cost', 'resource_cost', project_code,
       COALESCE(resource_cost_raw, '(blank)'), 'NULL (non_numeric_text)',
       'Phase 7 repair: cost text is not numeric; NULL retained and flagged; raw string preserved in resource_cost_raw; no cost invented',
       'WARNING'
FROM clean.clean_baseline_schedule
WHERE resource_cost_parse_status = 'non_numeric_text';

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'baseline_schedule', 'fixed_cost', 'fixed_cost', project_code,
       COALESCE(fixed_cost_raw, '(blank)'), 'NULL (non_numeric_text)',
       'Phase 7 repair: cost text is not numeric; NULL retained and flagged; raw string preserved in fixed_cost_raw; no cost invented',
       'WARNING'
FROM clean.clean_baseline_schedule
WHERE fixed_cost_parse_status = 'non_numeric_text';

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'baseline_schedule', 'cost_hour', 'cost_hour', project_code,
       COALESCE(cost_hour_raw, '(blank)'), 'NULL (non_numeric_text)',
       'Phase 7 repair: cost text is not numeric; NULL retained and flagged; raw string preserved in cost_hour_raw; no cost invented',
       'WARNING'
FROM clean.clean_baseline_schedule
WHERE cost_hour_parse_status = 'non_numeric_text';

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'baseline_schedule', 'variable_cost', 'variable_cost', project_code,
       COALESCE(variable_cost_raw, '(blank)'), 'NULL (non_numeric_text)',
       'Phase 7 repair: cost text is not numeric; NULL retained and flagged; raw string preserved in variable_cost_raw; no cost invented',
       'WARNING'
FROM clean.clean_baseline_schedule
WHERE variable_cost_parse_status = 'non_numeric_text';

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'baseline_schedule', 'total_cost', 'total_cost', project_code,
       COALESCE(total_cost_raw, '(blank)'), 'NULL (non_numeric_text)',
       'Phase 7 repair: cost text is not numeric; NULL retained and flagged; raw string preserved in total_cost_raw; no cost invented',
       'WARNING'
FROM clean.clean_baseline_schedule
WHERE total_cost_parse_status = 'non_numeric_text';

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'baseline_schedule', 'cost fields', 'cost parse status', NULL,
       '25,647 activity rows',
       count(*) FILTER (WHERE resource_cost_parse_status = 'parsed')::text || ' resource_cost parsed; ' ||
       count(*) FILTER (WHERE fixed_cost_parse_status = 'parsed')::text || ' fixed_cost parsed; ' ||
       count(*) FILTER (WHERE cost_hour_parse_status = 'parsed')::text || ' cost_hour parsed; ' ||
       count(*) FILTER (WHERE variable_cost_parse_status = 'parsed')::text || ' variable_cost parsed; ' ||
       count(*) FILTER (WHERE total_cost_parse_status = 'parsed')::text || ' total_cost parsed; ' ||
       count(*) FILTER (WHERE resource_cost_parse_status = 'non_numeric_text' OR fixed_cost_parse_status = 'non_numeric_text' OR cost_hour_parse_status = 'non_numeric_text' OR variable_cost_parse_status = 'non_numeric_text' OR total_cost_parse_status = 'non_numeric_text')::text || ' rows with non-numeric cost text',
       'Phase 7 repair: summary - non-numeric cost text parsed to NULL and flagged; no cost invented',
       'INFO'
FROM clean.clean_baseline_schedule;

