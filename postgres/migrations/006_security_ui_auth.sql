BEGIN;

CREATE SCHEMA IF NOT EXISTS security_ui;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_roles WHERE rolname = 'security_ui_auth'
  ) THEN
    CREATE ROLE security_ui_auth NOLOGIN;
  END IF;
END
$$;

CREATE TABLE IF NOT EXISTS security_ui.users (
    id uuid PRIMARY KEY,
    email text NOT NULL UNIQUE,
    full_name text NOT NULL,
    role text NOT NULL
      CHECK (role IN ('admin','manager','analyst','viewer')),
    password_hash text NOT NULL,
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    last_login_at timestamptz
);

CREATE TABLE IF NOT EXISTS security_ui.sessions (
    id uuid PRIMARY KEY,
    user_id uuid NOT NULL
      REFERENCES security_ui.users(id) ON DELETE CASCADE,
    token_hash char(64) NOT NULL UNIQUE,
    created_at timestamptz NOT NULL DEFAULT now(),
    expires_at timestamptz NOT NULL,
    last_seen_at timestamptz NOT NULL DEFAULT now(),
    revoked_at timestamptz,
    user_agent text,
    ip_address inet
);

CREATE INDEX IF NOT EXISTS idx_security_ui_sessions_token
ON security_ui.sessions(token_hash);

CREATE INDEX IF NOT EXISTS idx_security_ui_sessions_user
ON security_ui.sessions(user_id);

CREATE TABLE IF NOT EXISTS security_ui.audit_log (
    id bigserial PRIMARY KEY,
    user_id uuid REFERENCES security_ui.users(id),
    event_type text NOT NULL,
    target_type text,
    target_id text,
    metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_at timestamptz NOT NULL DEFAULT now()
);

REVOKE ALL ON SCHEMA security_ui FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA security_ui FROM PUBLIC;

GRANT USAGE ON SCHEMA security_ui TO security_ui_auth;
GRANT SELECT, INSERT, UPDATE, DELETE
ON ALL TABLES IN SCHEMA security_ui TO security_ui_auth;
GRANT USAGE, SELECT
ON ALL SEQUENCES IN SCHEMA security_ui TO security_ui_auth;

COMMIT;
