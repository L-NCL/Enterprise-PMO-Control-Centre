-- ============================================================
-- PHASE 6: CLEAN RESOURCES
-- Part 1: availability parser, clean view, normalised assignment view
-- RAW public.resources is never modified.
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off

CREATE SCHEMA IF NOT EXISTS clean;

-- Conservative availability parser.
-- Only values that can be read with confidence are given a capacity/unit.
-- Everything else is classified as unclassified_text with capacity NULL.
CREATE OR REPLACE FUNCTION clean.classify_availability(
    t text,
    OUT class text,
    OUT capacity numeric,
    OUT unit text,
    OUT percent numeric
)
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
    s text;
    m text[];
BEGIN
    IF t IS NULL OR btrim(t) = '' THEN
        class := 'missing';
        RETURN;
    END IF;
    s := btrim(t);

    -- Plain number: capacity is real, but the unit is not stated.
    IF s ~ '^[0-9]+([.][0-9]+)?$' THEN
        class := 'numeric_capacity';
        capacity := s::numeric;
        unit := 'unspecified';
        RETURN;
    END IF;

    -- People counts.
    m := regexp_match(s, '^([0-9]+([.][0-9]+)?)[[:space:]]+(people|persons|person|person\(s\)|mensen|arbeiders|men|workers)$', 'i');
    IF m IS NOT NULL THEN
        class := 'people_capacity';
        capacity := m[1]::numeric;
        unit := 'people';
        RETURN;
    END IF;

    -- Machine / equipment counts.
    m := regexp_match(s, '^([0-9]+([.][0-9]+)?)[[:space:]]+(mach|machines|cranes|crane|lifts|lift|telehandler|polemachine|kranen|assembly crane|x-crane|pump and mixer)$', 'i');
    IF m IS NOT NULL THEN
        class := 'machine_capacity';
        capacity := m[1]::numeric;
        unit := 'machines';
        RETURN;
    END IF;

    -- "<count> <percent>%", e.g. "2 100%" or "1 200%".
    m := regexp_match(s, '^([0-9]+([.][0-9]+)?)[[:space:]]+([0-9]+([.][0-9]+)?)%$');
    IF m IS NOT NULL THEN
        class := 'percentage_capacity';
        capacity := m[1]::numeric;
        percent := m[3]::numeric;
        unit := 'percent';
        RETURN;
    END IF;

    -- Role names, codes, aliases, hours/weeks and other unusual formats.
    class := 'unclassified_text';
    RETURN;
END;
$$;

-- ------------------------------------------------------------
-- Resource rows
-- ------------------------------------------------------------
DROP VIEW IF EXISTS clean.clean_resources;

CREATE VIEW clean.clean_resources AS
WITH raw AS (
    SELECT r.*, md5(r::text) AS row_hash
    FROM public.resources r
),
base AS (
    SELECT
        r.*,
        NULLIF(substring(r.project_code FROM '^(C[0-9]{4}-[0-9]+)'), '') AS extracted_project_code,
        NULLIF(btrim(substring(r.project_code FROM '^C[0-9]{4}-[0-9]+[[:space:]]*(.*)$')), '') AS project_name_from_code,
        CASE WHEN btrim(COALESCE(r.id, '')) ~ '^[0-9]+$' THEN btrim(r.id)::integer END AS resource_id,
        CASE
            WHEN lower(btrim(COALESCE(r.type, ''))) = 'renewable' THEN 'Renewable'
            WHEN lower(btrim(COALESCE(r.type, ''))) = 'consumable' THEN 'Consumable'
            WHEN btrim(COALESCE(r.type, '')) = '' THEN NULL
            ELSE btrim(r.type)
        END AS standard_type,
        (btrim(COALESCE(r.type, '')) <> '') AS has_type,
        clean.safe_numeric(r.cost_use) AS cost_use_value,
        clean.safe_numeric(r.cost_unit) AS cost_unit_value,
        clean.safe_numeric(r.total_cost) AS total_cost_value,
        (SELECT count(*)
         FROM regexp_split_to_table(COALESCE(r.assigned_to, ''), ';') AS s(seg)
         WHERE btrim(seg) <> '') AS assignment_count,
        (btrim(COALESCE(r.column_10, '')) <> '' OR btrim(COALESCE(r.column_11, '')) <> ''
         OR btrim(COALESCE(r.column_12, '')) <> '' OR btrim(COALESCE(r.column_13, '')) <> ''
         OR btrim(COALESCE(r.column_14, '')) <> '' OR btrim(COALESCE(r.column_15, '')) <> ''
         OR btrim(COALESCE(r.column_16, '')) <> '' OR btrim(COALESCE(r.column_17, '')) <> ''
         OR btrim(COALESCE(r.column_18, '')) <> '' OR btrim(COALESCE(r.column_19, '')) <> ''
         OR btrim(COALESCE(r.column_20, '')) <> '') AS has_overflow_fields,
        clean.safe_numeric(r.column_20) AS cost_share_pct,
        MAX(clean.safe_numeric(r.column_10)) OVER (PARTITION BY r.project_code) AS project_cost_grand_total,
        count(*) OVER (PARTITION BY r.project_code, btrim(r.id)) AS id_group_size,
        (btrim(COALESCE(r.id, '')) = '' AND btrim(COALESCE(r.name, '')) = ''
         AND btrim(COALESCE(r.type, '')) = '' AND btrim(COALESCE(r.availability, '')) = ''
         AND btrim(COALESCE(r.cost_use, '')) = '' AND btrim(COALESCE(r.cost_unit, '')) = ''
         AND btrim(COALESCE(r.total_cost, '')) = '' AND btrim(COALESCE(r.assigned_to, '')) = '') AS is_blank_summary_row
    FROM raw r
),
availability AS (
    SELECT
        b.*,
        a.class AS availability_class,
        a.capacity AS availability_capacity,
        a.unit AS availability_unit,
        a.percent AS availability_percent
    FROM base b
    CROSS JOIN LATERAL clean.classify_availability(b.availability) a
),
project_master AS (
    SELECT project_code, MIN(project_name) AS project_name
    FROM clean.clean_projects_master
    GROUP BY project_code
)
SELECT
    -- All original 20 raw columns, preserved.
    b.project_code AS project_code_raw,
    b.id,
    b.name,
    b.type,
    b.availability,
    b.cost_use,
    b.cost_unit,
    b.assigned_to,
    b.total_cost,
    b.column_10,
    b.column_11,
    b.column_12,
    b.column_13,
    b.column_14,
    b.column_15,
    b.column_16,
    b.column_17,
    b.column_18,
    b.column_19,
    b.column_20,
    -- Project identification.
    b.extracted_project_code AS project_code,
    b.project_name_from_code,
    COALESCE(pm.project_name, b.project_name_from_code) AS project_name,
    (pm.project_code IS NOT NULL) AS project_exists_in_master,
    -- Resource identification.
    b.id AS resource_id_raw,
    b.resource_id,
    b.name AS resource_name,
    -- Resource type.
    b.type AS resource_type_raw,
    b.standard_type AS resource_type,
    b.has_type AS has_resource_type,
    (b.standard_type IN ('Renewable', 'Consumable')) AS resource_type_recognised,
    -- Availability.
    b.availability AS availability_raw,
    b.availability_class,
    b.availability_capacity,
    b.availability_unit,
    b.availability_percent,
    CASE
        WHEN b.availability_class = 'missing' THEN 'missing'
        WHEN b.availability_class = 'unclassified_text' THEN 'unclassified'
        ELSE 'parsed'
    END AS availability_parse_status,
    -- Financials: preserved raw above, typed below. No currency is assumed.
    b.cost_use_value,
    b.cost_unit_value,
    b.total_cost_value,
    (b.cost_use_value = 0) AS cost_use_is_zero,
    (b.cost_unit_value = 0) AS cost_unit_is_zero,
    (b.total_cost_value = 0) AS total_cost_is_zero,
    -- Assignments.
    b.assignment_count,
    (b.assignment_count > 0) AS has_assignments,
    -- Overflow fields.
    b.has_overflow_fields,
    b.cost_share_pct,
    b.project_cost_grand_total,
    CASE
        WHEN b.cost_share_pct IS NOT NULL
         AND b.total_cost_value IS NOT NULL
         AND b.project_cost_grand_total > 0
        THEN abs(b.cost_share_pct - b.total_cost_value / b.project_cost_grand_total * 100) <= 1e-6
    END AS cost_share_matches_total,
    -- Missing-value flags.
    (btrim(COALESCE(b.id, '')) = '') AS missing_resource_id,
    (btrim(COALESCE(b.name, '')) = '') AS missing_resource_name,
    (btrim(COALESCE(b.type, '')) = '') AS missing_resource_type,
    (btrim(COALESCE(b.availability, '')) = '') AS missing_availability,
    (btrim(COALESCE(b.cost_use, '')) = '') AS missing_cost_use,
    (btrim(COALESCE(b.cost_unit, '')) = '') AS missing_cost_unit,
    (btrim(COALESCE(b.total_cost, '')) = '') AS missing_total_cost,
    (btrim(COALESCE(b.assigned_to, '')) = '') AS missing_assigned_to,
    -- Data-quality flags.
    b.is_blank_summary_row,
    (b.resource_id IS NULL AND NOT b.is_blank_summary_row) AS is_unidentified_row,
    (b.resource_id IS NOT NULL AND b.id_group_size > 1) AS is_duplicate_resource_id,
    (b.availability_class = 'numeric_capacity') AS has_unspecified_availability_unit,
    (b.availability_class = 'unclassified_text') AS has_unclassified_availability,
    ((btrim(COALESCE(b.id, '')) = '') OR (btrim(COALESCE(b.name, '')) = '')
     OR (btrim(COALESCE(b.type, '')) = '') OR b.availability_class = 'unclassified_text') AS is_incomplete_record,
    -- Row identity.
    b.row_hash,
    b.id_group_size,
    b.is_blank_summary_row AS is_summary_record
FROM availability b
LEFT JOIN project_master pm ON pm.project_code = b.extracted_project_code;

-- ------------------------------------------------------------
-- Normalised resource-to-activity assignments
-- One row per non-empty segment of Assigned To.
-- ------------------------------------------------------------
DROP VIEW IF EXISTS clean.clean_resource_activity_assignments;

CREATE VIEW clean.clean_resource_activity_assignments AS
WITH segments AS (
    SELECT
        r.project_code AS project_code_raw,
        NULLIF(substring(r.project_code FROM '^(C[0-9]{4}-[0-9]+)'), '') AS project_code,
        r.id AS resource_id_raw,
        CASE WHEN btrim(COALESCE(r.id, '')) ~ '^[0-9]+$' THEN btrim(r.id)::integer END AS resource_id,
        r.name AS resource_name,
        ord AS segment_ordinal,
        btrim(seg) AS assignment_raw,
        ROW_NUMBER() OVER (PARTITION BY r.project_code, r.id ORDER BY ord) AS assignment_seq
    FROM public.resources r
    CROSS JOIN LATERAL regexp_split_to_table(COALESCE(r.assigned_to, ''), ';') WITH ORDINALITY AS t(seg, ord)
    WHERE btrim(seg) <> ''
),
parsed AS (
    SELECT
        s.*,
        (regexp_match(s.assignment_raw, '^([0-9]+)'))[1] AS activity_id_raw,
        (regexp_match(s.assignment_raw, '^[0-9]+\[([0-9]+([.][0-9]+)?) '))[1] AS quantity_name,
        (regexp_match(s.assignment_raw, '^[0-9]+\[([0-9]+([.][0-9]+)?)[A-Za-z] '))[1] AS quantity_unit,
        (regexp_match(s.assignment_raw, '^[0-9]+\[[0-9]+([.][0-9]+)?([A-Za-z]) '))[2] AS unit_marker_after_qty,
        (regexp_match(s.assignment_raw, '^[0-9]+\[[0-9]+([.][0-9]+)? (.+)\]$'))[2] AS name_in_brackets,
        (regexp_match(s.assignment_raw, '^[0-9]+\[[0-9]+([.][0-9]+)?[A-Za-z] (.+)\]$'))[2] AS name_after_unit
    FROM segments s
),
classified AS (
    SELECT
        p.*,
        CASE
            WHEN p.assignment_raw ~ '^[0-9]+$' THEN 'bare_id'
            WHEN p.assignment_raw ~ '^[0-9]+\[[0-9]+([.][0-9]+)? .+\]$' THEN 'id_quantity_name'
            WHEN p.assignment_raw ~ '^[0-9]+\[[0-9]+([.][0-9]+)?[A-Za-z] .+\]$' THEN 'id_quantity_unit_name'
            ELSE 'malformed'
        END AS assignment_parse_status
    FROM parsed p
),
final AS (
    SELECT
        c.*,
        CASE WHEN btrim(COALESCE(c.activity_id_raw, '')) ~ '^[0-9]+$' THEN c.activity_id_raw::integer END AS activity_id,
        CASE c.assignment_parse_status
            WHEN 'id_quantity_name' THEN clean.safe_numeric(c.quantity_name)
            WHEN 'id_quantity_unit_name' THEN clean.safe_numeric(c.quantity_unit)
        END AS allocation_quantity,
        CASE WHEN c.assignment_parse_status = 'id_quantity_unit_name' THEN c.unit_marker_after_qty END AS allocation_unit_marker,
        CASE c.assignment_parse_status
            WHEN 'id_quantity_name' THEN c.name_in_brackets
            WHEN 'id_quantity_unit_name' THEN c.name_after_unit
        END AS resource_name_in_assignment
    FROM classified c
),
baseline_keys AS (
    SELECT DISTINCT project_code, activity_id
    FROM clean.clean_baseline_schedule
    WHERE activity_id IS NOT NULL
)
SELECT
    f.project_code_raw,
    f.project_code,
    f.resource_id_raw,
    f.resource_id,
    f.resource_name,
    f.segment_ordinal,
    f.assignment_seq,
    f.assignment_raw,
    f.activity_id_raw,
    f.activity_id,
    f.allocation_quantity,
    (f.allocation_quantity = 0) AS allocation_quantity_is_zero,
    f.allocation_unit_marker,
    f.resource_name_in_assignment,
    f.assignment_parse_status,
    (f.assignment_parse_status <> 'malformed') AS assignment_parsed,
    CASE WHEN f.assignment_parse_status = 'bare_id' THEN NULL
         ELSE f.resource_name_in_assignment IS DISTINCT FROM f.resource_name END AS assignment_name_mismatch,
    CASE WHEN f.assignment_parse_status = 'bare_id' THEN NULL
         ELSE f.resource_name_in_assignment IS NOT DISTINCT FROM f.resource_name END AS assignment_name_matches,
    (bk.activity_id IS NOT NULL) AS activity_exists_in_baseline
FROM final f
LEFT JOIN baseline_keys bk
       ON bk.project_code = f.project_code
      AND bk.activity_id = f.activity_id;

COMMENT ON VIEW clean.clean_resources IS
'Phase 6 clean resource view: all 20 raw columns preserved plus typed financials, standardised type, conservative availability parsing, overflow documentation and quality flags. No rows deleted.';
COMMENT ON VIEW clean.clean_resource_activity_assignments IS
'Phase 6 normalised assignments: one row per non-empty semicolon-separated Assigned To segment, with activity linkage and quantity/name parsing. Bare IDs keep NULL quantity.';
