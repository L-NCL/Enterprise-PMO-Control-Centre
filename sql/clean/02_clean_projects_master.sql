-- ============================================================
-- PHASE 2: CLEAN PROJECTS MASTER
-- Creates: clean.clean_projects_master (231 project rows)
--          staging.projects_master_summaries (12 summary rows)
--          audit.audit_cleaning_log entries
-- ============================================================

-- Ensure schemas exist
CREATE SCHEMA IF NOT EXISTS clean;
CREATE SCHEMA IF NOT EXISTS staging;
CREATE SCHEMA IF NOT EXISTS audit;

-- Audit log table
CREATE TABLE IF NOT EXISTS audit.audit_cleaning_log (
    log_id BIGSERIAL PRIMARY KEY,
    table_name TEXT NOT NULL,
    source_column TEXT,
    target_column TEXT,
    project_code TEXT,
    original_value TEXT,
    cleaned_value TEXT,
    rule_applied TEXT,
    severity TEXT CHECK (severity IN ('INFO','WARNING','ERROR')),
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- Phase 7 defect repair: safe parsers for latent non-numeric source values.
CREATE OR REPLACE FUNCTION clean.parse_numeric(t text)
RETURNS numeric
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
    s text;
BEGIN
    IF t IS NULL THEN RETURN NULL; END IF;
    s := btrim(t);
    IF s = '' OR s = '-' OR upper(s) IN ('N/A','NA','N.A.','NONE','NULL') THEN
        RETURN NULL;
    END IF;
    IF s ~ '^[+-]?[0-9]+([.][0-9]+)?$' THEN
        RETURN s::numeric;
    END IF;
    RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION clean.parse_currency(
    t text,
    OUT value numeric,
    OUT status text
)
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
    s text;
    sign text := '';
    dec_sep text;
    thousands_sep text;
    dot_count integer;
    comma_count integer;
    after_last_dot text;
BEGIN
    value := NULL;
    IF t IS NULL THEN status := 'missing_blank'; RETURN; END IF;
    s := btrim(replace(t, chr(160), ' '));
    IF s = '' THEN status := 'missing_blank'; RETURN; END IF;
    IF s ~ '^[-–—]+$' THEN status := 'missing_dash'; RETURN; END IF;
    IF upper(s) IN ('N/A','NA','N.A.','NONE','NULL') THEN status := 'missing_na'; RETURN; END IF;

    s := replace(replace(replace(replace(s, '€', ''), '$', ''), '£', ''), '¥', '');
    s := regexp_replace(s, '\s+', '', 'g');
    IF s = '' THEN status := 'missing_blank'; RETURN; END IF;
    IF s !~ '^[+-]?[0-9.,]+$' THEN status := 'unparseable'; RETURN; END IF;

    IF left(s, 1) IN ('+', '-') THEN
        sign := left(s, 1);
        s := substr(s, 2);
    END IF;

    dot_count := length(s) - length(replace(s, '.', ''));
    comma_count := length(s) - length(replace(s, ',', ''));

    IF dot_count > 0 AND comma_count > 0 THEN
        IF strpos(s, ',') > strpos(s, '.') THEN
            dec_sep := ','; thousands_sep := '.';
        ELSE
            dec_sep := '.'; thousands_sep := ',';
        END IF;
        IF (length(s) - length(replace(s, dec_sep, ''))) <> 1 THEN
            status := 'unparseable'; RETURN;
        END IF;
        s := replace(s, thousands_sep, '');
        s := replace(s, dec_sep, '.');
    ELSIF comma_count > 0 THEN
        IF s ~ '^[0-9]{1,3}(,[0-9]{3})+$' THEN
            s := replace(s, ',', '');
        ELSIF s ~ '^[0-9]+,[0-9]{1,2}$' THEN
            s := replace(s, ',', '.');
        ELSE
            status := 'unparseable'; RETURN;
        END IF;
    ELSIF dot_count > 0 THEN
        IF s ~ '^[0-9]{1,3}([.][0-9]{3})+$' THEN
            status := 'ambiguous'; RETURN;
        ELSIF dot_count > 1 THEN
            status := 'unparseable'; RETURN;
        ELSE
            after_last_dot := split_part(s, '.', 2);
            IF NOT (length(after_last_dot) IN (1, 2) OR length(after_last_dot) >= 4) THEN
                status := 'ambiguous'; RETURN;
            END IF;
        END IF;
    END IF;

    IF s !~ '^[0-9]+([.][0-9]+)?$' THEN
        status := 'unparseable'; RETURN;
    END IF;

    value := (sign || s)::numeric;
    status := 'parsed';
END;
$$;

-- ============================================================
-- STEP 1: Separate summary rows (empty code) to staging
-- ============================================================
CREATE TABLE staging.projects_master_summaries AS
SELECT *
FROM public.projects_master
WHERE code IS NULL OR code = '';

-- Log summary separation
INSERT INTO audit.audit_cleaning_log (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'projects_master', 'code', 'code', 
       COALESCE(project_name, 'UNKNOWN'),
       code, 'moved to staging', 'Separated 12 summary rows (empty code) to staging.projects_master_summaries', 'INFO'
FROM public.projects_master
WHERE code IS NULL OR code = '';

-- ============================================================
-- STEP 2: Create clean view for 231 valid projects
-- ============================================================
CREATE OR REPLACE VIEW clean.clean_projects_master AS
WITH raw_projects AS (
    SELECT *
    FROM public.projects_master
    WHERE code IS NOT NULL 
      AND code != ''
      AND code NOT LIKE 'ANTAL.ALS%'
),
cleaned AS (
    SELECT
        -- Identity
        code AS project_code,
        project_name,
        submitted_by,
        
        -- Sector: preserve raw + standardized
        sector AS sector_raw,
        CASE
            WHEN sector ILIKE 'construction (civil)' THEN 'Construction'
            WHEN sector ILIKE 'construction (commercial building)' THEN 'Construction'
            WHEN sector ILIKE 'construction (residential building)' THEN 'Construction'
            WHEN sector ILIKE 'construction (institutional building)' THEN 'Construction'
            WHEN sector ILIKE 'construction (industrial)' THEN 'Construction'
            WHEN sector ILIKE 'event management' THEN 'Events'
            WHEN sector ILIKE 'it' THEN 'IT'
            WHEN sector ILIKE 'engineering' THEN 'Engineering'
            WHEN sector ILIKE 'mobility' THEN 'Mobility'
            WHEN sector ILIKE 'education' THEN 'Education'
            ELSE 'Other'
        END AS sector_category,
        CASE
            WHEN sector ILIKE 'construction (civil)' THEN 'Civil'
            WHEN sector ILIKE 'construction (commercial building)' THEN 'Commercial'
            WHEN sector ILIKE 'construction (residential building)' THEN 'Residential'
            WHEN sector ILIKE 'construction (institutional building)' THEN 'Institutional'
            WHEN sector ILIKE 'construction (industrial)' THEN 'Industrial'
            ELSE NULL
        END AS sector_subtype,
        
        -- Keywords & completeness flags
        keywords,
        CASE WHEN baseline_schedule ILIKE 'y' THEN TRUE 
             WHEN baseline_schedule ILIKE 'n' THEN FALSE 
             WHEN baseline_schedule ILIKE 'partial' THEN NULL 
             ELSE NULL END AS has_baseline_schedule,
        CASE WHEN risk_analysis ILIKE 'y' THEN TRUE 
             WHEN risk_analysis ILIKE 'n' THEN FALSE 
             WHEN risk_analysis ILIKE 'partial' THEN NULL 
             ELSE NULL END AS has_risk_analysis,
        CASE WHEN project_control ILIKE 'y' THEN TRUE 
             WHEN project_control ILIKE 'n' THEN FALSE 
             WHEN project_control ILIKE 'partial' THEN NULL 
             ELSE NULL END AS has_project_control,
        
        -- Authenticity: renamed, standardized, formulaâ†’NULL
        CASE 
            WHEN project = 'G' THEN 'Green'
            WHEN project = 'Y' THEN 'Yellow'
            WHEN project = 'O' THEN 'Orange'
            WHEN project = '' OR project IS NULL THEN 'Unknown'
            WHEN project LIKE 'ANTAL.ALS%' THEN NULL  -- Formula garbage
            ELSE 'Unknown'
        END AS project_authenticity,
        CASE 
            WHEN tracking = 'G' THEN 'Green'
            WHEN tracking = 'Y' THEN 'Yellow'
            WHEN tracking = 'O' THEN 'Orange'
            WHEN tracking = 'N/A' THEN 'Unknown'
            WHEN tracking = '' OR tracking IS NULL THEN 'Unknown'
            WHEN tracking IN ('JA','StDev','CountEmpty','Minimum','Maximum','Average',
                              'nrProjects','nrPos','nrNeq','nrZero',
                              'Average Lateness or Over Budget',
                              'Average Earliness or Under Budget') THEN NULL  -- Garbage
            ELSE 'Unknown'
        END AS tracking_authenticity,
        
        -- Numeric metrics (NULLIF handles empty strings and 'N/A')
        clean.parse_numeric(num_activities)::INTEGER AS num_activities,
        clean.parse_numeric(pd_days)::INTEGER AS planned_duration_days,
        pb.value::NUMERIC(18,2) AS budget_at_completion,
        CASE WHEN resources ILIKE 'y' THEN TRUE WHEN resources ILIKE 'n' THEN FALSE ELSE NULL END AS has_resources,
        clean.parse_numeric(renewable)::INTEGER AS renewable_count,
        clean.parse_numeric(consumable)::NUMERIC(18,4) AS consumable_amount,  -- Decimals exist!
        
        -- Resource conflict: standardize
        CASE 
            WHEN resource_conflict_in_schedule ILIKE 'resource feasible' THEN 'Feasible'
            WHEN resource_conflict_in_schedule ILIKE 'resource conflict' THEN 'Conflict'
            WHEN resource_conflict_in_schedule = 'N/A' THEN 'Unknown'
            WHEN resource_conflict_in_schedule = '' OR resource_conflict_in_schedule IS NULL THEN 'Unknown'
            ELSE 'Unknown'
        END AS resource_conflict_status,
        
        -- Network topology indicators (preserve as numeric)
        clean.parse_numeric(early_late)::NUMERIC AS early_late_indicator,
        clean.parse_numeric(under_over_budget)::NUMERIC AS under_over_budget_indicator,
        clean.parse_numeric(sp)::NUMERIC(10,4) AS serial_parallel_indicator,
        clean.parse_numeric(ad)::NUMERIC(10,4) AS activity_distribution,
        clean.parse_numeric(la)::NUMERIC(10,4) AS length_of_arcs,
        clean.parse_numeric(tf)::NUMERIC(10,4) AS topological_float,
        clean.parse_numeric(ri)::NUMERIC(10,4) AS regularity_indicator,
        
        -- Regularity: standardize case
        CASE 
            WHEN regularity ILIKE 'regular' THEN 'Regular'
            WHEN regularity ILIKE 'irregular' THEN 'Irregular'
            WHEN regularity = 'N/A' THEN 'Unknown'
            WHEN regularity = '' OR regularity IS NULL THEN 'Unknown'
            ELSE 'Unknown'
        END AS network_regularity,
        
        -- Duration sensitivity metrics (avg/std_dev/skew 0-11)
        -- Pattern: avg, std_dev, skew (index 0), then avg_1..avg_11, std_dev_1..std_dev_11, skew_1..skew_11
        clean.parse_numeric(avg)::NUMERIC(10,4) AS duration_sensitivity_avg_0,
        clean.parse_numeric(std_dev)::NUMERIC(10,4) AS duration_sensitivity_std_0,
        clean.parse_numeric(skew)::NUMERIC(10,4) AS duration_sensitivity_skew_0,
        clean.parse_numeric(avg_1)::NUMERIC(10,4) AS duration_sensitivity_avg_1,
        clean.parse_numeric(std_dev_1)::NUMERIC(10,4) AS duration_sensitivity_std_1,
        clean.parse_numeric(skew_1)::NUMERIC(10,4) AS duration_sensitivity_skew_1,
        clean.parse_numeric(avg_2)::NUMERIC(10,4) AS duration_sensitivity_avg_2,
        clean.parse_numeric(std_dev_2)::NUMERIC(10,4) AS duration_sensitivity_std_2,
        clean.parse_numeric(skew_2)::NUMERIC(10,4) AS duration_sensitivity_skew_2,
        clean.parse_numeric(avg_3)::NUMERIC(10,4) AS duration_sensitivity_avg_3,
        clean.parse_numeric(std_dev_3)::NUMERIC(10,4) AS duration_sensitivity_std_3,
        clean.parse_numeric(skew_3)::NUMERIC(10,4) AS duration_sensitivity_skew_3,
        clean.parse_numeric(avg_4)::NUMERIC(10,4) AS duration_sensitivity_avg_4,
        clean.parse_numeric(std_dev_4)::NUMERIC(10,4) AS duration_sensitivity_std_4,
        clean.parse_numeric(skew_4)::NUMERIC(10,4) AS duration_sensitivity_skew_4,
        clean.parse_numeric(avg_5)::NUMERIC(10,4) AS duration_sensitivity_avg_5,
        clean.parse_numeric(std_dev_5)::NUMERIC(10,4) AS duration_sensitivity_std_5,
        clean.parse_numeric(skew_5)::NUMERIC(10,4) AS duration_sensitivity_skew_5,
        clean.parse_numeric(avg_6)::NUMERIC(10,4) AS duration_sensitivity_avg_6,
        clean.parse_numeric(std_dev_6)::NUMERIC(10,4) AS duration_sensitivity_std_6,
        clean.parse_numeric(skew_6)::NUMERIC(10,4) AS duration_sensitivity_skew_6,
        clean.parse_numeric(avg_7)::NUMERIC(10,4) AS duration_sensitivity_avg_7,
        clean.parse_numeric(std_dev_7)::NUMERIC(10,4) AS duration_sensitivity_std_7,
        clean.parse_numeric(skew_7)::NUMERIC(10,4) AS duration_sensitivity_skew_7,
        clean.parse_numeric(avg_8)::NUMERIC(10,4) AS duration_sensitivity_avg_8,
        clean.parse_numeric(std_dev_8)::NUMERIC(10,4) AS duration_sensitivity_std_8,
        clean.parse_numeric(skew_8)::NUMERIC(10,4) AS duration_sensitivity_skew_8,
        clean.parse_numeric(avg_9)::NUMERIC(10,4) AS duration_sensitivity_avg_9,
        clean.parse_numeric(std_dev_9)::NUMERIC(10,4) AS duration_sensitivity_std_9,
        clean.parse_numeric(skew_9)::NUMERIC(10,4) AS duration_sensitivity_skew_9,
        clean.parse_numeric(avg_10)::NUMERIC(10,4) AS duration_sensitivity_avg_10,
        clean.parse_numeric(std_dev_10)::NUMERIC(10,4) AS duration_sensitivity_std_10,
        clean.parse_numeric(skew_10)::NUMERIC(10,4) AS duration_sensitivity_skew_10,
        clean.parse_numeric(avg_11)::NUMERIC(10,4) AS duration_sensitivity_avg_11,
        clean.parse_numeric(std_dev_11)::NUMERIC(10,4) AS duration_sensitivity_std_11,
        clean.parse_numeric(skew_11)::NUMERIC(10,4) AS duration_sensitivity_skew_11,
        clean.parse_numeric(avg_12)::NUMERIC(18,4) AS duration_sensitivity_avg_12,
        clean.parse_numeric(std_dev_12)::NUMERIC(18,4) AS duration_sensitivity_std_12,
        -- Note: no skew_12 column in source
        
        -- EVM performance metrics (final/std_dev pattern)
        -- final (index 0), then avg_13..avg_18 with std_dev_13..std_dev_18, final_1..final_6
        clean.parse_numeric(final)::NUMERIC(18,4) AS evm_performance_final_0,
        clean.parse_numeric(avg_13)::NUMERIC(18,4) AS evm_performance_avg_13,
        clean.parse_numeric(std_dev_13)::NUMERIC(18,4) AS evm_performance_std_13,
        clean.parse_numeric(final_1)::NUMERIC(18,4) AS evm_performance_final_1,
        clean.parse_numeric(avg_14)::NUMERIC(10,4) AS evm_performance_avg_14,
        clean.parse_numeric(std_dev_14)::NUMERIC(10,4) AS evm_performance_std_14,
        clean.parse_numeric(final_2)::NUMERIC(10,4) AS evm_performance_final_2,
        clean.parse_numeric(avg_15)::NUMERIC(10,4) AS evm_performance_avg_15,
        clean.parse_numeric(std_dev_15)::NUMERIC(10,4) AS evm_performance_std_15,
        clean.parse_numeric(final_3)::NUMERIC(10,4) AS evm_performance_final_3,
        clean.parse_numeric(avg_16)::NUMERIC(10,4) AS evm_performance_avg_16,
        clean.parse_numeric(std_dev_16)::NUMERIC(10,4) AS evm_performance_std_16,
        clean.parse_numeric(final_4)::NUMERIC(10,4) AS evm_performance_final_4,
        clean.parse_numeric(avg_17)::NUMERIC(10,4) AS evm_performance_avg_17,
        clean.parse_numeric(std_dev_17)::NUMERIC(10,4) AS evm_performance_std_17,
        clean.parse_numeric(final_5)::NUMERIC(10,4) AS evm_performance_final_5,
        clean.parse_numeric(avg_18)::NUMERIC(10,4) AS evm_performance_avg_18,
        clean.parse_numeric(std_dev_18)::NUMERIC(10,4) AS evm_performance_std_18,
        clean.parse_numeric(final_6)::NUMERIC(10,4) AS evm_performance_final_6,
        
        -- Actuals: parse duration to days, cost to numeric
        NULLIF(duration, '')::TEXT AS actual_duration_text,
        pc.value::NUMERIC(18,2) AS actual_cost,
        bac AS bac_raw,
        cost AS cost_raw,
        pb.status AS bac_parse_status,
        pc.status AS cost_parse_status
        
    FROM raw_projects r
    CROSS JOIN LATERAL clean.parse_currency(r.bac) pb
    CROSS JOIN LATERAL clean.parse_currency(r.cost) pc
)
SELECT * FROM cleaned;

-- ============================================================
-- STEP 3: Audit log for formula row (C2019-22)
-- ============================================================
INSERT INTO audit.audit_cleaning_log (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT 'projects_master', 'project', 'project_authenticity',
       code,
       project,
       'NULL',
       'Formula text in authenticity field â€” project kept, authenticity set to NULL',
       'WARNING'
FROM public.projects_master
WHERE project LIKE 'ANTAL.ALS%';

-- ============================================================
-- STEP 4: Validation queries (run after view creation)
-- ============================================================
-- SELECT 'clean_projects_master' AS view_name, COUNT(*) FROM clean.clean_projects_master;
-- SELECT project_code, project_name, sector_category, sector_subtype, project_authenticity, tracking_authenticity 
-- FROM clean.clean_projects_master ORDER BY project_code LIMIT 20;
-- SELECT sector_category, sector_subtype, COUNT(*) FROM clean.clean_projects_master GROUP BY 1,2 ORDER BY 1,2;
-- SELECT project_authenticity, COUNT(*) FROM clean.clean_projects_master GROUP BY 1;
-- SELECT tracking_authenticity, COUNT(*) FROM clean.clean_projects_master GROUP BY 1;
-- SELECT resource_conflict_status, COUNT(*) FROM clean.clean_projects_master GROUP BY 1;
-- SELECT network_regularity, COUNT(*) FROM clean.clean_projects_master GROUP BY 1;