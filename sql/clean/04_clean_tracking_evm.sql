-- ============================================================
-- PHASE 4: CLEAN TRACKING / EVM
-- Part 1: helper functions, CSV-shape audit table, clean view
-- RAW table public.tracking_evm is never modified.
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off

CREATE SCHEMA IF NOT EXISTS clean;
CREATE SCHEMA IF NOT EXISTS staging;
CREATE SCHEMA IF NOT EXISTS audit;

-- ------------------------------------------------------------
-- Safe conversion helpers (return NULL instead of failing)
-- ------------------------------------------------------------
CREATE OR REPLACE FUNCTION clean.safe_numeric(t text)
RETURNS numeric
LANGUAGE plpgsql
IMMUTABLE
AS $$
BEGIN
    IF t IS NULL OR btrim(t) = '' THEN
        RETURN NULL;
    END IF;
    RETURN t::numeric;
EXCEPTION WHEN others THEN
    RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION clean.safe_timestamptz(t text)
RETURNS timestamptz
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    IF t IS NULL OR btrim(t) = '' THEN
        RETURN NULL;
    END IF;
    RETURN t::timestamptz;
EXCEPTION WHEN others THEN
    RETURN NULL;
END;
$$;

-- Parse SV(t) duration text into days, assuming 8 working hours/day.
-- Examples: '-3d 5h' -> -3.625, '10h' -> 1.25, '0' -> 0.
CREATE OR REPLACE FUNCTION clean.parse_svt_days(t text)
RETURNS numeric
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT CASE
        WHEN t IS NULL OR btrim(t) = '' THEN NULL
        WHEN btrim(t) ~ '^[+-]?[0-9]+d( [0-9]+h)?$' THEN
            (CASE WHEN left(btrim(t), 1) = '-' THEN -1 ELSE 1 END) * (
                COALESCE((regexp_match(btrim(t), '([0-9]+)d'))[1]::numeric, 0) +
                COALESCE((regexp_match(btrim(t), '([0-9]+)h'))[1]::numeric, 0) / 8.0
            )
        WHEN btrim(t) ~ '^[+-]?[0-9]+h$' THEN
            (CASE WHEN left(btrim(t), 1) = '-' THEN -1 ELSE 1 END) *
            (regexp_match(btrim(t), '([0-9]+)h'))[1]::numeric / 8.0
        WHEN btrim(t) ~ '^[+-]?[0-9]+([.][0-9]+)?$' THEN
            btrim(t)::numeric
    END
$$;

-- ------------------------------------------------------------
-- Document the variable-length CSV shape.
-- The loader padded short rows at the END; no mid-row shifting.
-- ------------------------------------------------------------
DROP TABLE IF EXISTS staging.tracking_evm_csv_shape;
CREATE TABLE staging.tracking_evm_csv_shape (
    csv_field_count integer PRIMARY KEY,
    row_count integer NOT NULL,
    missing_trailing_fields text,
    note text
);

INSERT INTO staging.tracking_evm_csv_shape (csv_field_count, row_count, missing_trailing_fields, note)
SELECT
    csv_field_count,
    COUNT(*)::integer,
    CASE csv_field_count
        WHEN 36 THEN 'svt, cpi_1, cpi_threshold, spit_1, spit_threshold'
        WHEN 39 THEN 'spit_1, spit_threshold'
        WHEN 43 THEN 'column_42, column_43 (extra empty fields)'
        ELSE NULL
    END,
    CASE csv_field_count
        WHEN 36 THEN 'Rows truncated at end; loader padded 5 trailing fields with empty strings.'
        WHEN 39 THEN 'Rows truncated at end; loader padded 2 trailing fields with empty strings.'
        WHEN 41 THEN 'Full 41-field CSV rows.'
        WHEN 43 THEN 'Two extra empty trailing fields; no data loss.'
    END
FROM (
    SELECT CASE
        WHEN name = 'Actual Schedule' THEN 43
        WHEN COALESCE(spit_1, '') = '' AND COALESCE(spit_threshold, '') = '' AND COALESCE(svt, '') = '' THEN 36
        WHEN COALESCE(spit_1, '') = '' AND COALESCE(spit_threshold, '') = '' THEN 39
        ELSE 41
    END AS csv_field_count
    FROM public.tracking_evm
) s
GROUP BY csv_field_count;

-- ------------------------------------------------------------
-- Clean view
-- ------------------------------------------------------------
DROP VIEW IF EXISTS clean.clean_tracking_evm;

CREATE VIEW clean.clean_tracking_evm AS
WITH raw AS (
    SELECT t.*, md5(t::text) AS row_hash
    FROM public.tracking_evm t
),
dup AS (
    SELECT row_hash, COUNT(*) AS duplicate_group_size
    FROM raw
    GROUP BY row_hash
),
base AS (
    SELECT
        r.*,
        d.duplicate_group_size,
        ROW_NUMBER() OVER (PARTITION BY r.row_hash ORDER BY r.project_code, r.name) AS duplicate_rank,
        COALESCE(substring(r.project_code FROM '^(C[0-9]{4}-[0-9]+)'), r.project_code) AS extracted_project_code,
        NULLIF(btrim(substring(r.project_code FROM '^C[0-9]{4}-[0-9]+\s*(.*)$')), '') AS extracted_project_name,
        CASE
            WHEN r.name = 'Actual Schedule' THEN 43
            WHEN COALESCE(r.spit_1, '') = '' AND COALESCE(r.spit_threshold, '') = '' AND COALESCE(r.svt, '') = '' THEN 36
            WHEN COALESCE(r.spit_1, '') = '' AND COALESCE(r.spit_threshold, '') = '' THEN 39
            ELSE 41
        END AS csv_field_count,
        clean.safe_timestamptz(r.start_tracking_period) AS start_ts,
        clean.safe_timestamptz(r.status_date) AS status_ts,
        clean.safe_timestamptz(r.earned_schedule_es) AS es_ts,
        clean.safe_numeric(r.earned_schedule_es) AS es_numeric,
        CASE
            WHEN COALESCE(r.earned_schedule_es, '') = '' THEN 'missing'
            WHEN r.earned_schedule_es ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T'
                 AND clean.safe_timestamptz(r.earned_schedule_es) IS NOT NULL THEN 'valid_timestamp'
            WHEN r.earned_schedule_es ~ '^[+-]?[0-9]+([.][0-9]+)?$' THEN 'numeric_not_timestamp'
            ELSE 'invalid'
        END AS es_parse_status,
        clean.safe_timestamptz(r."eact_pv_pf=1") AS eact_pv_pf_1,
        clean.safe_timestamptz(r."eact_pv_pf=spi") AS eact_pv_pf_spi,
        clean.safe_timestamptz(r."eact_pv_pf=sci") AS eact_pv_pf_sci,
        clean.safe_timestamptz(r."eact_ed_pf=1") AS eact_ed_pf_1,
        clean.safe_timestamptz(r."eact_ed_pf=spi") AS eact_ed_pf_spi,
        clean.safe_timestamptz(r."eact_ed_pf=spi_1") AS eact_ed_pf_spi_1,
        clean.safe_timestamptz(r."eact_es_pf=1") AS eact_es_pf_1,
        clean.safe_timestamptz(r."eact_es_pf=spit") AS eact_es_pf_spit,
        clean.safe_timestamptz(r."eact_es_pf=scit") AS eact_es_pf_scit,
        clean.safe_numeric(r."eac_pf=1")::NUMERIC(18,4) AS eac_pf_1,
        clean.safe_numeric(r."eac_pf=cpi")::NUMERIC(18,4) AS eac_pf_cpi,
        clean.safe_numeric(r."eac_pf=spi")::NUMERIC(18,4) AS eac_pf_spi,
        clean.safe_numeric(r."eac_pf=spit")::NUMERIC(18,4) AS eac_pf_spit,
        clean.safe_numeric(r."eac_pf=sci")::NUMERIC(18,4) AS eac_pf_sci,
        clean.safe_numeric(r."eac_pf=scit")::NUMERIC(18,4) AS eac_pf_scit,
        clean.safe_numeric(r."eac_pf=08*cpi+02*spi")::NUMERIC(18,4) AS eac_pf_08_cpi_02_spi,
        clean.safe_numeric(r."eac_pf=08*cpi+02*spit")::NUMERIC(18,4) AS eac_pf_08_cpi_02_spit,
        clean.safe_numeric(r.planned_value_pv) AS pv_num,
        clean.safe_numeric(r.earned_value_ev) AS ev_num,
        clean.safe_numeric(r.actual_cost_ac) AS ac_num,
        clean.safe_numeric(r.schedule_variance_sv) AS sv_num,
        clean.safe_numeric(r.schedule_performance_index_spi) AS spi_num,
        clean.safe_numeric(r.cost_variance_cv) AS cv_num,
        clean.safe_numeric(r.cost_performance_index_cpi) AS cpi_num,
        clean.safe_numeric(r.schedule_performance_index_spit) AS spit_num,
        clean.safe_numeric(r.p_factor) AS p_factor_num,
        clean.parse_svt_days(r.schedule_variance_svt) AS svt_text_days,
        clean.safe_numeric(r.svt) AS svt_num,
        clean.parse_svt_days(r.schedule_variance_svt) - clean.safe_numeric(r.svt) AS svt_diff,
        CASE
            WHEN clean.parse_svt_days(r.schedule_variance_svt) IS NULL
                 OR clean.safe_numeric(r.svt) IS NULL THEN NULL
            ELSE ABS(clean.parse_svt_days(r.schedule_variance_svt) - clean.safe_numeric(r.svt)) <= 1e-6
        END AS svt_match,
        CASE
            WHEN COALESCE(r.schedule_variance_svt, '') = '' THEN 'missing'
            WHEN clean.parse_svt_days(r.schedule_variance_svt) IS NOT NULL THEN 'parsed'
            ELSE 'unparseable'
        END AS svt_parse_status,
        clean.safe_numeric(r.cpi) AS cpi_dup_num,
        clean.safe_numeric(r.spi) AS spi_dup_num,
        clean.safe_numeric(r.spit) AS spit_dup_num,
        clean.safe_numeric(r.p_factor_1) AS p_factor_dup_num,
        clean.safe_numeric(r.cpi_1) AS cpi_1_num,
        clean.safe_numeric(r.cpi_threshold) AS cpi_threshold_num,
        clean.safe_numeric(r.spit_1) AS spit_1_num,
        clean.safe_numeric(r.spit_threshold) AS spit_threshold_num
    FROM raw r
    JOIN dup d USING (row_hash)
),
metrics AS (
    SELECT
        b.*,
        b.ev_num - b.pv_num AS sv_calc,
        b.ev_num / NULLIF(b.pv_num, 0) AS spi_calc,
        b.ev_num - b.ac_num AS cv_calc,
        b.ev_num / NULLIF(b.ac_num, 0) AS cpi_calc,
        b.sv_num - (b.ev_num - b.pv_num) AS sv_diff,
        b.spi_num - (b.ev_num / NULLIF(b.pv_num, 0)) AS spi_diff,
        b.cv_num - (b.ev_num - b.ac_num) AS cv_diff,
        b.cpi_num - (b.ev_num / NULLIF(b.ac_num, 0)) AS cpi_diff,
        CASE WHEN b.sv_num IS NULL OR b.ev_num IS NULL OR b.pv_num IS NULL
             THEN NULL ELSE ABS(b.sv_num - (b.ev_num - b.pv_num)) <= 1e-6 END AS sv_formula_ok,
        CASE WHEN b.spi_num IS NULL OR b.ev_num IS NULL OR b.pv_num IS NULL OR b.pv_num = 0
             THEN NULL ELSE ABS(b.spi_num - (b.ev_num / b.pv_num)) <= 1e-6 END AS spi_formula_ok,
        CASE WHEN b.cv_num IS NULL OR b.ev_num IS NULL OR b.ac_num IS NULL
             THEN NULL ELSE ABS(b.cv_num - (b.ev_num - b.ac_num)) <= 1e-6 END AS cv_formula_ok,
        CASE WHEN b.cpi_num IS NULL OR b.ev_num IS NULL OR b.ac_num IS NULL OR b.ac_num = 0
             THEN NULL ELSE ABS(b.cpi_num - (b.ev_num / b.ac_num)) <= 1e-6 END AS cpi_formula_ok,
        CASE WHEN b.start_ts IS NOT NULL AND b.status_ts IS NOT NULL
             THEN b.start_ts > b.status_ts END AS start_after_status,
        CASE WHEN b.es_ts IS NOT NULL AND b.status_ts IS NOT NULL
             THEN b.es_ts > b.status_ts END AS es_after_status,
        LEAST(
            b.eact_pv_pf_1, b.eact_pv_pf_spi, b.eact_pv_pf_sci,
            b.eact_ed_pf_1, b.eact_ed_pf_spi, b.eact_ed_pf_spi_1,
            b.eact_es_pf_1, b.eact_es_pf_spit, b.eact_es_pf_scit
        ) AS earliest_eact,
        (b.eact_pv_pf_1 IS NULL AND b.eact_pv_pf_spi IS NULL AND b.eact_pv_pf_sci IS NULL
         AND b.eact_ed_pf_1 IS NULL AND b.eact_ed_pf_spi IS NULL AND b.eact_ed_pf_spi_1 IS NULL
         AND b.eact_es_pf_1 IS NULL AND b.eact_es_pf_spit IS NULL AND b.eact_es_pf_scit IS NULL) AS missing_eact,
        (b.eac_pf_1 IS NULL AND b.eac_pf_cpi IS NULL AND b.eac_pf_spi IS NULL
         AND b.eac_pf_spit IS NULL AND b.eac_pf_sci IS NULL AND b.eac_pf_scit IS NULL
         AND b.eac_pf_08_cpi_02_spi IS NULL AND b.eac_pf_08_cpi_02_spit IS NULL) AS missing_eac_cost,
        (COALESCE(b.name, '') = '' AND b.pv_num IS NULL AND b.ev_num IS NULL AND b.ac_num IS NULL) AS is_incomplete_record,
        COALESCE(b.ac_num = 0, FALSE) AS ac_zero,
        COALESCE(b.pv_num = 0, FALSE) AS pv_zero
    FROM base b
)
SELECT
    b.project_code AS project_code_raw,
    b.extracted_project_code AS project_code,
    b.extracted_project_name AS project_name_from_code,
    COALESCE(pm.project_name, b.extracted_project_name) AS project_name,
    b.name AS tracking_label,
    CASE
        WHEN b.name = 'Actual Schedule' THEN 'Actual Schedule'
        WHEN COALESCE(b.name, '') = '' THEN 'Blank Label'
        ELSE 'Tracking Period'
    END AS record_type,
    (COALESCE(b.name, '') = 'Actual Schedule') AS is_actual_schedule,
    (COALESCE(b.name, '') = '') AS is_blank_label,
    b.csv_field_count,
    CASE b.csv_field_count
        WHEN 36 THEN 'svt, cpi_1, cpi_threshold, spit_1, spit_threshold'
        WHEN 39 THEN 'spit_1, spit_threshold'
        WHEN 43 THEN 'column_42, column_43 (extra empty fields)'
        ELSE NULL
    END AS trailing_fields_missing,
    CASE b.csv_field_count
        WHEN 36 THEN 'Row truncated at end; missing trailing fields padded with empty strings by loader.'
        WHEN 39 THEN 'Row truncated at end; missing trailing fields padded with empty strings by loader.'
        WHEN 41 THEN 'Full 41-field row.'
        WHEN 43 THEN 'Two extra empty trailing fields; no data loss.'
    END AS csv_shape_note,
    (pm.project_code IS NOT NULL) AS project_exists_in_master,
    b.row_hash,
    b.start_ts AS start_tracking_period,
    b.status_ts AS status_date,
    b.es_ts AS earned_schedule_es,
    b.earned_schedule_es AS earned_schedule_es_raw,
    b.es_numeric AS earned_schedule_es_numeric,
    b.es_parse_status,
    (b.start_ts IS NULL) AS missing_start_tracking_period,
    (b.status_ts IS NULL) AS missing_status_date,
    (COALESCE(b.earned_schedule_es, '') = '') AS missing_es,
    b.eact_pv_pf_1,
    b.eact_pv_pf_spi,
    b.eact_pv_pf_sci,
    b.eact_ed_pf_1,
    b.eact_ed_pf_spi,
    b.eact_ed_pf_spi_1,
    b.eact_es_pf_1,
    b.eact_es_pf_spit,
    b.eact_es_pf_scit,
    b.missing_eact,
    b.eac_pf_1,
    b.eac_pf_cpi,
    b.eac_pf_spi,
    b.eac_pf_spit,
    b.eac_pf_sci,
    b.eac_pf_scit,
    b.eac_pf_08_cpi_02_spi,
    b.eac_pf_08_cpi_02_spit,
    b.missing_eac_cost,
    b.pv_num AS planned_value_pv,
    b.ev_num AS earned_value_ev,
    b.ac_num AS actual_cost_ac,
    b.sv_num AS schedule_variance_sv,
    b.spi_num AS schedule_performance_index_spi,
    b.cv_num AS cost_variance_cv,
    b.cpi_num AS cost_performance_index_cpi,
    b.spit_num AS schedule_performance_index_spit,
    b.p_factor_num AS p_factor,
    b.schedule_variance_svt AS schedule_variance_svt_raw,
    b.svt_text_days AS schedule_variance_svt_days,
    b.svt_num AS svt_numeric,
    b.svt_diff AS svt_diff_days,
    b.svt_match,
    b.svt_parse_status,
    b.cpi_dup_num AS cpi,
    b.spi_dup_num AS spi,
    b.spit_dup_num AS spit,
    b.p_factor_dup_num AS p_factor_1,
    b.svt_num AS svt,
    b.cpi_1_num AS cpi_1,
    b.cpi_threshold_num AS cpi_threshold,
    b.spit_1_num AS spit_1,
    b.spit_threshold_num AS spit_threshold,
    b.sv_calc,
    b.sv_diff,
    b.sv_formula_ok,
    b.spi_calc,
    b.spi_diff,
    b.spi_formula_ok,
    b.cv_calc,
    b.cv_diff,
    b.cv_formula_ok,
    b.cpi_calc,
    b.cpi_diff,
    b.cpi_formula_ok,
    1e-6::numeric AS formula_tolerance,
    (b.pv_num IS NULL) AS missing_pv,
    (b.ev_num IS NULL) AS missing_ev,
    (b.ac_num IS NULL) AS missing_ac,
    (b.sv_num IS NULL) AS missing_sv,
    (b.spi_num IS NULL) AS missing_spi,
    (b.cv_num IS NULL) AS missing_cv,
    (b.cpi_num IS NULL) AS missing_cpi,
    (b.spit_num IS NULL) AS missing_spit,
    (b.p_factor_num IS NULL) AS missing_p_factor,
    (COALESCE(b.schedule_variance_svt, '') = '') AS missing_svt,
    b.is_incomplete_record,
    b.ac_zero,
    b.pv_zero,
    b.start_after_status,
    b.es_after_status,
    CASE WHEN b.earliest_eact IS NULL OR b.status_ts IS NULL
         THEN NULL ELSE b.earliest_eact < b.status_ts END AS eact_before_status,
    b.duplicate_group_size,
    b.duplicate_rank,
    (b.duplicate_group_size > 1) AS is_exact_duplicate,
    (b.duplicate_rank > 1) AS is_duplicate_copy
FROM metrics b
LEFT JOIN (
    SELECT project_code, MIN(project_name) AS project_name
    FROM clean.clean_projects_master
    GROUP BY project_code
) pm ON pm.project_code = b.extracted_project_code;
