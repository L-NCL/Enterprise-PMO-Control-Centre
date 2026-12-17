-- ============================================================
-- PHASE 7 DEFECT REPAIR: SAFE NUMERIC PARSERS
-- These functions fix latent Phase 2 casts that failed on values
-- such as '-', 'N/A', '€743 676' and '201.312,14 €'.
-- They are IMMUTABLE and read-only.
-- ============================================================
\set ON_ERROR_STOP on

CREATE SCHEMA IF NOT EXISTS clean;

-- General-purpose safe numeric parser for metric columns.
-- Returns NULL for blank, dash, N/A and any text that is not a
-- plain signed decimal. Never invents a value.
CREATE OR REPLACE FUNCTION clean.parse_numeric(t text)
RETURNS numeric
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
    s text;
BEGIN
    IF t IS NULL THEN
        RETURN NULL;
    END IF;

    s := btrim(t);

    IF s = ''
       OR s = '-'
       OR upper(s) IN ('N/A', 'NA', 'N.A.', 'NONE', 'NULL') THEN
        RETURN NULL;
    END IF;

    IF s ~ '^[+-]?[0-9]+([.][0-9]+)?$' THEN
        RETURN s::numeric;
    END IF;

    RETURN NULL;
END;
$$;

COMMENT ON FUNCTION clean.parse_numeric(text) IS
    'Safe numeric cast for source metrics: blank, dash, N/A and malformed text become NULL; valid signed decimals are returned unchanged.';

-- Currency/number parser for BAC and actual cost.
-- Handles euro symbols, spaces as thousands separators, decimal
-- commas and decimal points. Ambiguous values are returned as NULL
-- with status 'ambiguous'; they are never guessed.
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

    IF t IS NULL THEN
        status := 'missing_blank';
        RETURN;
    END IF;

    s := btrim(replace(t, chr(160), ' '));

    IF s = '' THEN
        status := 'missing_blank';
        RETURN;
    END IF;

    IF s ~ '^[-–—]+$' THEN
        status := 'missing_dash';
        RETURN;
    END IF;

    IF upper(s) IN ('N/A', 'NA', 'N.A.', 'NONE', 'NULL') THEN
        status := 'missing_na';
        RETURN;
    END IF;

    -- Remove currency symbols, then all whitespace.
    s := replace(replace(replace(replace(s, '€', ''), '$', ''), '£', ''), '¥', '');
    s := regexp_replace(s, '\s+', '', 'g');

    IF s = '' THEN
        status := 'missing_blank';
        RETURN;
    END IF;

    IF s !~ '^[+-]?[0-9.,]+$' THEN
        status := 'unparseable';
        RETURN;
    END IF;

    IF left(s, 1) IN ('+', '-') THEN
        sign := left(s, 1);
        s := substr(s, 2);
    END IF;

    dot_count := length(s) - length(replace(s, '.', ''));
    comma_count := length(s) - length(replace(s, ',', ''));

    IF dot_count > 0 AND comma_count > 0 THEN
        -- The rightmost separator is the decimal separator.
        IF strpos(s, ',') > strpos(s, '.') THEN
            dec_sep := ',';
            thousands_sep := '.';
        ELSE
            dec_sep := '.';
            thousands_sep := ',';
        END IF;

        IF (length(s) - length(replace(s, dec_sep, ''))) <> 1 THEN
            status := 'unparseable';
            RETURN;
        END IF;

        s := replace(s, thousands_sep, '');
        s := replace(s, dec_sep, '.');

    ELSIF comma_count > 0 THEN
        IF s ~ '^[0-9]{1,3}(,[0-9]{3})+$' THEN
            s := replace(s, ',', '');
        ELSIF s ~ '^[0-9]+,[0-9]{1,2}$' THEN
            s := replace(s, ',', '.');
        ELSE
            status := 'unparseable';
            RETURN;
        END IF;

    ELSIF dot_count > 0 THEN
        IF s ~ '^[0-9]{1,3}([.][0-9]{3})+$' THEN
            -- Could be European thousands or a decimal number.
            status := 'ambiguous';
            RETURN;
        ELSIF dot_count > 1 THEN
            status := 'unparseable';
            RETURN;
        ELSE
            after_last_dot := split_part(s, '.', 2);
            IF NOT (length(after_last_dot) IN (1, 2) OR length(after_last_dot) >= 4) THEN
                status := 'ambiguous';
                RETURN;
            END IF;
        END IF;
    END IF;

    IF s !~ '^[0-9]+([.][0-9]+)?$' THEN
        status := 'unparseable';
        RETURN;
    END IF;

    value := (sign || s)::numeric;
    status := 'parsed';
END;
$$;

COMMENT ON FUNCTION clean.parse_currency(text) IS
    'Safe currency/number parser for BAC and cost: handles euro symbols, thousands spaces, decimal commas and points; blank/dash/N/A become NULL; ambiguous formats are flagged and never guessed.';
