BEGIN;

-- ============================================================
-- SECURITY REVENUE OS
-- Migration 003: Agent Read Model
--
-- Purpose:
--   Give AI/MCP services a curated READ-ONLY interface.
--
-- Security model:
--   security.*           = production source of truth
--   security_agent.*     = agent-facing read model
--   security_agent_ro    = NOLOGIN permission role
--   security_agent_mcp   = LOGIN runtime role
--
-- IMPORTANT:
--   Runtime role receives NO direct grants on security.*
-- ============================================================


-- ------------------------------------------------------------
-- 1. ROLES
-- ------------------------------------------------------------

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_roles
        WHERE rolname = 'security_agent_ro'
    ) THEN
        CREATE ROLE security_agent_ro
            NOLOGIN
            NOSUPERUSER
            NOCREATEDB
            NOCREATEROLE
            NOREPLICATION
            NOBYPASSRLS;
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_roles
        WHERE rolname = 'security_agent_mcp'
    ) THEN
        CREATE ROLE security_agent_mcp
            LOGIN
            NOSUPERUSER
            NOCREATEDB
            NOCREATEROLE
            NOREPLICATION
            NOBYPASSRLS;
    END IF;
END
$$;


GRANT security_agent_ro TO security_agent_mcp;

ALTER ROLE security_agent_mcp
    SET default_transaction_read_only = on;

ALTER ROLE security_agent_mcp
    SET statement_timeout = '8s';

ALTER ROLE security_agent_mcp
    SET lock_timeout = '2s';

ALTER ROLE security_agent_mcp
    SET idle_in_transaction_session_timeout = '15s';

ALTER ROLE security_agent_mcp
    SET search_path = security_agent, public;


-- ------------------------------------------------------------
-- 2. AGENT SCHEMA
-- ------------------------------------------------------------

CREATE SCHEMA IF NOT EXISTS security_agent
    AUTHORIZATION postgres;

REVOKE ALL ON SCHEMA security_agent FROM PUBLIC;

GRANT USAGE ON SCHEMA security_agent
    TO security_agent_ro;


-- ------------------------------------------------------------
-- 3. SYSTEM CONTEXT
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW security_agent.v_system_context AS
SELECT
    now() AS generated_at,

    current_database() AS database_name,

    (
        SELECT count(*)
        FROM security.ingest_events
    ) AS ingest_event_count,

    (
        SELECT count(*)
        FROM security.opportunities
    ) AS opportunity_count,

    (
        SELECT count(*)
        FROM security.organisations
    ) AS organisation_count,

    (
        SELECT count(*)
        FROM security.contacts
    ) AS contact_count,

    (
        SELECT count(*)
        FROM security.opportunity_scores
    ) AS score_count,

    (
        SELECT count(*)
        FROM security.opportunity_decisions
    ) AS decision_count,

    (
        SELECT count(*)
        FROM security.opportunity_radar_v1
        WHERE lifecycle_bucket IN (
            'open',
            'open_deadline_unknown'
        )
    ) AS currently_open_opportunities,

    (
        SELECT count(*)
        FROM security.opportunity_radar_v1
        WHERE lifecycle_bucket = 'expired'
    ) AS expired_opportunities,

    (
        SELECT jsonb_build_object(
            'id', sp.id,
            'name', sp.name,
            'active', sp.active,
            'is_default', sp.is_default,
            'weights', sp.weights,
            'thresholds', sp.thresholds,
            'rules', sp.rules
        )
        FROM security.scoring_profiles sp
        WHERE sp.active = true
        ORDER BY
            sp.is_default DESC,
            sp.updated_at DESC
        LIMIT 1
    ) AS active_scoring_profile;


-- ------------------------------------------------------------
-- 4. PRIORITY OPPORTUNITY RADAR
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW security_agent.v_priority_opportunities AS
SELECT
    r.*,

    CASE
        WHEN r.lifecycle_bucket = 'expired'
            THEN 'expired'

        WHEN r.latest_decision IS NOT NULL
            THEN 'human_decision_recorded'

        WHEN r.fit_score >= 85
            THEN 'strong_match'

        WHEN r.fit_score >= 65
            THEN 'review'

        WHEN r.relevance_score >= 85
            THEN 'high_relevance_low_fit'

        ELSE 'monitor'
    END AS agent_priority_band,

    CASE
        WHEN r.lifecycle_bucket NOT IN (
            'open',
            'open_deadline_unknown'
        )
            THEN false

        WHEN r.latest_decision IS NOT NULL
            THEN false

        WHEN COALESCE(r.fit_score, 0) >= 65
            THEN true

        WHEN COALESCE(r.relevance_score, 0) >= 85
            THEN true

        ELSE false
    END AS requires_agent_review

FROM security.opportunity_radar_v1 r;


-- ------------------------------------------------------------
-- 5. OPPORTUNITY DOSSIER
--
-- Uses JSON envelopes where the underlying operational tables
-- may evolve. This prevents the MCP contract from breaking
-- every time new evidence fields are added.
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW security_agent.v_opportunity_dossier AS
SELECT
    r.opportunity_id,

    r.external_id,

    r.title,

    r.buyer_name,

    r.lifecycle_bucket,

    r.relevance_score,

    r.fit_score,

    r.confidence_score,

    r.evidence_coverage_percent,

    r.eligibility_status,

    r.latest_decision,

    to_jsonb(r) AS radar,

    (
        SELECT COALESCE(
            jsonb_agg(
                to_jsonb(s)
                ORDER BY s.created_at DESC
            ),
            '[]'::jsonb
        )
        FROM security.opportunity_scores s
        WHERE s.opportunity_id = r.opportunity_id
    ) AS score_history,

    (
        SELECT COALESCE(
            jsonb_agg(
                to_jsonb(d)
                ORDER BY d.decided_at DESC
            ),
            '[]'::jsonb
        )
        FROM security.opportunity_decisions d
        WHERE d.opportunity_id = r.opportunity_id
    ) AS decision_history,

    (
        SELECT COALESCE(
            jsonb_agg(to_jsonb(os)),
            '[]'::jsonb
        )
        FROM security.opportunity_sources os
        WHERE
            (
                to_jsonb(os) ->> 'opportunity_id'
            ) = r.opportunity_id::text
    ) AS source_links,

    (
        SELECT to_jsonb(o)
        FROM security.opportunities o
        WHERE o.id = r.opportunity_id
        LIMIT 1
    ) AS opportunity_record,

    (
        SELECT to_jsonb(org)
        FROM security.opportunities o
        JOIN security.organisations org
          ON org.id = o.buyer_organisation_id
        WHERE o.id = r.opportunity_id
        LIMIT 1
    ) AS buyer_record

FROM security.opportunity_radar_v1 r;


-- ------------------------------------------------------------
-- 6. CURRENT/HISTORICAL OPPORTUNITY SCORES
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW security_agent.v_opportunity_scores AS
SELECT
    s.opportunity_id,
    s.score_type,
    s.total_score,
    s.scoring_version,
    s.is_current,
    s.created_at,
    to_jsonb(s) AS score_data
FROM security.opportunity_scores s;


-- ------------------------------------------------------------
-- 7. SCORING PROFILES
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW security_agent.v_scoring_profiles AS
SELECT
    sp.id,
    sp.capability_profile_id,
    sp.name,
    sp.active,
    sp.is_default,
    sp.weights,
    sp.thresholds,
    sp.rules,
    sp.created_by,
    sp.created_at,
    sp.updated_at
FROM security.scoring_profiles sp;


-- ------------------------------------------------------------
-- 8. CAPABILITY PROFILE
--
-- JSON relationship matching deliberately avoids coupling this
-- migration to every child-table column.
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW security_agent.v_capability_profiles AS
SELECT
    cp.id AS capability_profile_id,

    to_jsonb(cp) AS profile,

    (
        SELECT COALESCE(
            jsonb_agg(
                to_jsonb(sc)
            ),
            '[]'::jsonb
        )
        FROM security.service_capabilities sc
        WHERE
            (
                to_jsonb(sc) ->> 'capability_profile_id'
            ) = cp.id::text
    ) AS service_capabilities,

    (
        SELECT COALESCE(
            jsonb_agg(
                to_jsonb(cc)
            ),
            '[]'::jsonb
        )
        FROM security.compliance_capabilities cc
        WHERE
            (
                to_jsonb(cc) ->> 'capability_profile_id'
            ) = cp.id::text
    ) AS compliance_capabilities,

    (
        SELECT COALESCE(
            jsonb_agg(
                to_jsonb(sector)
            ),
            '[]'::jsonb
        )
        FROM security.sector_preferences sector
        WHERE
            (
                to_jsonb(sector) ->> 'capability_profile_id'
            ) = cp.id::text
    ) AS sector_preferences,

    (
        SELECT COALESCE(
            jsonb_agg(
                to_jsonb(sp)
            ),
            '[]'::jsonb
        )
        FROM security.scoring_profiles sp
        WHERE sp.capability_profile_id = cp.id
    ) AS scoring_profiles

FROM security.capability_profiles cp;


-- ------------------------------------------------------------
-- 9. BUYER HISTORY
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW security_agent.v_buyer_history AS
SELECT
    org.id AS organisation_id,

    org.name AS organisation_name,

    to_jsonb(org) AS organisation,

    count(o.id) AS opportunity_count,

    count(o.id) FILTER (
        WHERE r.lifecycle_bucket IN (
            'open',
            'open_deadline_unknown'
        )
    ) AS open_opportunity_count,

    count(o.id) FILTER (
        WHERE r.lifecycle_bucket = 'commercial'
    ) AS commercial_opportunity_count,

    max(r.last_seen_at) AS latest_opportunity_seen_at,

    COALESCE(
        jsonb_agg(
            to_jsonb(r)
            ORDER BY r.updated_at DESC
        ) FILTER (
            WHERE r.opportunity_id IS NOT NULL
        ),
        '[]'::jsonb
    ) AS opportunities

FROM security.organisations org

LEFT JOIN security.opportunities o
  ON o.buyer_organisation_id = org.id

LEFT JOIN security.opportunity_radar_v1 r
  ON r.opportunity_id = o.id

GROUP BY
    org.id,
    org.name,
    to_jsonb(org);


-- ------------------------------------------------------------
-- 10. PERMISSIONS
-- ------------------------------------------------------------

REVOKE ALL
ON ALL TABLES
IN SCHEMA security_agent
FROM PUBLIC;

GRANT SELECT
ON ALL TABLES
IN SCHEMA security_agent
TO security_agent_ro;


-- Explicitly ensure the runtime role has no direct access to
-- production tables.

REVOKE ALL
ON ALL TABLES
IN SCHEMA security
FROM security_agent_mcp;

REVOKE ALL
ON ALL TABLES
IN SCHEMA security
FROM security_agent_ro;


-- Database connection only.

GRANT CONNECT
ON DATABASE security_os
TO security_agent_mcp;


COMMIT;
