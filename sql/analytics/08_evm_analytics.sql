-- ============================================================
-- PHASE 8: SQL ANALYTICAL LAYER
-- Task 3 (cont): Latest Project Status
-- analytics.vw_latest_project_status
-- One row per project: latest valid tracking-period record
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off

DROP VIEW IF EXISTS analytics.vw_latest_project_status;

CREATE VIEW analytics.vw_latest_project_status AS
WITH ranked AS (
    SELECT
        te.project_code,
        te.tracking_label,
        te.record_type,
        te.is_actual_schedule,
        te.is_blank_label,
        te.start_tracking_period,
        te.status_date,
        te.planned_value_pv AS pv,
        te.earned_value_ev AS ev,
        te.actual_cost_ac AS ac,
        te.earned_schedule_es,
        te.earned_schedule_es_numeric,
        te.es_parse_status,
        -- EAC forecasts
        te.eac_pf_1 AS eac_pf_1,
        te.eac_pf_cpi AS eac_pf_cpi,
        te.eac_pf_spi AS eac_pf_spi,
        te.eac_pf_scit AS eac_pf_scit,
        te.eac_pf_spit AS eac_pf_spit,
        te.eac_pf_08_cpi_02_spi AS eac_pf_08_cpi_02_spi,
        te.eac_pf_08_cpi_02_spit AS eac_pf_08_cpi_02_spit,
        -- EAC date forecasts
        te.eact_ed_pf_1 AS eact_ed_pf_1,
        te.eact_ed_pf_spi AS eact_ed_pf_spi,
        te.eact_ed_pf_spi_1 AS eact_ed_pf_spi_1,
        te.eact_es_pf_1 AS eact_es_pf_1,
        te.eact_es_pf_scit AS eact_es_pf_scit,
        te.eact_es_pf_spit AS eact_es_pf_spit,
        te.eact_pv_pf_1 AS eact_pv_pf_1,
        te.eact_pv_pf_sci AS eact_pv_pf_sci,
        te.eact_pv_pf_spi AS eact_pv_pf_spi,
        -- Performance indices
        te.sv_calc AS sv,
        te.cost_variance_cv AS cv,
        te.spi,
        te.cpi,
        te.cpi_1,
        te.spit,
        te.svt_numeric AS svt,
        -- P-factor
        te.p_factor AS p_factor,
        -- Data quality
        te.is_incomplete_record,
        te.is_duplicate_copy,
        te.duplicate_group_size,
        te.duplicate_rank,
        te.start_after_status,
        te.es_after_status,
        te.eact_before_status,
        te.sv_formula_ok,
        te.spi_formula_ok,
        te.cv_formula_ok,
        te.cpi_formula_ok,
        te.svt_match,
        pm.budget_at_completion AS bac_master,
        pm.project_name,
        -- Tie-breaking: prefer Tracking Period, then by status_date DESC, then by tracking_label
        ROW_NUMBER() OVER (
            PARTITION BY te.project_code
            ORDER BY
                CASE te.record_type
                    WHEN 'Tracking Period' THEN 1
                    WHEN 'Actual Schedule' THEN 2
                    WHEN 'Blank Label' THEN 3
                    ELSE 4
                END,
                te.status_date DESC NULLS LAST,
                te.tracking_label
        ) AS rn
    FROM clean.clean_tracking_evm te
    LEFT JOIN clean.clean_projects_master pm ON pm.project_code = te.project_code
    WHERE te.record_type IN ('Tracking Period', 'Actual Schedule', 'Blank Label')
)
SELECT
    project_code,
    project_name,
    bac_master,
    tracking_label,
    record_type,
    is_actual_schedule,
    is_blank_label,
    start_tracking_period,
    status_date,
    pv,
    ev,
    ac,
    earned_schedule_es,
    earned_schedule_es_numeric,
    es_parse_status,
    eac_pf_1,
    eac_pf_cpi,
    eac_pf_spi,
    eac_pf_scit,
    eac_pf_spit,
    eac_pf_08_cpi_02_spi,
    eac_pf_08_cpi_02_spit,
    eact_ed_pf_1,
    eact_ed_pf_spi,
    eact_ed_pf_spi_1,
    eact_es_pf_1,
    eact_es_pf_scit,
    eact_es_pf_spit,
    eact_pv_pf_1,
    eact_pv_pf_sci,
    eact_pv_pf_spi,
    sv,
    cv,
    spi,
    cpi,
    cpi_1,
    spit,
    svt,
    p_factor,
    -- Calculated metrics with NULLIF
    (ev / NULLIF(ac, 0)) AS cpi_calculated,
    (ev / NULLIF(pv, 0)) AS spi_calculated,
    (ev - ac) AS cv_calculated,
    (ev - pv) AS sv_calculated,
    -- Data quality
    is_incomplete_record,
    is_duplicate_copy,
    duplicate_group_size,
    start_after_status,
    es_after_status,
    eact_before_status,
    sv_formula_ok,
    spi_formula_ok,
    cv_formula_ok,
    cpi_formula_ok,
    svt_match,
    -- Quality flag
    CASE
        WHEN is_incomplete_record THEN 'incomplete'
        WHEN is_duplicate_copy THEN 'duplicate'
        WHEN start_after_status OR es_after_status OR eact_before_status THEN 'date_inconsistency'
        WHEN NOT sv_formula_ok OR NOT spi_formula_ok OR NOT cv_formula_ok OR NOT cpi_formula_ok THEN 'formula_mismatch'
        ELSE 'clean'
    END AS quality_flag
FROM ranked
WHERE rn = 1;

COMMENT ON VIEW analytics.vw_latest_project_status IS 'One row per project with EVM data (117 rows). Latest valid tracking-period record selected using status_date DESC with documented tie-breaking: Tracking Period > Actual Schedule > Blank Label. Historical snapshots preserved in vw_evm_performance.';
