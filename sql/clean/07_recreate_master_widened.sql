-- ============================================================
-- PHASE 7 REPAIR: widen six EVM performance metrics
-- NUMERIC(10,4) cannot hold values above 999,999.9999.
-- The six affected columns are widened to NUMERIC(18,4).
-- The master view's column types cannot be changed in place,
-- so the dependent views are dropped and recreated atomically.
-- RAW data is untouched; audit history is preserved.
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off

BEGIN;

-- Drop in dependency order. clean_resource_activity_assignments
-- depends only on clean_baseline_schedule, so it is unaffected.
DROP VIEW IF EXISTS clean.clean_tracking_evm;
DROP VIEW IF EXISTS clean.clean_risk_analysis;
DROP VIEW IF EXISTS clean.clean_resources;
DROP VIEW IF EXISTS clean.clean_projects_master;

-- Recreate the master with the widened metric columns.
\i sql/07_repair_projects_master_numeric.sql

-- Restore the dependent views from their existing definitions.
\i sql/06_clean_resources.sql
\i sql/05_clean_risk_analysis.sql
\i sql/04_clean_tracking_evm.sql

COMMIT;
