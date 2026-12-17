-- ============================================================
-- PHASE 5: CLEAN RISK ANALYSIS
-- Part 1: helpers, CSV-shape audit table, clean view
-- RAW public.risk_analysis is never modified.
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off

CREATE SCHEMA IF NOT EXISTS clean;
CREATE SCHEMA IF NOT EXISTS staging;
CREATE SCHEMA IF NOT EXISTS audit;

-- Parse duration text into hours.
-- Assumption documented in audit: 1w = 5d = 40h; 1d = 8h.
CREATE OR REPLACE FUNCTION clean.parse_duration_hours(t text)
RETURNS numeric
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
    s text;
    w integer;
    d integer;
    h integer;
BEGIN
    IF t IS NULL OR btrim(t) = '' THEN
        RETURN NULL;
    END IF;
    s := lower(btrim(t));
    IF s = '0' THEN
        RETURN 0;
    END IF;
    IF s ~ '^[0-9]+$' THEN
        RETURN s::numeric;
    END IF;
    IF s ~ '^([0-9]+w)? ?([0-9]+d)? ?([0-9]+h)?$' THEN
        w := COALESCE((regexp_match(s, '([0-9]+)w'))[1]::integer, 0);
        d := COALESCE((regexp_match(s, '([0-9]+)d'))[1]::integer, 0);
        h := COALESCE((regexp_match(s, '([0-9]+)h'))[1]::integer, 0);
        IF w = 0 AND d = 0 AND h = 0 THEN
            RETURN NULL;
        END IF;
        RETURN (w * 40 + d * 8 + h)::numeric;
    END IF;
    RETURN NULL;
EXCEPTION WHEN others THEN
    RETURN NULL;
END;
$$;

-- Document the variable-length CSV shape.
-- Counts were verified against dslib_sql_export/03_risk_analysis.csv.
DROP TABLE IF EXISTS staging.risk_analysis_csv_shape;
CREATE TABLE staging.risk_analysis_csv_shape (
    field_count integer PRIMARY KEY,
    row_count integer NOT NULL,
    note text
);

INSERT INTO staging.risk_analysis_csv_shape (field_count, row_count, note) VALUES
    (8, 6340, 'Minimal rows: project_code, ID, Name only, plus padding.'),
    (22, 31, 'Intermediate width; loader padded trailing fields with empty strings.'),
    (23, 42, 'Intermediate width; loader padded trailing fields with empty strings.'),
    (24, 98, 'Intermediate width; loader padded trailing fields with empty strings.'),
    (25, 1732, 'Intermediate width; loader padded trailing fields with empty strings.'),
    (26, 15737, 'Full 26-field CSV header width.'),
    (27, 319, 'Overflow field column_27 populated.'),
    (28, 1222, 'Overflow fields column_27..column_28 populated.'),
    (30, 105, 'Maximum width; overflow fields column_27..column_30 populated.');

-- ------------------------------------------------------------
-- Clean view
-- ------------------------------------------------------------
DROP VIEW IF EXISTS clean.clean_risk_analysis;

CREATE VIEW clean.clean_risk_analysis AS
WITH raw AS (
    SELECT r.*, md5(r::text) AS row_hash
    FROM public.risk_analysis r
),
dup AS (
    SELECT row_hash, COUNT(*) AS duplicate_group_size
    FROM raw
    GROUP BY row_hash
),
tail AS (
    SELECT
        r.*,
        d.duplicate_group_size,
        ROW_NUMBER() OVER (PARTITION BY r.row_hash ORDER BY r.project_code, r.id, r.name) AS duplicate_rank,
        t.n AS tail_n,
        t.vals AS tail_vals,
        t.names AS tail_names,
        t.positions AS tail_positions
    FROM raw r
    JOIN dup d USING (row_hash)
    CROSS JOIN LATERAL (
        SELECT
            (COUNT(*) FILTER (WHERE btrim(COALESCE(v, '')) <> ''))::integer AS n,
            array_agg(v ORDER BY pos) FILTER (WHERE btrim(COALESCE(v, '')) <> '') AS vals,
            array_agg(colname ORDER BY pos) FILTER (WHERE btrim(COALESCE(v, '')) <> '') AS names,
            array_agg(pos ORDER BY pos) FILTER (WHERE btrim(COALESCE(v, '')) <> '') AS positions
        FROM (VALUES
            (20, 'column_19', r.column_19),
            (21, 'column_20', r.column_20),
            (22, 'column_21', r.column_21),
            (23, 'column_22', r.column_22),
            (24, 'column_23', r.column_23),
            (25, 'column_24', r.column_24),
            (26, 'column_25', r.column_25),
            (27, 'column_27', r.column_27),
            (28, 'column_28', r.column_28),
            (29, 'column_29', r.column_29),
            (30, 'column_30', r.column_30)
        ) x(pos, colname, v)
    ) t
),
parsed AS (
    SELECT
        t.*,
        NULLIF(substring(t.project_code FROM '^(C[0-9]{4}-[0-9]+)'), '') AS extracted_project_code,
        NULLIF(btrim(substring(t.project_code FROM '^C[0-9]{4}-[0-9]+\s*(.*)$')), '') AS project_name_from_code,
        CASE WHEN btrim(COALESCE(t.id, '')) ~ '^[0-9]+$' THEN btrim(t.id)::integer END AS activity_id,
        CASE
            WHEN btrim(COALESCE(t.duration, '')) = '' THEN NULL
            WHEN btrim(t.duration) = '0' THEN 0
            WHEN btrim(t.duration) ~ '^[0-9]+h$' THEN (regexp_match(btrim(t.duration), '^([0-9]+)h$'))[1]::numeric
            ELSE NULL
        END AS duration_hours,
        CASE
            WHEN btrim(COALESCE(t.duration, '')) = '' THEN 'missing'
            WHEN btrim(t.duration) = '0' THEN 'zero_milestone'
            WHEN btrim(t.duration) ~ '^[0-9]+h$' THEN 'valid_hours'
            ELSE 'invalid'
        END AS duration_parse_status,
        CASE
            WHEN btrim(t.duration) ~ '^[0-9]+h$' THEN (regexp_match(btrim(t.duration), '^([0-9]+)h$'))[1]::numeric
        END AS duration_block_hours,
        clean.safe_numeric(t.optimistic) AS optimistic_value,
        clean.safe_numeric(t.most_probable) AS most_probable_value,
        clean.safe_numeric(t.pessimistic) AS pessimistic_value,
        CASE
            WHEN COALESCE(btrim(t.optimistic), '') = ''
             AND COALESCE(btrim(t.most_probable), '') = ''
             AND COALESCE(btrim(t.pessimistic), '') = '' THEN 'missing'
            WHEN t.description = 'manual - absolute' THEN 'absolute_hours'
            WHEN t.description IN ('standard - symmetric', 'standard - no risk', 'standard - skewed right', 'standard - skewed left', 'manual - relative') THEN 'percentage'
            WHEN btrim(COALESCE(t.optimistic, '')) ~* '^[0-9]+[wdh]( [0-9]+[wdh])*$'
              OR btrim(COALESCE(t.most_probable, '')) ~* '^[0-9]+[wdh]( [0-9]+[wdh])*$'
              OR btrim(COALESCE(t.pessimistic, '')) ~* '^[0-9]+[wdh]( [0-9]+[wdh])*$' THEN 'duration_text'
            ELSE 'unclassified_numeric'
        END AS named_value_unit,
        (t.tail_n >= 3) AS pct_block_present,
        CASE WHEN t.tail_n >= 3 THEN clean.safe_numeric(t.tail_vals[t.tail_n - 2]) END AS pct_block_optimistic,
        CASE WHEN t.tail_n >= 3 THEN clean.safe_numeric(t.tail_vals[t.tail_n - 1]) END AS pct_block_most_probable,
        CASE WHEN t.tail_n >= 3 THEN clean.safe_numeric(t.tail_vals[t.tail_n]) END AS pct_block_pessimistic,
        CASE WHEN t.tail_n = 3 THEN concat_ws(',', t.tail_names[t.tail_n - 2], t.tail_names[t.tail_n - 1], t.tail_names[t.tail_n]) END AS pct_block_positions,
        (btrim(COALESCE(t.description, '')) <> '') AS has_description
    FROM tail t
),
calc AS (
    SELECT
        p.*,
        (p.optimistic_value IS NOT NULL
         AND p.most_probable_value IS NOT NULL
         AND p.pessimistic_value IS NOT NULL
         AND p.pct_block_optimistic IS NOT NULL
         AND p.pct_block_most_probable IS NOT NULL
         AND p.pct_block_pessimistic IS NOT NULL
         AND abs(p.pct_block_optimistic - p.optimistic_value) <= 1e-6
         AND abs(p.pct_block_most_probable - p.most_probable_value) <= 1e-6
         AND abs(p.pct_block_pessimistic - p.pessimistic_value) <= 1e-6) AS matches_named,
        (p.pct_block_optimistic = 99 AND p.pct_block_most_probable = 100 AND p.pct_block_pessimistic = 101) AS is_default_99_100_101,
        (p.optimistic_value IS NOT NULL
         AND p.most_probable_value IS NOT NULL
         AND p.pessimistic_value IS NOT NULL
         AND p.duration_block_hours IS NOT NULL
         AND p.duration_block_hours > 0
         AND abs(p.pct_block_optimistic - p.optimistic_value * p.duration_block_hours / 100) <= 1
         AND abs(p.pct_block_most_probable - p.most_probable_value * p.duration_block_hours / 100) <= 1
         AND abs(p.pct_block_pessimistic - p.pessimistic_value * p.duration_block_hours / 100) <= 1) AS abs_from_named,
        (p.optimistic_value IS NOT NULL
         AND p.most_probable_value IS NOT NULL
         AND p.pessimistic_value IS NOT NULL
         AND p.duration_block_hours IS NOT NULL
         AND p.duration_block_hours > 0
         AND abs(p.pct_block_optimistic - p.optimistic_value / p.duration_block_hours * 100) <= 1
         AND abs(p.pct_block_most_probable - p.most_probable_value / p.duration_block_hours * 100) <= 1
         AND abs(p.pct_block_pessimistic - p.pessimistic_value / p.duration_block_hours * 100) <= 1) AS manual_abs_conversion
    FROM parsed p
),
status AS (
    SELECT
        c.*,
        CASE
            WHEN c.tail_n = 0 THEN 'missing'
            WHEN c.tail_n <> 3 THEN 'partial_block'
            WHEN c.optimistic_value IS NULL AND c.most_probable_value IS NULL AND c.pessimistic_value IS NULL THEN
                CASE
                    WHEN c.is_default_99_100_101 THEN 'default_99_100_101'
                    WHEN c.duration_block_hours IS NOT NULL
                     AND c.duration_block_hours > 0
                     AND abs(c.pct_block_optimistic - 99 * c.duration_block_hours / 100) <= 1
                     AND abs(c.pct_block_most_probable - 100 * c.duration_block_hours / 100) <= 1
                     AND abs(c.pct_block_pessimistic - 101 * c.duration_block_hours / 100) <= 1 THEN 'absolute_hours_default'
                    ELSE 'block_only'
                END
            WHEN c.optimistic_value IS NULL OR c.most_probable_value IS NULL OR c.pessimistic_value IS NULL THEN 'named_incomplete'
            WHEN c.matches_named THEN 'matches_named'
            WHEN c.manual_abs_conversion AND c.description = 'manual - absolute' THEN 'manual_absolute_conversion'
            WHEN c.manual_abs_conversion AND COALESCE(c.description, '') <> 'manual - absolute' THEN 'description_mismatch'
            WHEN c.abs_from_named THEN 'absolute_hours_anomaly'
            WHEN c.duration_block_hours IS NULL THEN 'absolute_hours_unreconciled'
            ELSE 'differs'
        END AS pct_block_status,
        CASE
            WHEN COALESCE(btrim(c.optimistic), '') = ''
             AND COALESCE(btrim(c.most_probable), '') = ''
             AND COALESCE(btrim(c.pessimistic), '') = ''
             AND c.tail_n = 0 THEN 'no_risk_data'
            WHEN c.tail_n = 0 THEN 'named_only'
            WHEN COALESCE(btrim(c.optimistic), '') = ''
             AND COALESCE(btrim(c.most_probable), '') = ''
             AND COALESCE(btrim(c.pessimistic), '') = '' THEN 'block_only'
            ELSE 'complete'
        END AS risk_data_status
    FROM calc c
),
project_master AS (
    SELECT project_code, MIN(project_name) AS project_name
    FROM clean.clean_projects_master
    GROUP BY project_code
),
baseline AS (
    SELECT
        project_code,
        activity_id,
        MIN(activity_name) AS activity_name,
        MIN(duration_days) AS duration_days,
        COUNT(*) AS row_count
    FROM clean.clean_baseline_schedule
    WHERE activity_id IS NOT NULL
    GROUP BY project_code, activity_id
),
derived AS (
    SELECT
        s.*,
        CASE s.named_value_unit
            WHEN 'percentage' THEN s.optimistic_value * s.duration_hours / 100
            WHEN 'absolute_hours' THEN s.optimistic_value
            WHEN 'duration_text' THEN clean.parse_duration_hours(s.optimistic)
        END AS optimistic_hours,
        CASE s.named_value_unit
            WHEN 'percentage' THEN s.most_probable_value * s.duration_hours / 100
            WHEN 'absolute_hours' THEN s.most_probable_value
            WHEN 'duration_text' THEN clean.parse_duration_hours(s.most_probable)
        END AS most_probable_hours,
        CASE s.named_value_unit
            WHEN 'percentage' THEN s.pessimistic_value * s.duration_hours / 100
            WHEN 'absolute_hours' THEN s.pessimistic_value
            WHEN 'duration_text' THEN clean.parse_duration_hours(s.pessimistic)
        END AS pessimistic_hours,
        CASE
            WHEN s.named_value_unit = 'percentage' THEN s.optimistic_value
            WHEN s.named_value_unit = 'absolute_hours' AND s.duration_hours > 0 THEN s.optimistic_value / s.duration_hours * 100
            WHEN s.named_value_unit = 'duration_text' AND s.duration_hours > 0 THEN clean.parse_duration_hours(s.optimistic) / s.duration_hours * 100
        END AS optimistic_pct,
        CASE
            WHEN s.named_value_unit = 'percentage' THEN s.most_probable_value
            WHEN s.named_value_unit = 'absolute_hours' AND s.duration_hours > 0 THEN s.most_probable_value / s.duration_hours * 100
            WHEN s.named_value_unit = 'duration_text' AND s.duration_hours > 0 THEN clean.parse_duration_hours(s.most_probable) / s.duration_hours * 100
        END AS most_probable_pct,
        CASE
            WHEN s.named_value_unit = 'percentage' THEN s.pessimistic_value
            WHEN s.named_value_unit = 'absolute_hours' AND s.duration_hours > 0 THEN s.pessimistic_value / s.duration_hours * 100
            WHEN s.named_value_unit = 'duration_text' AND s.duration_hours > 0 THEN clean.parse_duration_hours(s.pessimistic) / s.duration_hours * 100
        END AS pessimistic_pct,
        (s.duplicate_group_size > 1) AS is_duplicate,
        (s.duplicate_rank > 1) AS is_duplicate_copy,
        (btrim(COALESCE(s.id, '')) = '0') AS is_project_summary,
        (btrim(COALESCE(s.id, '')) = '' OR btrim(COALESCE(s.name, '')) = '') AS is_unidentified_row,
        (btrim(COALESCE(s.duration, '')) = '') AS has_missing_duration,
        (btrim(COALESCE(s.duration, '')) = '0') AS has_zero_duration,
        (btrim(COALESCE(s.description, '')) = '') AS has_missing_description,
        (btrim(COALESCE(s.optimistic, '')) ~* '^[0-9]+[wdh]( [0-9]+[wdh])*$'
         OR btrim(COALESCE(s.most_probable, '')) ~* '^[0-9]+[wdh]( [0-9]+[wdh])*$'
         OR btrim(COALESCE(s.pessimistic, '')) ~* '^[0-9]+[wdh]( [0-9]+[wdh])*$') AS has_text_duration_estimates,
        (s.pct_block_status IN ('absolute_hours_anomaly', 'absolute_hours_default', 'absolute_hours_unreconciled', 'description_mismatch')) AS has_absolute_hours_block,
        ((btrim(COALESCE(s.optimistic, '')) <> '' AND clean.safe_numeric(s.optimistic) IS NULL AND clean.parse_duration_hours(s.optimistic) IS NULL)
         OR (btrim(COALESCE(s.most_probable, '')) <> '' AND clean.safe_numeric(s.most_probable) IS NULL AND clean.parse_duration_hours(s.most_probable) IS NULL)
         OR (btrim(COALESCE(s.pessimistic, '')) <> '' AND clean.safe_numeric(s.pessimistic) IS NULL AND clean.parse_duration_hours(s.pessimistic) IS NULL)) AS has_invalid_named_value,
        (s.named_value_unit = 'percentage'
         AND s.optimistic_value IS NOT NULL
         AND s.most_probable_value IS NOT NULL
         AND s.pessimistic_value IS NOT NULL
         AND (s.optimistic_value > s.most_probable_value OR s.most_probable_value > s.pessimistic_value)) AS has_non_monotonic_named,
        (s.risk_data_status IN ('no_risk_data', 'block_only') OR s.activity_id IS NULL OR btrim(COALESCE(s.name, '')) = '') AS is_incomplete_record
    FROM status s
)
SELECT
    d.project_code AS project_code_raw,
    d.id,
    d.name,
    d.duration AS duration_raw,
    d.description AS description_raw,
    d.optimistic,
    d.most_probable,
    d.pessimistic,
    d.column_8,
    d.column_9,
    d.column_10,
    d.column_11,
    d.column_12,
    d.column_13,
    d.column_14,
    d.column_15,
    d.column_16,
    d.column_17,
    d.column_18,
    d.column_19,
    d.column_20,
    d.column_21,
    d.column_22,
    d.column_23,
    d.column_24,
    d.column_25,
    d.column_27,
    d.column_28,
    d.column_29,
    d.column_30,
    d.extracted_project_code AS project_code,
    d.project_name_from_code,
    COALESCE(pm.project_name, d.project_name_from_code) AS project_name,
    (pm.project_code IS NOT NULL) AS project_exists_in_master,
    d.id AS activity_id_raw,
    d.activity_id,
    d.name AS activity_name,
    d.duration_hours,
    d.duration_parse_status,
    d.has_description,
    d.optimistic_value,
    d.most_probable_value,
    d.pessimistic_value,
    d.named_value_unit,
    d.optimistic_hours,
    d.most_probable_hours,
    d.pessimistic_hours,
    d.optimistic_pct,
    d.most_probable_pct,
    d.pessimistic_pct,
    d.optimistic_hours / NULLIF(d.most_probable_hours, 0) * 100 AS optimistic_pct_of_most_probable,
    d.pessimistic_hours / NULLIF(d.most_probable_hours, 0) * 100 AS pessimistic_pct_of_most_probable,
    d.pct_block_present,
    d.tail_n AS pct_block_tail_value_count,
    d.pct_block_optimistic,
    d.pct_block_most_probable,
    d.pct_block_pessimistic,
    d.pct_block_positions,
    d.pct_block_status,
    d.pct_block_optimistic - d.optimistic_value AS pct_block_diff_optimistic,
    d.pct_block_most_probable - d.most_probable_value AS pct_block_diff_most_probable,
    d.pct_block_pessimistic - d.pessimistic_value AS pct_block_diff_pessimistic,
    d.risk_data_status,
    d.is_project_summary,
    d.is_unidentified_row,
    d.has_missing_duration,
    d.has_zero_duration,
    d.has_text_duration_estimates,
    d.has_absolute_hours_block,
    d.has_missing_description,
    d.has_invalid_named_value,
    d.has_non_monotonic_named,
    d.is_incomplete_record,
    (btrim(COALESCE(d.project_code, '')) = '') AS missing_project_code,
    (btrim(COALESCE(d.id, '')) = '') AS missing_activity_id,
    (btrim(COALESCE(d.name, '')) = '') AS missing_activity_name,
    (btrim(COALESCE(d.duration, '')) = '') AS missing_duration,
    (btrim(COALESCE(d.description, '')) = '') AS missing_description,
    (btrim(COALESCE(d.optimistic, '')) = '') AS missing_optimistic,
    (btrim(COALESCE(d.most_probable, '')) = '') AS missing_most_probable,
    (btrim(COALESCE(d.pessimistic, '')) = '') AS missing_pessimistic,
    d.row_hash,
    d.duplicate_group_size,
    d.duplicate_rank,
    d.is_duplicate,
    d.is_duplicate_copy,
    (bl.activity_id IS NOT NULL) AS activity_exists_in_baseline,
    bl.activity_name AS baseline_activity_name,
    bl.duration_days AS baseline_duration_days,
    bl.row_count AS baseline_row_count,
    CASE
        WHEN d.duration_hours IS NOT NULL AND bl.duration_days IS NOT NULL
        THEN abs(d.duration_hours - bl.duration_days * 8) <= 1e-6
    END AS duration_matches_baseline,
    d.duration_hours / NULLIF(bl.duration_days * 8, 0) AS duration_ratio_vs_baseline
FROM derived d
LEFT JOIN project_master pm ON pm.project_code = d.extracted_project_code
LEFT JOIN baseline bl
       ON bl.project_code = d.extracted_project_code
      AND bl.activity_id = d.activity_id;
