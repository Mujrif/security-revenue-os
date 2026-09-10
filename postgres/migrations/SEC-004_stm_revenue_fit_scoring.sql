WITH cfg AS (
    SELECT
        cp.id AS capability_profile_id,
        cp.coverage,
        cp.commercial_preferences,
        sp.name AS scoring_profile_name,
        sp.weights,
        sp.thresholds
    FROM security.capability_profiles cp
    JOIN security.scoring_profiles sp
      ON sp.capability_profile_id = cp.id
     AND sp.active = TRUE
     AND sp.is_default = TRUE
    WHERE cp.organisation_name = 'STM Group (UK) Ltd'
      AND cp.active = TRUE
    ORDER BY cp.updated_at DESC, sp.updated_at DESC
    LIMIT 1
),
base AS (
    SELECT
        o.*,
        cfg.*,
        COALESCE(
            CASE
                WHEN COALESCE(o.raw_summary->>'physical_security_score','') ~ '^[0-9]+(\\.[0-9]+)?$'
                    THEN (o.raw_summary->>'physical_security_score')::numeric
                ELSE NULL
            END,
            (
                SELECT os.total_score
                FROM security.opportunity_scores os
                WHERE os.opportunity_id = o.id
                  AND os.scoring_version = 'physical-security-v1.1'
                ORDER BY os.created_at DESC
                LIMIT 1
            ),
            0
        )::numeric AS relevance_score,
        LOWER(COALESCE(o.title,'') || ' ' || COALESCE(o.description,'')) AS searchable_text
    FROM security.opportunities o
    CROSS JOIN cfg
),
service_match AS (
    SELECT
        b.id AS opportunity_id,
        sc.service_code,
        sc.service_name,
        sc.priority,
        EXISTS (
            SELECT 1
            FROM unnest(COALESCE(b.cpv_codes,ARRAY[]::text[])) cpv
            CROSS JOIN unnest(sc.cpv_prefixes) pref
            WHERE cpv LIKE pref || '%'
        ) AS cpv_match,
        EXISTS (
            SELECT 1
            FROM unnest(sc.positive_terms) term
            WHERE strpos(b.searchable_text,LOWER(term)) > 0
        ) AS keyword_match
    FROM base b
    JOIN security.service_capabilities sc
      ON sc.capability_profile_id = b.capability_profile_id
     AND sc.enabled = TRUE
),
best_service AS (
    SELECT DISTINCT ON (opportunity_id)
        opportunity_id, service_code, service_name, priority, cpv_match, keyword_match
    FROM service_match
    WHERE cpv_match OR keyword_match
    ORDER BY opportunity_id,(cpv_match::int + keyword_match::int) DESC,priority DESC
),
sector_detect AS (
    SELECT
        b.id AS opportunity_id,
        CASE
            WHEN b.searchable_text ~ '(nhs|healthcare|hospital|health board|medical)' THEN 'healthcare'
            WHEN b.searchable_text ~ '(rail|railway|station|transport|passenger|train|metro|underground|overground)' THEN 'transport'
            WHEN b.searchable_text ~ '(school|college|university|academy|education)' THEN 'education'
            WHEN b.searchable_text ~ '(council|local authority|government|ministry|public sector)' THEN 'public_sector'
            WHEN b.searchable_text ~ '(construction|building site|development site)' THEN 'construction'
            WHEN b.searchable_text ~ '(retail|shopping centre|shopping center|store|mall)' THEN 'retail'
            WHEN b.searchable_text ~ '(event|festival|stadium|arena|venue|entertainment|leisure)' THEN 'leisure'
            WHEN b.searchable_text ~ '(property|estate|facilities management|fm services|commercial building)' THEN 'property'
            ELSE NULL
        END AS sector_code
    FROM base b
),
enriched AS (
    SELECT
        b.*,
        bs.service_code AS matched_service_code,
        bs.service_name AS matched_service_name,
        bs.priority AS matched_service_priority,
        sp.sector_code AS matched_sector_code,
        sp.sector_name AS matched_sector_name,
        sp.affinity AS matched_sector_affinity,
        (b.weights->>'service_fit')::numeric AS w_service,
        (b.weights->>'geographic_fit')::numeric AS w_geo,
        (b.weights->>'commercial_fit')::numeric AS w_commercial,
        (b.weights->>'eligibility_compliance')::numeric AS w_eligibility,
        (b.weights->>'timing_mobilisation')::numeric AS w_timing,
        (b.weights->>'strategic_value')::numeric AS w_strategic,
        (b.weights->>'relationship_evidence')::numeric AS w_relationship,
        NULLIF(b.commercial_preferences->>'preferred_contract_value_min','')::numeric AS pref_value_min,
        NULLIF(b.commercial_preferences->>'preferred_contract_value_max','')::numeric AS pref_value_max
    FROM base b
    LEFT JOIN best_service bs ON bs.opportunity_id = b.id
    LEFT JOIN sector_detect sd ON sd.opportunity_id = b.id
    LEFT JOIN security.sector_preferences sp
      ON sp.capability_profile_id = b.capability_profile_id
     AND sp.sector_code = sd.sector_code
     AND sp.enabled = TRUE
),
scored AS (
    SELECT
        e.*,

        CASE
            WHEN e.matched_service_code IS NOT NULL
                THEN ROUND(e.w_service*(e.matched_service_priority::numeric/100.0),2)
            WHEN e.relevance_score >= 70
                THEN ROUND(e.w_service*0.32,2)
            ELSE 0
        END AS service_points,
        e.w_service AS service_known_weight,

        CASE
            WHEN COALESCE((e.coverage->>'national_coverage')::boolean,FALSE)
             AND NULLIF(e.region,'') IS NOT NULL THEN e.w_geo
            WHEN COALESCE((e.coverage->>'national_coverage')::boolean,FALSE)
                THEN ROUND(e.w_geo*0.67,2)
            ELSE 0
        END AS geo_points,
        CASE WHEN COALESCE((e.coverage->>'national_coverage')::boolean,FALSE) THEN e.w_geo ELSE 0 END AS geo_known_weight,

        CASE
            WHEN e.estimated_value_min IS NOT NULL AND e.pref_value_min IS NOT NULL THEN
                CASE
                    WHEN e.estimated_value_min >= e.pref_value_min
                     AND (e.pref_value_max IS NULL OR e.estimated_value_min <= e.pref_value_max)
                        THEN e.w_commercial
                    ELSE ROUND(e.w_commercial*0.25,2)
                END
            ELSE 0
        END AS commercial_points,
        CASE WHEN e.estimated_value_min IS NOT NULL AND e.pref_value_min IS NOT NULL THEN e.w_commercial ELSE 0 END AS commercial_known_weight,

        0::numeric AS eligibility_points,
        0::numeric AS eligibility_known_weight,

        CASE
            WHEN e.deadline_at IS NULL THEN 0
            WHEN e.deadline_at <= NOW() THEN 0
            WHEN e.deadline_at <= NOW()+INTERVAL '1 day' THEN ROUND(e.w_timing*0.20,2)
            WHEN e.deadline_at <= NOW()+INTERVAL '3 days' THEN ROUND(e.w_timing*0.40,2)
            WHEN e.deadline_at <= NOW()+INTERVAL '7 days' THEN ROUND(e.w_timing*0.60,2)
            WHEN e.deadline_at <= NOW()+INTERVAL '14 days' THEN ROUND(e.w_timing*0.80,2)
            ELSE e.w_timing
        END AS timing_points,
        CASE WHEN e.deadline_at IS NOT NULL THEN e.w_timing ELSE 0 END AS timing_known_weight,

        CASE
            WHEN e.matched_sector_affinity IS NOT NULL
                THEN ROUND(e.w_strategic*(e.matched_sector_affinity::numeric/100.0),2)
            ELSE 0
        END AS strategic_points,
        CASE WHEN e.matched_sector_affinity IS NOT NULL THEN e.w_strategic ELSE 0 END AS strategic_known_weight,

        0::numeric AS relationship_points,
        0::numeric AS relationship_known_weight

    FROM enriched e
),
final AS (
    SELECT
        s.*,
        (
          s.service_known_weight+s.geo_known_weight+s.commercial_known_weight+
          s.eligibility_known_weight+s.timing_known_weight+s.strategic_known_weight+
          s.relationship_known_weight
        ) AS known_weight,
        (
          s.service_points+s.geo_points+s.commercial_points+s.eligibility_points+
          s.timing_points+s.strategic_points+s.relationship_points
        ) AS earned_points
    FROM scored s
),
calc AS (
    SELECT
        f.*,
        CASE WHEN f.known_weight > 0
          THEN ROUND(100.0*f.earned_points/f.known_weight,1)
          ELSE 0 END AS provisional_fit_score,
        LEAST(
          100,
          35
          + CASE
              WHEN f.last_seen_at >= NOW()-INTERVAL '7 days' THEN 25
              WHEN f.last_seen_at >= NOW()-INTERVAL '30 days' THEN 18
              ELSE 8
            END
          + (CASE WHEN NULLIF(f.title,'') IS NOT NULL THEN 4 ELSE 0 END)
          + (CASE WHEN f.buyer_organisation_id IS NOT NULL THEN 4 ELSE 0 END)
          + (CASE WHEN f.deadline_at IS NOT NULL THEN 4 ELSE 0 END)
          + (CASE WHEN COALESCE(array_length(f.cpv_codes,1),0)>0 THEN 4 ELSE 0 END)
          + (CASE WHEN NULLIF(f.source_url,'') IS NOT NULL THEN 4 ELSE 0 END)
          + (CASE WHEN f.estimated_value_min IS NOT NULL THEN 5 ELSE 0 END)
        )::numeric AS confidence_score
    FROM final f
),
upsert AS (
    INSERT INTO security.opportunity_scores
      (opportunity_id,scoring_version,total_score,score_breakdown,calculated_by,is_current)
    SELECT
      c.id,
      'stm-revenue-fit-v1',
      c.provisional_fit_score,
      jsonb_build_object(
        'score_type','provisional_business_fit',
        'profile',c.scoring_profile_name,
        'relevance_score',c.relevance_score,
        'provisional_fit_score',c.provisional_fit_score,
        'confidence_score',c.confidence_score,
        'known_weight',c.known_weight,
        'evidence_coverage_percent',c.known_weight,
        'fit_is_provisional',(c.known_weight<100),
        'dimensions',jsonb_build_object(
          'service',jsonb_build_object(
            'points',c.service_points,'weight',c.w_service,'known_weight',c.service_known_weight,
            'matched_service_code',c.matched_service_code,'matched_service_name',c.matched_service_name,
            'reason',CASE
              WHEN c.matched_service_code IS NOT NULL THEN 'Matched verified STM capability'
              WHEN c.relevance_score>=70 THEN 'Security-relevant but exact STM capability unverified'
              ELSE 'No verified STM capability match' END
          ),
          'geography',jsonb_build_object(
            'points',c.geo_points,'weight',c.w_geo,'known_weight',c.geo_known_weight,
            'reason',CASE
              WHEN COALESCE((c.coverage->>'national_coverage')::boolean,FALSE) AND NULLIF(c.region,'') IS NOT NULL
                THEN 'STM national coverage + opportunity location evidence'
              WHEN COALESCE((c.coverage->>'national_coverage')::boolean,FALSE)
                THEN 'STM national coverage verified; opportunity location incomplete'
              ELSE 'Coverage not verified' END
          ),
          'commercial',jsonb_build_object(
            'points',c.commercial_points,'weight',c.w_commercial,'known_weight',c.commercial_known_weight,
            'reason',CASE
              WHEN c.estimated_value_min IS NULL THEN 'Opportunity value not published'
              WHEN c.pref_value_min IS NULL THEN 'STM preferred contract-value range not confirmed'
              ELSE 'Commercial preference assessed' END
          ),
          'eligibility',jsonb_build_object(
            'points',0,'weight',c.w_eligibility,'known_weight',0,
            'reason','Tender-specific mandatory requirements not yet extracted/verified'
          ),
          'timing',jsonb_build_object(
            'points',c.timing_points,'weight',c.w_timing,'known_weight',c.timing_known_weight,
            'reason',CASE
              WHEN c.deadline_at IS NULL THEN 'Tender deadline unavailable'
              WHEN c.deadline_at<=NOW() THEN 'Deadline passed'
              WHEN c.deadline_at<=NOW()+INTERVAL '1 day' THEN 'Critical: less than 24 hours'
              WHEN c.deadline_at<=NOW()+INTERVAL '3 days' THEN 'Very short bid window'
              WHEN c.deadline_at<=NOW()+INTERVAL '7 days' THEN 'Short bid window'
              WHEN c.deadline_at<=NOW()+INTERVAL '14 days' THEN 'Moderate bid window'
              ELSE 'Healthy bid window' END
          ),
          'strategic',jsonb_build_object(
            'points',c.strategic_points,'weight',c.w_strategic,'known_weight',c.strategic_known_weight,
            'matched_sector_code',c.matched_sector_code,'matched_sector_name',c.matched_sector_name,
            'reason',CASE WHEN c.matched_sector_name IS NOT NULL THEN 'Matched STM target sector' ELSE 'Target sector not established' END
          ),
          'relationship',jsonb_build_object(
            'points',0,'weight',c.w_relationship,'known_weight',0,
            'reason','Buyer relationship state not yet joined from CRM/intelligence'
          )
        ),
        'gates',jsonb_build_object(
          'eligibility_status','unknown',
          'human_bid_no_bid_required',true,
          'auto_promote_to_ghl',false
        )
      ),
      'SEC-004',
      TRUE
    FROM calc c
    ON CONFLICT (opportunity_id) WHERE is_current=TRUE
    DO UPDATE SET
      scoring_version=EXCLUDED.scoring_version,
      total_score=EXCLUDED.total_score,
      score_breakdown=EXCLUDED.score_breakdown,
      calculated_by=EXCLUDED.calculated_by,
      created_at=NOW()
    RETURNING opportunity_id
)
SELECT
  c.id AS opportunity_id,
  c.external_id AS ocid,
  c.title,
  c.relevance_score,
  c.provisional_fit_score,
  c.confidence_score,
  c.known_weight AS evidence_coverage_percent,
  c.matched_service_name,
  c.matched_sector_name,
  CASE
    WHEN c.provisional_fit_score >= (c.thresholds->>'strong_match')::numeric THEN 'strong_match'
    WHEN c.provisional_fit_score >= (c.thresholds->>'review')::numeric THEN 'review'
    ELSE 'low_fit_or_incomplete'
  END AS fit_band,
  'unknown' AS eligibility_status,
  FALSE AS auto_promote_to_ghl
FROM calc c
ORDER BY c.provisional_fit_score DESC,c.confidence_score DESC;
