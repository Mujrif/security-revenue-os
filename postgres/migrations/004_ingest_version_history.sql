BEGIN;

SET ROLE security_app;

CREATE TABLE IF NOT EXISTS security.ingest_event_versions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    ingest_event_id UUID NOT NULL
        REFERENCES security.ingest_events(id) ON DELETE CASCADE,
    source_id UUID NOT NULL
        REFERENCES security.sources(id) ON DELETE CASCADE,
    external_id TEXT,
    payload_hash TEXT NOT NULL,
    raw_payload JSONB NOT NULL,
    captured_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (ingest_event_id, payload_hash)
);

CREATE INDEX IF NOT EXISTS ingest_event_versions_event_idx
ON security.ingest_event_versions(ingest_event_id, captured_at DESC);

CREATE INDEX IF NOT EXISTS ingest_event_versions_source_external_idx
ON security.ingest_event_versions(source_id, external_id, captured_at DESC);

CREATE OR REPLACE FUNCTION security.version_ingest_payload()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    v_new_hash TEXT;
    v_old_hash TEXT;
BEGIN
    v_new_hash := ENCODE(
        DIGEST(NEW.raw_payload::text, 'sha256'),
        'hex'
    );

    IF TG_OP = 'INSERT' THEN
        NEW.payload_hash := v_new_hash;
        RETURN NEW;
    END IF;

    v_old_hash := COALESCE(
        OLD.payload_hash,
        ENCODE(DIGEST(OLD.raw_payload::text, 'sha256'), 'hex')
    );

    NEW.payload_hash := v_new_hash;

    IF v_new_hash IS DISTINCT FROM v_old_hash THEN
        INSERT INTO security.ingest_event_versions (
            ingest_event_id,
            source_id,
            external_id,
            payload_hash,
            raw_payload,
            captured_at
        )
        VALUES (
            OLD.id,
            OLD.source_id,
            OLD.external_id,
            v_old_hash,
            OLD.raw_payload,
            NOW()
        )
        ON CONFLICT (ingest_event_id, payload_hash) DO NOTHING;

        NEW.processing_status := 'received';
        NEW.processed_at := NULL;
        NEW.error_message := NULL;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS ingest_payload_versioning
ON security.ingest_events;

CREATE TRIGGER ingest_payload_versioning
BEFORE INSERT OR UPDATE OF raw_payload
ON security.ingest_events
FOR EACH ROW
EXECUTE FUNCTION security.version_ingest_payload();

UPDATE security.ingest_events
SET payload_hash = ENCODE(
    DIGEST(raw_payload::text, 'sha256'),
    'hex'
)
WHERE payload_hash IS NULL
   OR payload_hash = '';

COMMIT;
