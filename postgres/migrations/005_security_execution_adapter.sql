DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_roles
    WHERE rolname = 'security_execution_api'
  ) THEN
    CREATE ROLE security_execution_api NOLOGIN;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_roles
    WHERE rolname = 'security_execution_service'
  ) THEN
    CREATE ROLE security_execution_service LOGIN INHERIT;
  END IF;
END
$$;

GRANT security_execution_api
TO security_execution_service;

GRANT CONNECT ON DATABASE security_os
TO security_execution_service;

GRANT USAGE ON SCHEMA security_action
TO security_execution_api;

GRANT SELECT
ON security_action.requests
TO security_execution_api;

GRANT SELECT
ON security_action.events
TO security_execution_api;

GRANT INSERT
ON security_action.events
TO security_execution_api;

GRANT UPDATE (
  status,
  execution_ref,
  last_error
)
ON security_action.requests
TO security_execution_api;

GRANT USAGE, SELECT
ON ALL SEQUENCES IN SCHEMA security_action
TO security_execution_api;

REVOKE INSERT, DELETE, TRUNCATE
ON security_action.requests
FROM security_execution_api;

REVOKE DELETE, TRUNCATE
ON security_action.events
FROM security_execution_api;

ALTER ROLE security_execution_service
SET search_path = security_action, public;
