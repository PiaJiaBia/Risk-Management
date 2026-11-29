-- Review draft. PostgreSQL 16+, UTF-8. Apply once to an empty target schema.
-- No database creation, extensions, credentials, market data or quality filters.
BEGIN;

CREATE SCHEMA market_data;
COMMENT ON SCHEMA market_data IS '0001: source-valued daily bars and immutable provenance';

CREATE TABLE market_data.instrument (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    exchange TEXT,
    asset_type TEXT,
    currency TEXT,
    display_name TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE market_data.instrument_source_code (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    instrument_id BIGINT NOT NULL REFERENCES market_data.instrument(id) ON DELETE RESTRICT,
    provider TEXT NOT NULL CHECK (btrim(provider) <> ''),
    source_code TEXT NOT NULL CHECK (btrim(source_code) <> ''),
    valid_from DATE,
    valid_to DATE,
    UNIQUE (provider, source_code),
    CHECK (valid_from IS NULL OR valid_to IS NULL OR valid_from <= valid_to)
);
CREATE INDEX source_code_instrument_idx ON market_data.instrument_source_code(instrument_id);

CREATE TABLE market_data.ingestion_run (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    started_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    finished_at TIMESTAMPTZ,
    status TEXT NOT NULL DEFAULT 'running'
        CHECK (status IN ('running', 'succeeded', 'partial', 'failed')),
    requested_scope JSONB NOT NULL CHECK (jsonb_typeof(requested_scope) = 'object'),
    error_summary TEXT,
    CHECK ((status = 'running' AND finished_at IS NULL)
        OR (status <> 'running' AND finished_at IS NOT NULL)),
    CHECK (finished_at IS NULL OR finished_at >= started_at)
);

CREATE TABLE market_data.market_response (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    run_id BIGINT NOT NULL REFERENCES market_data.ingestion_run(id) ON DELETE RESTRICT,
    request_ordinal INTEGER NOT NULL CHECK (request_ordinal > 0),
    endpoint TEXT NOT NULL CHECK (btrim(endpoint) <> ''),
    request_parameters JSONB NOT NULL CHECK (jsonb_typeof(request_parameters) = 'object'),
    started_at TIMESTAMPTZ NOT NULL,
    retrieved_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    http_status INTEGER CHECK (http_status BETWEEN 100 AND 599),
    provider_code TEXT,
    payload JSONB,
    error_message TEXT,
    response_hash TEXT NOT NULL,
    UNIQUE (run_id, request_ordinal),
    CHECK (retrieved_at >= started_at),
    CHECK (payload IS NOT NULL OR error_message IS NOT NULL)
);
COMMENT ON COLUMN market_data.market_response.payload IS
    'Business response only; never store authentication responses or headers. SQL NULL means no JSON body.';

CREATE TABLE market_data.daily_bar_version (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    instrument_id BIGINT NOT NULL REFERENCES market_data.instrument(id) ON DELETE RESTRICT,
    trade_date DATE NOT NULL,
    provider TEXT NOT NULL CHECK (btrim(provider) <> ''),
    source_endpoint TEXT NOT NULL CHECK (btrim(source_endpoint) <> ''),
    series_parameters JSONB NOT NULL CHECK (jsonb_typeof(series_parameters) = 'object'),
    source_units JSONB NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(source_units) = 'object'),
    series_hash TEXT NOT NULL,
    pre_close_raw NUMERIC,
    open_raw NUMERIC,
    high_raw NUMERIC,
    low_raw NUMERIC,
    close_raw NUMERIC,
    volume_raw NUMERIC,
    amt_raw NUMERIC,
    processing_version TEXT NOT NULL CHECK (btrim(processing_version) <> ''),
    content_hash TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    source_published_at TIMESTAMPTZ,
    CONSTRAINT daily_bar_version_dedup UNIQUE
        (instrument_id, trade_date, provider, source_endpoint, series_hash, processing_version, content_hash),
    CONSTRAINT daily_bar_version_identity UNIQUE (id, instrument_id, trade_date)
);
CREATE INDEX daily_bar_lookup_idx ON market_data.daily_bar_version(instrument_id, trade_date DESC);
COMMENT ON TABLE market_data.daily_bar_version IS
    'Source-unit numeric projection. No price-quality, missing-value repair or unit conversion rules.';
COMMENT ON COLUMN market_data.daily_bar_version.source_units IS
    'Only evidenced source units; an absent key means unknown, not the target normalized unit.';
COMMENT ON COLUMN market_data.daily_bar_version.source_published_at IS
    'Supplier availability evidence if known; never substitute retrieved_at.';

CREATE TABLE market_data.response_bar_link (
    response_id BIGINT NOT NULL REFERENCES market_data.market_response(id) ON DELETE RESTRICT,
    bar_version_id BIGINT NOT NULL REFERENCES market_data.daily_bar_version(id) ON DELETE RESTRICT,
    source_locator TEXT NOT NULL CHECK (btrim(source_locator) <> ''),
    PRIMARY KEY (response_id, bar_version_id, source_locator)
);
CREATE INDEX response_bar_version_idx ON market_data.response_bar_link(bar_version_id);

CREATE TABLE market_data.quality_issue (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    response_id BIGINT REFERENCES market_data.market_response(id) ON DELETE RESTRICT,
    bar_version_id BIGINT REFERENCES market_data.daily_bar_version(id) ON DELETE RESTRICT,
    issue_type TEXT NOT NULL CHECK (btrim(issue_type) <> ''),
    status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'resolved', 'dismissed')),
    details JSONB NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(details) = 'object'),
    recorded_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    CHECK (response_id IS NOT NULL OR bar_version_id IS NOT NULL)
);
CREATE INDEX quality_issue_response_idx ON market_data.quality_issue(response_id);
CREATE INDEX quality_issue_bar_idx ON market_data.quality_issue(bar_version_id);

CREATE TABLE market_data.dataset_snapshot (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    created_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    selection_policy JSONB NOT NULL CHECK (jsonb_typeof(selection_policy) = 'object'),
    scope JSONB NOT NULL CHECK (jsonb_typeof(scope) = 'object'),
    status TEXT NOT NULL DEFAULT 'building' CHECK (status IN ('building', 'sealed')),
    sealed_at TIMESTAMPTZ,
    notes TEXT,
    CHECK ((status = 'building' AND sealed_at IS NULL)
        OR (status = 'sealed' AND sealed_at IS NOT NULL))
);
COMMENT ON TABLE market_data.dataset_snapshot IS
    'Phase-one daily-bar snapshot only. Sealing is not a quality or completeness certification.';

CREATE TABLE market_data.snapshot_bar (
    snapshot_id BIGINT NOT NULL REFERENCES market_data.dataset_snapshot(id) ON DELETE RESTRICT,
    instrument_id BIGINT NOT NULL,
    trade_date DATE NOT NULL,
    bar_version_id BIGINT NOT NULL,
    PRIMARY KEY (snapshot_id, instrument_id, trade_date),
    FOREIGN KEY (bar_version_id, instrument_id, trade_date)
        REFERENCES market_data.daily_bar_version(id, instrument_id, trade_date) ON DELETE RESTRICT
);
CREATE INDEX snapshot_bar_version_idx ON market_data.snapshot_bar(bar_version_id, instrument_id, trade_date);

-- Calculate digests in PostgreSQL so callers cannot supply misleading hashes.
CREATE FUNCTION market_data.fill_response_hash() RETURNS TRIGGER
LANGUAGE plpgsql SET search_path = pg_catalog, market_data AS $$
BEGIN
    NEW.response_hash := encode(sha256(convert_to(jsonb_build_array(
        NEW.http_status, NEW.provider_code, NEW.payload, NEW.error_message
    )::text, 'UTF8')), 'hex');
    RETURN NEW;
END;
$$;
CREATE TRIGGER fill_response_hash BEFORE INSERT ON market_data.market_response
FOR EACH ROW EXECUTE FUNCTION market_data.fill_response_hash();

CREATE FUNCTION market_data.fill_bar_hashes() RETURNS TRIGGER
LANGUAGE plpgsql SET search_path = pg_catalog, market_data AS $$
BEGIN
    NEW.series_hash := encode(sha256(convert_to(NEW.series_parameters::text, 'UTF8')), 'hex');
    NEW.content_hash := encode(sha256(convert_to(jsonb_build_array(
        trim_scale(NEW.pre_close_raw)::text, trim_scale(NEW.open_raw)::text,
        trim_scale(NEW.high_raw)::text, trim_scale(NEW.low_raw)::text,
        trim_scale(NEW.close_raw)::text, trim_scale(NEW.volume_raw)::text,
        trim_scale(NEW.amt_raw)::text, NEW.source_units,
        trim_scale(extract(epoch FROM NEW.source_published_at))::text
    )::text, 'UTF8')), 'hex');
    RETURN NEW;
END;
$$;
CREATE TRIGGER fill_bar_hashes BEFORE INSERT ON market_data.daily_bar_version
FOR EACH ROW EXECUTE FUNCTION market_data.fill_bar_hashes();

CREATE FUNCTION market_data.reject_evidence_change() RETURNS TRIGGER
LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION USING ERRCODE = '55000',
        MESSAGE = format('%I is append-only; create a new record', TG_TABLE_NAME);
END;
$$;
CREATE TRIGGER response_immutable BEFORE UPDATE OR DELETE ON market_data.market_response
FOR EACH ROW EXECUTE FUNCTION market_data.reject_evidence_change();
CREATE TRIGGER bar_immutable BEFORE UPDATE OR DELETE ON market_data.daily_bar_version
FOR EACH ROW EXECUTE FUNCTION market_data.reject_evidence_change();
CREATE TRIGGER observation_immutable BEFORE UPDATE OR DELETE ON market_data.response_bar_link
FOR EACH ROW EXECUTE FUNCTION market_data.reject_evidence_change();

-- A new bar and at least one provenance link must commit together.
CREATE FUNCTION market_data.require_bar_observation() RETURNS TRIGGER
LANGUAGE plpgsql SET search_path = pg_catalog, market_data AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM market_data.response_bar_link WHERE bar_version_id = NEW.id) THEN
        RAISE EXCEPTION USING ERRCODE = '23514', MESSAGE = 'daily bar requires a source observation';
    END IF;
    RETURN NULL;
END;
$$;
CREATE CONSTRAINT TRIGGER bar_requires_observation
AFTER INSERT ON market_data.daily_bar_version DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION market_data.require_bar_observation();

CREATE FUNCTION market_data.guard_snapshot() RETURNS TRIGGER
LANGUAGE plpgsql SET search_path = pg_catalog, market_data AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.status <> 'building' OR NEW.sealed_at IS NOT NULL THEN
            RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'create a building snapshot, then seal it';
        END IF;
        RETURN NEW;
    END IF;
    IF OLD.status = 'sealed' THEN
        RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'sealed snapshot is immutable';
    END IF;
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    IF NEW.id IS DISTINCT FROM OLD.id OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
        RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'snapshot identity is immutable';
    END IF;
    IF NEW.status = 'sealed' THEN NEW.sealed_at := clock_timestamp(); END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER snapshot_state BEFORE INSERT OR UPDATE OR DELETE ON market_data.dataset_snapshot
FOR EACH ROW EXECUTE FUNCTION market_data.guard_snapshot();

CREATE FUNCTION market_data.guard_snapshot_member() RETURNS TRIGGER
LANGUAGE plpgsql SET search_path = pg_catalog, market_data AS $$
DECLARE
    target_id BIGINT;
    parent_status TEXT;
BEGIN
    IF TG_OP = 'UPDATE' AND NEW.snapshot_id IS DISTINCT FROM OLD.snapshot_id THEN
        RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'move membership using delete and insert';
    END IF;
    IF TG_OP = 'DELETE' THEN target_id := OLD.snapshot_id;
    ELSE target_id := NEW.snapshot_id; END IF;
    -- Serialize membership writes with the UPDATE that seals the parent.
    SELECT status INTO parent_status FROM market_data.dataset_snapshot WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE = '23503', MESSAGE = 'snapshot does not exist';
    END IF;
    IF parent_status <> 'building' THEN
        RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'sealed snapshot membership is immutable';
    END IF;
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER snapshot_membership BEFORE INSERT OR UPDATE OR DELETE ON market_data.snapshot_bar
FOR EACH ROW EXECUTE FUNCTION market_data.guard_snapshot_member();

-- TRUNCATE bypasses row triggers; disallow it on evidence and snapshots too.
CREATE TRIGGER response_no_truncate BEFORE TRUNCATE ON market_data.market_response
FOR EACH STATEMENT EXECUTE FUNCTION market_data.reject_evidence_change();
CREATE TRIGGER bar_no_truncate BEFORE TRUNCATE ON market_data.daily_bar_version
FOR EACH STATEMENT EXECUTE FUNCTION market_data.reject_evidence_change();
CREATE TRIGGER observation_no_truncate BEFORE TRUNCATE ON market_data.response_bar_link
FOR EACH STATEMENT EXECUTE FUNCTION market_data.reject_evidence_change();
CREATE TRIGGER snapshot_no_truncate BEFORE TRUNCATE ON market_data.dataset_snapshot
FOR EACH STATEMENT EXECUTE FUNCTION market_data.reject_evidence_change();
CREATE TRIGGER membership_no_truncate BEFORE TRUNCATE ON market_data.snapshot_bar
FOR EACH STATEMENT EXECUTE FUNCTION market_data.reject_evidence_change();

COMMIT;
