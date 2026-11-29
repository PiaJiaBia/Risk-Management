-- Synthetic structural tests only. Run after migration in a disposable database.
-- All fixture rows roll back; PostgreSQL identity sequences may still advance.
BEGIN;
CREATE TEMP TABLE fixture (name TEXT PRIMARY KEY, id BIGINT NOT NULL);

CREATE FUNCTION pg_temp.assert_true(ok BOOLEAN, label TEXT) RETURNS VOID
LANGUAGE plpgsql AS $$
BEGIN
    IF ok IS NOT TRUE THEN RAISE EXCEPTION 'assertion failed: %', label; END IF;
END;
$$;
CREATE FUNCTION pg_temp.expect_error(statement TEXT, expected_state TEXT) RETURNS VOID
LANGUAGE plpgsql AS $$
BEGIN
    BEGIN
        EXECUTE statement;
    EXCEPTION WHEN OTHERS THEN
        IF SQLSTATE = expected_state THEN RETURN; END IF;
        RAISE;
    END;
    RAISE EXCEPTION 'expected SQLSTATE %, but statement succeeded: %', expected_state, statement;
END;
$$;

SELECT pg_temp.assert_true((SELECT count(*) = 9 FROM information_schema.tables
    WHERE table_schema = 'market_data' AND table_type = 'BASE TABLE'), 'exactly nine tables');

DO $$
DECLARE
    stock BIGINT;
    run BIGINT;
    response BIGINT;
    bar BIGINT;
    snapshot BIGINT;
BEGIN
    INSERT INTO market_data.instrument(exchange, asset_type, currency, display_name)
        VALUES ('TEST', 'stock', 'CNY', 'Synthetic fixture') RETURNING id INTO stock;
    INSERT INTO fixture VALUES ('instrument', stock);
    INSERT INTO market_data.instrument_source_code(instrument_id, provider, source_code)
        VALUES (stock, 'fixture', 'TEST.EX');
    INSERT INTO market_data.ingestion_run(requested_scope) VALUES ('{"synthetic":true}') RETURNING id INTO run;
    INSERT INTO fixture VALUES ('run', run);
    INSERT INTO market_data.market_response(run_id, request_ordinal, endpoint,
        request_parameters, started_at, http_status, provider_code, payload)
        VALUES (run, 1, '/fixture', '{}', clock_timestamp(), 200, '0',
        '{"rows":[{"close":1.123456789012345678901234567890}]}') RETURNING id INTO response;
    INSERT INTO fixture VALUES ('response', response);
    INSERT INTO market_data.daily_bar_version(instrument_id, trade_date, provider, source_endpoint,
        series_parameters, pre_close_raw, open_raw, high_raw, low_raw, close_raw,
        volume_raw, amt_raw, processing_version)
        VALUES (stock, '2026-01-02', 'fixture', '/fixture', '{"CPS":"0","Interval":"D"}',
        NULL, 1, 2, 0, 1.123456789012345678901234567890, NULL, -2, 'fixture-v1') RETURNING id INTO bar;
    INSERT INTO fixture VALUES ('bar', bar);
    INSERT INTO market_data.response_bar_link VALUES (response, bar, 'rows[0]');
    INSERT INTO market_data.dataset_snapshot(selection_policy, scope)
        VALUES ('{"mode":"research"}', '{"data_types":["daily_bar"]}') RETURNING id INTO snapshot;
    INSERT INTO fixture VALUES ('snapshot', snapshot);
    INSERT INTO market_data.snapshot_bar VALUES (snapshot, stock, '2026-01-02', bar);
END;
$$;

SET CONSTRAINTS ALL IMMEDIATE;
SET CONSTRAINTS ALL DEFERRED;

SELECT pg_temp.assert_true((SELECT close_raw = 1.123456789012345678901234567890
    AND volume_raw IS NULL AND amt_raw = -2 FROM market_data.daily_bar_version
    WHERE id = (SELECT id FROM fixture WHERE name = 'bar')), 'exact decimal, null and unfiltered source values');
SELECT pg_temp.assert_true((SELECT payload->'rows'->0->>'close' = '1.123456789012345678901234567890'
    FROM market_data.market_response WHERE id = (SELECT id FROM fixture WHERE name = 'response')), 'JSON decimal preserved');
SELECT pg_temp.assert_true((SELECT length(series_hash) = 64 AND length(content_hash) = 64
    FROM market_data.daily_bar_version WHERE id = (SELECT id FROM fixture WHERE name = 'bar')), 'database-generated hashes');

-- Equivalent numeric scales deduplicate, while a new response adds an observation.
DO $$
DECLARE
    inserted_count INTEGER;
    response BIGINT;
BEGIN
    INSERT INTO market_data.daily_bar_version(instrument_id, trade_date, provider, source_endpoint,
        series_parameters, pre_close_raw, open_raw, high_raw, low_raw, close_raw,
        volume_raw, amt_raw, processing_version)
    SELECT instrument_id, trade_date, provider, source_endpoint, series_parameters,
        pre_close_raw, 1.00, 2.000, 0.0, close_raw, volume_raw, -2.00, processing_version
        FROM market_data.daily_bar_version WHERE id = (SELECT id FROM fixture WHERE name = 'bar')
        ON CONFLICT ON CONSTRAINT daily_bar_version_dedup DO NOTHING;
    GET DIAGNOSTICS inserted_count = ROW_COUNT;
    PERFORM pg_temp.assert_true(inserted_count = 0, 'same content deduplicated');
    INSERT INTO market_data.market_response(run_id, request_ordinal, endpoint,
        request_parameters, started_at, http_status, provider_code, payload)
    SELECT run_id, 2, endpoint, request_parameters, clock_timestamp(), http_status, provider_code, payload
        FROM market_data.market_response WHERE id = (SELECT id FROM fixture WHERE name = 'response')
        RETURNING id INTO response;
    INSERT INTO fixture VALUES ('response2', response);
    INSERT INTO market_data.response_bar_link VALUES (response, (SELECT id FROM fixture WHERE name = 'bar'), 'rows[0]');
END;
$$;
SELECT pg_temp.assert_true((SELECT count(*) = 2 FROM market_data.response_bar_link
    WHERE bar_version_id = (SELECT id FROM fixture WHERE name = 'bar')), 'two observations share one version');

-- Corrections, alternative series semantics and parser versions coexist.
DO $$
DECLARE
    revised BIGINT;
BEGIN
    INSERT INTO market_data.daily_bar_version(instrument_id, trade_date, provider, source_endpoint,
        series_parameters, close_raw, processing_version)
    SELECT instrument_id, trade_date, provider, source_endpoint, series_parameters, 1.5, processing_version
        FROM market_data.daily_bar_version WHERE id = (SELECT id FROM fixture WHERE name = 'bar')
        RETURNING id INTO revised;
    INSERT INTO fixture VALUES ('revised', revised);
    INSERT INTO market_data.response_bar_link VALUES ((SELECT id FROM fixture WHERE name = 'response2'), revised, 'revised[0]');
    WITH alternatives AS (
        INSERT INTO market_data.daily_bar_version(instrument_id, trade_date, provider, source_endpoint,
            series_parameters, close_raw, processing_version)
        SELECT instrument_id, trade_date, provider, source_endpoint, '{"CPS":"1","Interval":"D"}',
            close_raw, processing_version FROM market_data.daily_bar_version WHERE id = revised
        UNION ALL
        SELECT instrument_id, trade_date, provider, source_endpoint, series_parameters,
            close_raw, 'fixture-v2' FROM market_data.daily_bar_version WHERE id = revised
        RETURNING id
    ) INSERT INTO market_data.response_bar_link
        SELECT (SELECT id FROM fixture WHERE name = 'response2'), id, 'derived[0]' FROM alternatives;
END;
$$;
SET CONSTRAINTS ALL IMMEDIATE;
SET CONSTRAINTS ALL DEFERRED;
SELECT pg_temp.assert_true((SELECT count(*) = 4 FROM market_data.daily_bar_version
    WHERE instrument_id = (SELECT id FROM fixture WHERE name = 'instrument')), 'four distinct fact versions');

SELECT pg_temp.expect_error($sql$
    INSERT INTO market_data.snapshot_bar SELECT id, (SELECT id FROM fixture WHERE name = 'instrument'),
        '2026-01-02', (SELECT id FROM fixture WHERE name = 'revised') FROM fixture WHERE name = 'snapshot'
$sql$, '23505');
SELECT pg_temp.expect_error($sql$
    INSERT INTO market_data.snapshot_bar SELECT id, (SELECT id FROM fixture WHERE name = 'instrument'),
        '2026-01-03', (SELECT id FROM fixture WHERE name = 'bar') FROM fixture WHERE name = 'snapshot'
$sql$, '23503');
SELECT pg_temp.expect_error($sql$
    INSERT INTO market_data.instrument_source_code(instrument_id, provider, source_code)
        VALUES (-1, 'fixture', 'MISSING.EX')
$sql$, '23503');
SELECT pg_temp.expect_error($sql$
    DELETE FROM market_data.instrument WHERE id = (SELECT id FROM fixture WHERE name = 'instrument')
-- PostgreSQL 19 reports RESTRICT separately from missing foreign keys.
$sql$, CASE WHEN current_setting('server_version_num')::integer >= 190000
    THEN '23001' ELSE '23503' END);
SELECT pg_temp.expect_error($sql$
    DO $body$
    BEGIN
        INSERT INTO market_data.daily_bar_version(instrument_id, trade_date, provider, source_endpoint,
            series_parameters, processing_version)
            VALUES ((SELECT id FROM fixture WHERE name = 'instrument'), '2026-01-03',
                'fixture', '/fixture', '{}', 'orphan');
        SET CONSTRAINTS ALL IMMEDIATE;
    END;
    $body$;
$sql$, '23514');

SELECT pg_temp.expect_error($sql$
    UPDATE market_data.daily_bar_version SET close_raw = 99 WHERE id = (SELECT id FROM fixture WHERE name = 'bar')
$sql$, '55000');
SELECT pg_temp.expect_error($sql$
    DELETE FROM market_data.daily_bar_version WHERE id = (SELECT id FROM fixture WHERE name = 'bar')
$sql$, '55000');
SELECT pg_temp.expect_error($sql$
    UPDATE market_data.market_response SET payload = '{}' WHERE id = (SELECT id FROM fixture WHERE name = 'response')
$sql$, '55000');
SELECT pg_temp.expect_error($sql$
    DELETE FROM market_data.response_bar_link WHERE bar_version_id = (SELECT id FROM fixture WHERE name = 'bar')
$sql$, '55000');

UPDATE market_data.dataset_snapshot SET status = 'sealed' WHERE id = (SELECT id FROM fixture WHERE name = 'snapshot');
SELECT pg_temp.assert_true((SELECT sealed_at IS NOT NULL FROM market_data.dataset_snapshot
    WHERE id = (SELECT id FROM fixture WHERE name = 'snapshot')), 'seal timestamp recorded');
SELECT pg_temp.expect_error($sql$
    UPDATE market_data.snapshot_bar SET bar_version_id = (SELECT id FROM fixture WHERE name = 'revised')
        WHERE snapshot_id = (SELECT id FROM fixture WHERE name = 'snapshot')
$sql$, '55000');
SELECT pg_temp.expect_error($sql$
    DELETE FROM market_data.snapshot_bar WHERE snapshot_id = (SELECT id FROM fixture WHERE name = 'snapshot')
$sql$, '55000');
SELECT pg_temp.expect_error($sql$
    INSERT INTO market_data.snapshot_bar SELECT id, (SELECT id FROM fixture WHERE name = 'instrument'),
        '2026-01-02', (SELECT id FROM fixture WHERE name = 'revised') FROM fixture WHERE name = 'snapshot'
$sql$, '55000');
SELECT pg_temp.expect_error($sql$
    UPDATE market_data.dataset_snapshot SET status = 'building', sealed_at = NULL
        WHERE id = (SELECT id FROM fixture WHERE name = 'snapshot')
$sql$, '55000');
SELECT pg_temp.expect_error($sql$
    DELETE FROM market_data.dataset_snapshot WHERE id = (SELECT id FROM fixture WHERE name = 'snapshot')
$sql$, '55000');
SELECT pg_temp.expect_error($sql$
    INSERT INTO market_data.dataset_snapshot(selection_policy, scope, status, sealed_at)
        VALUES ('{}', '{}', 'sealed', clock_timestamp())
$sql$, '55000');
SELECT pg_temp.expect_error($sql$ TRUNCATE market_data.snapshot_bar $sql$, '55000');
SELECT pg_temp.assert_true((SELECT bar_version_id = (SELECT id FROM fixture WHERE name = 'bar')
    FROM market_data.snapshot_bar WHERE snapshot_id = (SELECT id FROM fixture WHERE name = 'snapshot')), 'snapshot retains original version');

-- Issue records track unfinished work, not a fabricated quality pass.
INSERT INTO market_data.quality_issue(bar_version_id, issue_type, details)
    VALUES ((SELECT id FROM fixture WHERE name = 'bar'), 'unknown_unit', '{"field":"volume_raw"}');
SELECT pg_temp.assert_true((SELECT status = 'open' FROM market_data.quality_issue
    WHERE bar_version_id = (SELECT id FROM fixture WHERE name = 'bar')), 'issue defaults to open');
SELECT pg_temp.expect_error($sql$
    INSERT INTO market_data.quality_issue(issue_type) VALUES ('unattached')
$sql$, '23514');
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
