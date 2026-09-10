BEGIN;

-- 003_score_types_lifecycle_radar.sql
-- Security Revenue OS
-- Purpose:
--   1) Allow independent current scores for relevance and STM revenue fit.
--   2) Preserve score history safely.
--   3) Recover the physical-security relevance score from canonical evidence where SEC-004 overwrote it.
--   4) Expire stale opportunities without overriding human/commercial terminal states.
--   5) Publish a stable database view for the live Opportunity Radar/API.

SET ROLE security_app;

-- ---------------------------------------------------------------------------
-- 1. SCORE TYPES
-- ---------------------------------------------------------------------------

ALTER TABLE security.opportunity_scores
    ADD COLUMN IF NOT EXISTS score_type TEXT;

UPDATE security.opportunity_scores
SET score_type = CASE
    WHEN scoring_version LIKE 'physical-security%' THEN 'relevance'
    WHEN scoring_version LIKE 'stm-revenue-fit%' THEN 'revenue_fit'
    ELSE 'other'
END
WHERE score_type IS NULL;

ALTER TABLE security.opportunity_scores
    ALTER COLUMN score_type SET DEFAULT 'other';

ALTER TABLE security.opportunity_scores
    ALTER COLUMN score_type SET NOT NULL;

-- The original schema allowed only one current score of any kind.
DROP INDEX IF EXISTS security.opportunity_current_score_uidx;

-- We need one current score PER score type.
CREATE UNIQUE INDEX IF NOT EXISTS opportunity_current_score_type_uidx
ON security.opportunity_scores(opportunity_id, score_type)
WHERE is_current = TRUE;

CREATE INDEX IF NOT EXISTS opportunity_score_history_idx
ON security.opportunity_scores(opportunity_id, score_type, created_at DESC);

-- ---------------------------------------------------------------------------
-- 2. AUDIT-SAFE SCORE WRITER
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION security.record_opportunity_score(
    p_opportunity_id UUID,
    p_score_type TEXT,
    p_scoring_version TEXT,
    p_total_score NUMERIC,
    p_score_breakdown JSONB,
    p_calculated_by TEXT
)
RETURNS UUID
LANGUAGE plpgsql
AS $$
DECLARE
    v_current_id UUID;
    v_same BOOLEAN := FALSE;
    v_new_id UUID;
BEGIN
    IF p_score_type IS NULL OR BTRIM(p_score_type) = '' THEN
        RAISE EXCEPTION 'score_type is required';
    END IF;

    IF p_scoring_version IS NULL OR BTRIM(p_scoring_version) = '' THEN
        RAISE EXCEPTION 'scoring_version is required';
    END IF;

    IF p_total_score IS NOT NULL AND (p_total_score < 0 OR p_total_score > 100) THEN
        RAISE EXCEPTION 'total_score must be between 0 and 100';
    END IF;

    -- Serialize writers for this opportunity + score type.
    PERFORM pg_advisory_xact_lock(
        hashtext(p_opportunity_id::text),
        hashtext(p_score_type)
    );

    SELECT
        id,
        (
            scoring_version = p_scoring_version
            AND total_score IS NOT DISTINCT FROM p_total_score
            AND score_breakdown = COALESCE(p_score_breakdown, '{}'::jsonb)
            AND calculated_by = COALESCE(NULLIF(p_calculated_by, ''), 'system')
        )
    INTO v_current_id, v_same
    FROM security.opportunity_scores
    WHERE opportunity_id = p_opportunity_id
      AND score_type = p_score_type
      AND is_current = TRUE
    LIMIT 1
    FOR UPDATE;

    -- Idempotent no-op when nothing changed.
    IF v_current_id IS NOT NULL AND v_same THEN
        RETURN v_current_id;
    END IF;

    -- Archive prior current value before inserting the new one.
    IF v_current_id IS NOT NULL THEN
        UPDATE security.opportunity_scores
        SET is_current = FALSE
        WHERE id = v_current_id;
    END IF;

    INSERT INTO security.opportunity_scores (
        opportunity_id,
        score_type,
        scoring_version,
        total_score,
        score_breakdown,
        calculated_by,
        is_current
    )
    VALUES (
        p_opportunity_id,
        p_score_type,
        p_scoring_version,
        p_total_score,
        COALESCE(p_score_breakdown, '{}'::jsonb),
        COALESCE(NULLIF(p_calculated_by, ''), 'system'),
        TRUE
    )
    RETURNING id INTO v_new_id;

    RETURN v_new_id;
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. RECOVER CURRENT PHYSICAL-SECURITY RELEVANCE
-- ---------------------------------------------------------------------------
-- SEC-003 also stores the deterministic relevance result in opportunities.raw_summary.
-- Re-create a typed current relevance score only where one is currently missing.

INSERT INTO security.opportunity_scores (
    opportunity_id,
    score_type,
    scoring_version,
    total_score,
    score_breakdown,
    calculated_by,
    is_current
)
SELECT
    o.id,
    'relevance',
    COALESCE(NULLIF(o.raw_summary->>'scoring_version', ''), 'physical-security-v1.1'),
    (o.raw_summary->>'physical_security_score')::numeric,
    jsonb_strip_nulls(
        jsonb_build_object(
            'qualification_reason', o.raw_summary->>'qualification_reason',
            'recovered_from', 'security.opportunities.raw_summary',
            'recovery_migration', '003_score_types_lifecycle_radar'
        )
    ),
    'SEC-003-recovered',
    TRUE
FROM security.opportunities o
WHERE COALESCE(o.raw_summary->>'physical_security_score', '') ~ '^[0-9]+(\.[0-9]+)?$'
  AND NOT EXISTS (
      SELECT 1
      FROM security.opportunity_scores os
      WHERE os.opportunity_id = o.id
        AND os.score_type = 'relevance'
        AND os.is_current = TRUE
  );

-- ---------------------------------------------------------------------------
-- 4. LIFECYCLE: EXPIRE PASSED OPPORTUNITIES
-- ---------------------------------------------------------------------------

UPDATE security.opportunities
SET status = 'expired'
WHERE deadline_at IS NOT NULL
  AND deadline_at <= NOW()
  AND status NOT IN (
      'bid',
      'no_bid',
      'submitted',
      'won',
      'lost',
      'expired'
  );

-- ---------------------------------------------------------------------------
-- 5. LIVE OPPORTUNITY RADAR VIEW
-- ---------------------------------------------------------------------------

CREATE OR REPLACE VIEW security.opportunity_radar_v1 AS
SELECT
    o.id AS opportunity_id,
    o.external_id,
    o.title,
    org.name AS buyer_name,
    o.opportunity_type,
    o.status,
    o.published_at,
    o.deadline_at,
    o.estimated_value_min,
    o.estimated_value_max,
    o.currency,
    o.region,
    o.cpv_codes,
    o.source_url,

    rel.total_score AS relevance_score,
    rel.scoring_version AS relevance_version,

    fit.total_score AS fit_score,
    fit.scoring_version AS fit_version,
    CASE
        WHEN COALESCE(fit.score_breakdown->>'confidence_score', '') ~ '^[0-9]+(\.[0-9]+)?$'
            THEN (fit.score_breakdown->>'confidence_score')::numeric
        ELSE NULL
    END AS confidence_score,
    CASE
        WHEN COALESCE(fit.score_breakdown->>'evidence_coverage_percent', '') ~ '^[0-9]+(\.[0-9]+)?$'
            THEN (fit.score_breakdown->>'evidence_coverage_percent')::numeric
        ELSE NULL
    END AS evidence_coverage_percent,

    fit.score_breakdown->'dimensions'->'service'->>'matched_service_code'
        AS matched_service_code,
    fit.score_breakdown->'dimensions'->'service'->>'matched_service_name'
        AS matched_service_name,
    fit.score_breakdown->'dimensions'->'strategic'->>'matched_sector_code'
        AS matched_sector_code,
    fit.score_breakdown->'dimensions'->'strategic'->>'matched_sector_name'
        AS matched_sector_name,
    fit.score_breakdown->'gates'->>'eligibility_status'
        AS eligibility_status,

    decision.decision AS latest_decision,
    decision.decided_by AS latest_decided_by,
    decision.decided_at AS latest_decided_at,

    CASE
        WHEN o.status IN ('won','lost','submitted','bid','no_bid') THEN 'commercial'
        WHEN o.deadline_at IS NOT NULL AND o.deadline_at <= NOW() THEN 'expired'
        WHEN o.deadline_at IS NULL THEN 'open_deadline_unknown'
        ELSE 'open'
    END AS lifecycle_bucket,

    CASE
        WHEN o.deadline_at IS NULL THEN NULL
        ELSE ROUND(
            EXTRACT(EPOCH FROM (o.deadline_at - NOW())) / 3600.0,
            1
        )
    END AS hours_to_deadline,

    o.first_seen_at,
    o.last_seen_at,
    o.updated_at
FROM security.opportunities o
LEFT JOIN security.organisations org
  ON org.id = o.buyer_organisation_id
LEFT JOIN security.opportunity_scores rel
  ON rel.opportunity_id = o.id
 AND rel.score_type = 'relevance'
 AND rel.is_current = TRUE
LEFT JOIN security.opportunity_scores fit
  ON fit.opportunity_id = o.id
 AND fit.score_type = 'revenue_fit'
 AND fit.is_current = TRUE
LEFT JOIN LATERAL (
    SELECT
        d.decision,
        d.decided_by,
        d.decided_at
    FROM security.opportunity_decisions d
    WHERE d.opportunity_id = o.id
    ORDER BY d.decided_at DESC
    LIMIT 1
) decision ON TRUE;

COMMIT;
