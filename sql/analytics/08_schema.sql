-- ============================================================
-- PHASE 8: SQL ANALYTICAL LAYER
-- Part 1: Schema creation
-- ============================================================
\set ON_ERROR_STOP on
\pset pager off

CREATE SCHEMA IF NOT EXISTS analytics;

COMMENT ON SCHEMA analytics IS 'Analytical layer for Enterprise PMO Control Centre. Built on top of clean.* views. Safe to rerun.';
