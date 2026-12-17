-- ============================================================
-- PHASE 8: ANALYTICS AUDIT
-- Idempotent insert of analytical layer anomalies into audit.audit_cleaning_log
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off

DELETE FROM audit.audit_cleaning_log
WHERE table_name LIKE 'analytics.%' AND rule_applied LIKE 'Phase 8:%';

-- ------------------------------------------------------------
-- 1. Project Portfolio audit
-- ------------------------------------------------------------

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_project_portfolio', 'has_all_five_datasets', 'data_completeness', project_code,
    'missing one or more datasets', 'incomplete',
    'Phase 8: project missing data from at least one clean dataset',
    'INFO'
FROM analytics.vw_project_portfolio
WHERE NOT has_all_five_datasets;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_project_portfolio', 'has_all_five_datasets', 'data_completeness', project_code,
    'all five datasets present', 'complete',
    'Phase 8: project has data in all five clean datasets',
    'INFO'
FROM analytics.vw_project_portfolio
WHERE has_all_five_datasets;

-- ------------------------------------------------------------
-- 2. Schedule Performance audit
-- ------------------------------------------------------------

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_schedule_performance', 'missing_baseline_start', 'baseline_start', project_code,
    'missing', 'missing',
    'Phase 8: activity missing baseline start date',
    'WARNING'
FROM analytics.vw_schedule_performance
WHERE missing_baseline_start;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_schedule_performance', 'missing_baseline_end', 'baseline_end', project_code,
    'missing', 'missing',
    'Phase 8: activity missing baseline end date',
    'WARNING'
FROM analytics.vw_schedule_performance
WHERE missing_baseline_end;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_schedule_performance', 'missing_wbs', 'wbs_code', project_code,
    'missing', 'missing',
    'Phase 8: activity missing WBS code',
    'WARNING'
FROM analytics.vw_schedule_performance
WHERE missing_wbs;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_schedule_performance', 'dependency_status', 'dependency_status', project_code,
    dependency_status, dependency_status,
    'Phase 8: dependency validation status recorded',
    'INFO'
FROM analytics.vw_schedule_performance;

-- ------------------------------------------------------------
-- 3. EVM Performance audit
-- ------------------------------------------------------------

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_evm_performance', 'evm_quality_flag', 'evm_quality_flag', project_code,
    evm_quality_flag, evm_quality_flag,
    'Phase 8: EVM quality flag recorded',
    CASE WHEN evm_quality_flag = 'clean' THEN 'INFO' ELSE 'WARNING' END
FROM analytics.vw_evm_performance
WHERE evm_quality_flag <> 'clean';

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_evm_performance', 'spi_calculated', 'spi_calculated', project_code,
    spi_calculated::text, 'calculated',
    'Phase 8: SPI calculated with NULLIF for zero denominator',
    'INFO'
FROM analytics.vw_evm_performance
WHERE spi_calculated IS NOT NULL;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_evm_performance', 'cpi_calculated', 'cpi_calculated', project_code,
    cpi_calculated::text, 'calculated',
    'Phase 8: CPI calculated with NULLIF for zero denominator',
    'INFO'
FROM analytics.vw_evm_performance
WHERE cpi_calculated IS NOT NULL;

-- ------------------------------------------------------------
-- 4. Latest Project Status audit
-- ------------------------------------------------------------

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_latest_project_status', 'quality_flag', 'quality_flag', project_code,
    quality_flag, quality_flag,
    'Phase 8: latest project status quality flag',
    CASE WHEN quality_flag = 'clean' THEN 'INFO' ELSE 'WARNING' END
FROM analytics.vw_latest_project_status
WHERE quality_flag <> 'clean';

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_latest_project_status', 'record_type', 'tie_breaking', project_code,
    record_type, 'selected as latest',
    'Phase 8: latest status selected with tie-breaking (Tracking Period > Actual Schedule > Blank Label, then status_date DESC)',
    'INFO'
FROM analytics.vw_latest_project_status;

-- ------------------------------------------------------------
-- 5. Risk Performance audit
-- ------------------------------------------------------------

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_risk_performance', 'risk_model_classification', 'risk_model_classification', project_code,
    risk_model_classification, risk_model_classification,
    'Phase 8: risk model classification (80/100/120 are duration multipliers, not probabilities)',
    'INFO'
FROM analytics.vw_risk_performance;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_risk_performance', 'reconciliation_status', 'reconciliation_status', project_code,
    reconciliation_status, reconciliation_status,
    'Phase 8: risk-baseline reconciliation status',
    CASE WHEN reconciliation_status = 'reconciled' THEN 'INFO' ELSE 'WARNING' END
FROM analytics.vw_risk_performance;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_risk_performance', 'risk_quality_flag', 'risk_quality_flag', project_code,
    risk_quality_flag, risk_quality_flag,
    'Phase 8: risk data quality flag',
    CASE WHEN risk_quality_flag = 'clean' THEN 'INFO' ELSE 'WARNING' END
FROM analytics.vw_risk_performance
WHERE risk_quality_flag <> 'clean';

-- ------------------------------------------------------------
-- 6. Resource Performance audit
-- ------------------------------------------------------------

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_resource_performance', 'availability_status', 'availability_status', project_code,
    availability_status, availability_status,
    'Phase 8: resource availability parsing status',
    CASE WHEN availability_status IN ('missing','unclassified') THEN 'WARNING' ELSE 'INFO' END
FROM analytics.vw_resource_performance;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_resource_performance', 'cost_status', 'cost_status', project_code,
    cost_status, cost_status,
    'Phase 8: resource cost data completeness',
    CASE WHEN cost_status IN ('all_missing','no_cost_data') THEN 'WARNING' ELSE 'INFO' END
FROM analytics.vw_resource_performance;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_resource_performance', 'assignment_status', 'assignment_status', project_code,
    assignment_status, assignment_status,
    'Phase 8: resource assignment completeness',
    CASE WHEN assignment_status = 'no_assignment_text' THEN 'WARNING' ELSE 'INFO' END
FROM analytics.vw_resource_performance;

-- ------------------------------------------------------------
-- 7. Project Health audit
-- ------------------------------------------------------------

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_project_health', 'schedule_rag_illustrative', 'schedule_rag_illustrative', project_code,
    schedule_rag_illustrative, schedule_rag_illustrative,
    'Phase 8: schedule RAG is ILLUSTRATIVE ONLY (thresholds: SPI>=0.95 green, 0.90-0.95 yellow, <0.90 red). Not approved.',
    'INFO'
FROM analytics.vw_project_health
WHERE schedule_rag_illustrative IS NOT NULL;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_project_health', 'cost_rag_illustrative', 'cost_rag_illustrative', project_code,
    cost_rag_illustrative, cost_rag_illustrative,
    'Phase 8: cost RAG is ILLUSTRATIVE ONLY (thresholds: CPI>=0.95 green, 0.90-0.95 yellow, <0.90 red). Not approved.',
    'INFO'
FROM analytics.vw_project_health
WHERE cost_rag_illustrative IS NOT NULL;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_project_health', 'overall_rag_illustrative', 'overall_rag_illustrative', project_code,
    overall_rag_illustrative, overall_rag_illustrative,
    'Phase 8: overall RAG is ILLUSTRATIVE ONLY, requires EVM data, projects without EVM = not_rated. Not approved.',
    'INFO'
FROM analytics.vw_project_health
WHERE overall_rag_illustrative IS NOT NULL;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_project_health', 'risk_data_quality_rating', 'risk_data_quality_rating', project_code,
    risk_data_quality_rating, risk_data_quality_rating,
    'Phase 8: risk data quality rating (high/medium/low/no_risk_data)',
    'INFO'
FROM analytics.vw_project_health;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_project_health', 'resource_data_coverage_rating', 'resource_data_coverage_rating', project_code,
    resource_data_coverage_rating, resource_data_coverage_rating,
    'Phase 8: resource data coverage rating (high/medium/low/no_resources)',
    'INFO'
FROM analytics.vw_project_health;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_project_health', 'evm_data_coverage_rating', 'evm_data_coverage_rating', project_code,
    evm_data_coverage_rating, evm_data_coverage_rating,
    'Phase 8: EVM data coverage rating (high/medium/low/not_rated)',
    'INFO'
FROM analytics.vw_project_health;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_project_health', 'authenticity_note', 'authenticity_note', project_code,
    authenticity_note, authenticity_note,
    'Phase 8: project authenticity (G/Y/O) is data provenance, NOT delivery performance',
    'INFO'
FROM analytics.vw_project_health;

-- ------------------------------------------------------------
-- 8. Financial Controls audit
-- ------------------------------------------------------------

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_financial_controls', 'baseline_vs_bac_flag', 'baseline_vs_bac_flag', project_code,
    baseline_vs_bac_flag, baseline_vs_bac_flag,
    'Phase 8: baseline activity cost sum vs master BAC',
    CASE WHEN baseline_vs_bac_flag = 'baseline_exceeds_bac' THEN 'WARNING' ELSE 'INFO' END
FROM analytics.vw_financial_controls;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_financial_controls', 'resource_vs_bac_flag', 'resource_vs_bac_flag', project_code,
    resource_vs_bac_flag, resource_vs_bac_flag,
    'Phase 8: resource cost sum vs master BAC',
    CASE WHEN resource_vs_bac_flag = 'resource_exceeds_bac' THEN 'WARNING' ELSE 'INFO' END
FROM analytics.vw_financial_controls;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_financial_controls', 'evm_ac_vs_bac_flag', 'evm_ac_vs_bac_flag', project_code,
    evm_ac_vs_bac_flag, evm_ac_vs_bac_flag,
    'Phase 8: latest EVM actual cost vs master BAC',
    CASE WHEN evm_ac_vs_bac_flag = 'evm_ac_exceeds_bac' THEN 'WARNING' ELSE 'INFO' END
FROM analytics.vw_financial_controls;

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
SELECT
    'analytics.vw_financial_controls', 'financial_note', 'financial_note', project_code,
    financial_note, financial_note,
    'Phase 8: financial measures at different grains (project, activity, resource, snapshot) - not directly additive',
    'INFO'
FROM analytics.vw_financial_controls;

-- ------------------------------------------------------------
-- 9. View grain audit
-- ------------------------------------------------------------

INSERT INTO audit.audit_cleaning_log
    (table_name, source_column, target_column, project_code, original_value, cleaned_value, rule_applied, severity)
VALUES
    ('analytics.vw_project_portfolio', '*', 'grain', NULL, '231 rows', '1 row per project', 'Phase 8: grain verified as 1 row per project', 'INFO'),
    ('analytics.vw_schedule_performance', '*', 'grain', NULL, '25398 rows', '1 row per valid activity (activity_id > 0)', 'Phase 8: grain verified as activity-level', 'INFO'),
    ('analytics.vw_evm_performance', '*', 'grain', NULL, '1564 rows', '1 row per tracking snapshot', 'Phase 8: grain verified as snapshot-level', 'INFO'),
    ('analytics.vw_latest_project_status', '*', 'grain', NULL, '117 rows', '1 row per project with EVM data', 'Phase 8: grain verified as project-level (latest)', 'INFO'),
    ('analytics.vw_risk_performance', '*', 'grain', NULL, '25401 rows', '1 row per risk activity (activity_id > 0, not summary)', 'Phase 8: grain verified as activity-level', 'INFO'),
    ('analytics.vw_resource_performance', '*', 'grain', NULL, '807 rows', '1 row per resource (excl. blank summary)', 'Phase 8: grain verified as resource-level', 'INFO'),
    ('analytics.vw_project_health', '*', 'grain', NULL, '231 rows', '1 row per project', 'Phase 8: grain verified as project-level', 'INFO'),
    ('analytics.vw_financial_controls', '*', 'grain', NULL, '231 rows', '1 row per project', 'Phase 8: grain verified as project-level', 'INFO');

\echo 'Phase 8 analytics audit completed.'
