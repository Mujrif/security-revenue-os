BEGIN;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

SET ROLE security_app;

CREATE SCHEMA IF NOT EXISTS security AUTHORIZATION security_app;
SET search_path TO security, public;

CREATE OR REPLACE FUNCTION security.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$;

CREATE TABLE security.sources (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name TEXT NOT NULL UNIQUE,
    source_type TEXT NOT NULL CHECK (
        source_type IN ('public_api','tender_portal','website','social','manual','other')
    ),
    base_url TEXT,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    last_cursor TEXT,
    last_success_at TIMESTAMPTZ,
    metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE security.ingest_events (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    source_id UUID NOT NULL REFERENCES security.sources(id) ON DELETE CASCADE,
    external_id TEXT,
    payload_hash TEXT,
    raw_payload JSONB NOT NULL,
    processing_status TEXT NOT NULL DEFAULT 'received'
        CHECK (processing_status IN ('received','processed','ignored','failed')),
    first_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    processed_at TIMESTAMPTZ,
    error_message TEXT,
    UNIQUE(source_id, external_id)
);

CREATE INDEX ingest_events_status_idx
ON security.ingest_events(processing_status);

CREATE TABLE security.organisations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name TEXT NOT NULL,
    normalized_name TEXT,
    organisation_type TEXT NOT NULL DEFAULT 'unknown'
        CHECK (
            organisation_type IN (
                'buyer','supplier','prime_contractor','subcontractor',
                'competitor','government','unknown'
            )
        ),
    company_number TEXT,
    website TEXT,
    domain TEXT,
    linkedin_url TEXT,
    email TEXT,
    phone TEXT,
    metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX organisations_company_number_uidx
ON security.organisations(company_number)
WHERE company_number IS NOT NULL;

CREATE UNIQUE INDEX organisations_domain_uidx
ON security.organisations(LOWER(domain))
WHERE domain IS NOT NULL;

CREATE INDEX organisations_name_idx
ON security.organisations(LOWER(name));

CREATE TABLE security.contacts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organisation_id UUID REFERENCES security.organisations(id) ON DELETE SET NULL,
    full_name TEXT NOT NULL,
    job_title TEXT,
    email TEXT,
    phone TEXT,
    linkedin_url TEXT,
    source_id UUID REFERENCES security.sources(id) ON DELETE SET NULL,
    provenance JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX contacts_email_uidx
ON security.contacts(LOWER(email))
WHERE email IS NOT NULL;

CREATE TABLE security.opportunities (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    external_id TEXT,
    title TEXT NOT NULL,
    normalized_title TEXT,
    description TEXT,
    opportunity_type TEXT NOT NULL DEFAULT 'tender'
        CHECK (
            opportunity_type IN (
                'tender','framework','subcontract','renewal',
                'rfq','rfi','market_engagement','other'
            )
        ),
    buyer_organisation_id UUID REFERENCES security.organisations(id) ON DELETE SET NULL,
    status TEXT NOT NULL DEFAULT 'discovered'
        CHECK (
            status IN (
                'discovered','qualified','review','bid','no_bid',
                'submitted','won','lost','expired'
            )
        ),
    published_at TIMESTAMPTZ,
    deadline_at TIMESTAMPTZ,
    estimated_value_min NUMERIC(16,2),
    estimated_value_max NUMERIC(16,2),
    currency CHAR(3) DEFAULT 'GBP',
    region TEXT,
    cpv_codes TEXT[],
    source_url TEXT,
    canonical_hash TEXT,
    raw_summary JSONB NOT NULL DEFAULT '{}'::jsonb,
    discovered_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    first_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX opportunities_hash_uidx
ON security.opportunities(canonical_hash)
WHERE canonical_hash IS NOT NULL;

CREATE INDEX opportunities_status_idx
ON security.opportunities(status);

CREATE INDEX opportunities_deadline_idx
ON security.opportunities(deadline_at);

CREATE INDEX opportunities_buyer_idx
ON security.opportunities(buyer_organisation_id);

CREATE TABLE security.opportunity_sources (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    opportunity_id UUID NOT NULL REFERENCES security.opportunities(id) ON DELETE CASCADE,
    source_id UUID NOT NULL REFERENCES security.sources(id) ON DELETE CASCADE,
    source_external_id TEXT,
    source_url TEXT,
    raw_payload JSONB NOT NULL DEFAULT '{}'::jsonb,
    first_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX opportunity_sources_external_uidx
ON security.opportunity_sources(source_id, source_external_id)
WHERE source_external_id IS NOT NULL;

CREATE TABLE security.opportunity_scores (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    opportunity_id UUID NOT NULL REFERENCES security.opportunities(id) ON DELETE CASCADE,
    scoring_version TEXT NOT NULL,
    total_score NUMERIC(5,2)
        CHECK (total_score IS NULL OR total_score BETWEEN 0 AND 100),
    score_breakdown JSONB NOT NULL DEFAULT '{}'::jsonb,
    calculated_by TEXT NOT NULL DEFAULT 'system',
    is_current BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX opportunity_current_score_uidx
ON security.opportunity_scores(opportunity_id)
WHERE is_current = TRUE;

CREATE TABLE security.opportunity_decisions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    opportunity_id UUID NOT NULL REFERENCES security.opportunities(id) ON DELETE CASCADE,
    decision TEXT NOT NULL CHECK (decision IN ('bid','no_bid','review','watch')),
    decided_by TEXT NOT NULL,
    reason TEXT,
    notes TEXT,
    decided_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE security.ghl_sync_state (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    entity_type TEXT NOT NULL,
    entity_id UUID NOT NULL,
    ghl_object_type TEXT NOT NULL,
    ghl_object_id TEXT,
    sync_status TEXT NOT NULL DEFAULT 'pending'
        CHECK (sync_status IN ('pending','synced','failed','ignored')),
    payload_hash TEXT,
    last_synced_at TIMESTAMPTZ,
    last_error TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE(entity_type, entity_id, ghl_object_type)
);

CREATE TABLE security.workflow_runs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    workflow_name TEXT NOT NULL,
    n8n_execution_id TEXT,
    status TEXT NOT NULL CHECK (status IN ('running','success','partial','failed')),
    started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    finished_at TIMESTAMPTZ,
    input_count INTEGER NOT NULL DEFAULT 0,
    output_count INTEGER NOT NULL DEFAULT 0,
    error_count INTEGER NOT NULL DEFAULT 0,
    metadata JSONB NOT NULL DEFAULT '{}'::jsonb
);

CREATE INDEX workflow_runs_execution_idx
ON security.workflow_runs(n8n_execution_id);

CREATE TABLE security.outbox_events (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    event_type TEXT NOT NULL,
    aggregate_type TEXT NOT NULL,
    aggregate_id UUID,
    payload JSONB NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending','processing','processed','failed')),
    attempts INTEGER NOT NULL DEFAULT 0,
    available_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    processed_at TIMESTAMPTZ,
    last_error TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX outbox_pending_idx
ON security.outbox_events(status, available_at);

CREATE TABLE security.dead_letter_queue (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    workflow_run_id UUID REFERENCES security.workflow_runs(id) ON DELETE SET NULL,
    source_type TEXT,
    reference_id TEXT,
    payload JSONB NOT NULL DEFAULT '{}'::jsonb,
    error_message TEXT NOT NULL,
    retry_count INTEGER NOT NULL DEFAULT 0,
    resolved BOOLEAN NOT NULL DEFAULT FALSE,
    resolved_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX dlq_unresolved_idx
ON security.dead_letter_queue(resolved, created_at);

CREATE TRIGGER sources_updated_at
BEFORE UPDATE ON security.sources
FOR EACH ROW EXECUTE FUNCTION security.set_updated_at();

CREATE TRIGGER organisations_updated_at
BEFORE UPDATE ON security.organisations
FOR EACH ROW EXECUTE FUNCTION security.set_updated_at();

CREATE TRIGGER contacts_updated_at
BEFORE UPDATE ON security.contacts
FOR EACH ROW EXECUTE FUNCTION security.set_updated_at();

CREATE TRIGGER opportunities_updated_at
BEFORE UPDATE ON security.opportunities
FOR EACH ROW EXECUTE FUNCTION security.set_updated_at();

CREATE TRIGGER ghl_sync_updated_at
BEFORE UPDATE ON security.ghl_sync_state
FOR EACH ROW EXECUTE FUNCTION security.set_updated_at();

INSERT INTO security.sources (name, source_type, base_url)
VALUES
(
    'UK Contracts Finder',
    'public_api',
    'https://www.contractsfinder.service.gov.uk'
),
(
    'UK Find a Tender',
    'public_api',
    'https://www.find-tender.service.gov.uk'
)
ON CONFLICT (name) DO NOTHING;

COMMIT;
