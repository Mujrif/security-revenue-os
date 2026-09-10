CREATE SCHEMA IF NOT EXISTS security_action;
REVOKE ALL ON SCHEMA security_action FROM PUBLIC;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_roles
    WHERE rolname = 'security_action_api'
  ) THEN
    CREATE ROLE security_action_api NOLOGIN;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_roles
    WHERE rolname = 'security_action_service'
  ) THEN
    CREATE ROLE security_action_service LOGIN INHERIT;
  END IF;
END
$$;

GRANT security_action_api TO security_action_service;

CREATE TABLE IF NOT EXISTS security_action.requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),

  tenant_id text NOT NULL DEFAULT 'stm',
  opportunity_id uuid,

  action_type text NOT NULL CHECK (
    action_type IN (
      'crm_upsert_opportunity',
      'crm_create_contact',
      'crm_create_task',
      'calendar_create_deadline',
      'n8n_trigger_followup',
      'tender_draft_prepare',
      'report_generate',
      'buyer_contact_prepare'
    )
  ),

  payload jsonb NOT NULL CHECK (
    jsonb_typeof(payload) = 'object'
  ),

  rationale text,

  status text NOT NULL DEFAULT 'pending_governance'
    CHECK (
      status IN (
        'pending_governance',
        'governance_blocked',
        'pending_human',
        'human_approved',
        'rejected',
        'queued',
        'executed',
        'failed',
        'cancelled'
      )
    ),

  requested_by text NOT NULL,

  governance_recommendation text,
  governance_notes text,
  governance_reviewed_by text,
  governance_reviewed_at timestamptz,

  human_decision text,
  human_decided_by text,
  human_decided_at timestamptz,

  execution_ref text,
  last_error text,

  idempotency_key text NOT NULL,

  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),

  UNIQUE (tenant_id, idempotency_key)
);

CREATE TABLE IF NOT EXISTS security_action.events (
  id bigserial PRIMARY KEY,

  request_id uuid NOT NULL
    REFERENCES security_action.requests(id)
    ON DELETE RESTRICT,

  event_type text NOT NULL,
  actor text NOT NULL,

  details jsonb NOT NULL DEFAULT '{}'::jsonb,

  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_action_requests_status
  ON security_action.requests(status);

CREATE INDEX IF NOT EXISTS idx_action_requests_opportunity
  ON security_action.requests(opportunity_id);

CREATE INDEX IF NOT EXISTS idx_action_events_request
  ON security_action.events(request_id, created_at);

CREATE OR REPLACE FUNCTION security_action.touch_updated_at()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END
$$;

DROP TRIGGER IF EXISTS trg_action_touch
ON security_action.requests;

CREATE TRIGGER trg_action_touch
BEFORE UPDATE ON security_action.requests
FOR EACH ROW
EXECUTE FUNCTION security_action.touch_updated_at();

GRANT USAGE ON SCHEMA security_action
TO security_action_api;

GRANT SELECT, INSERT, UPDATE
ON security_action.requests
TO security_action_api;

GRANT SELECT, INSERT
ON security_action.events
TO security_action_api;

GRANT USAGE, SELECT
ON ALL SEQUENCES IN SCHEMA security_action
TO security_action_api;

REVOKE DELETE, TRUNCATE
ON security_action.requests,
   security_action.events
FROM security_action_api;

ALTER ROLE security_action_service
SET search_path = security_action, public;

GRANT CONNECT ON DATABASE security_os TO security_action_service;
