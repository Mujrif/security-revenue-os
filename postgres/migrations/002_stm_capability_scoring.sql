BEGIN;

CREATE TABLE IF NOT EXISTS security.capability_profiles (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organisation_name TEXT NOT NULL,
    profile_name TEXT NOT NULL,
    profile_version TEXT NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    coverage JSONB NOT NULL DEFAULT '{}'::jsonb,
    commercial_preferences JSONB NOT NULL DEFAULT '{}'::jsonb,
    metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (organisation_name, profile_name, profile_version)
);

CREATE TABLE IF NOT EXISTS security.service_capabilities (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    capability_profile_id UUID NOT NULL REFERENCES security.capability_profiles(id) ON DELETE CASCADE,
    service_code TEXT NOT NULL,
    service_name TEXT NOT NULL,
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    priority SMALLINT NOT NULL DEFAULT 50 CHECK (priority BETWEEN 0 AND 100),
    positive_terms TEXT[] NOT NULL DEFAULT ARRAY[]::TEXT[],
    negative_terms TEXT[] NOT NULL DEFAULT ARRAY[]::TEXT[],
    cpv_prefixes TEXT[] NOT NULL DEFAULT ARRAY[]::TEXT[],
    verified_capabilities JSONB NOT NULL DEFAULT '[]'::jsonb,
    source_evidence JSONB NOT NULL DEFAULT '[]'::jsonb,
    metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (capability_profile_id, service_code)
);

CREATE TABLE IF NOT EXISTS security.sector_preferences (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    capability_profile_id UUID NOT NULL REFERENCES security.capability_profiles(id) ON DELETE CASCADE,
    sector_code TEXT NOT NULL,
    sector_name TEXT NOT NULL,
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    affinity SMALLINT NOT NULL DEFAULT 50 CHECK (affinity BETWEEN 0 AND 100),
    metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (capability_profile_id, sector_code)
);

CREATE TABLE IF NOT EXISTS security.compliance_capabilities (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    capability_profile_id UUID NOT NULL REFERENCES security.capability_profiles(id) ON DELETE CASCADE,
    compliance_code TEXT NOT NULL,
    compliance_name TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'unknown'
      CHECK (status IN ('verified','claimed','unknown','expired','not_applicable')),
    scope TEXT,
    valid_from DATE,
    valid_until DATE,
    evidence_url TEXT,
    last_verified_at TIMESTAMPTZ,
    metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (capability_profile_id, compliance_code)
);

CREATE TABLE IF NOT EXISTS security.scoring_profiles (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    capability_profile_id UUID NOT NULL REFERENCES security.capability_profiles(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    is_default BOOLEAN NOT NULL DEFAULT FALSE,
    weights JSONB NOT NULL,
    thresholds JSONB NOT NULL,
    rules JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_by TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (capability_profile_id, name)
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_scoring_profiles_one_default
ON security.scoring_profiles (capability_profile_id)
WHERE is_default = TRUE;

INSERT INTO security.capability_profiles
(organisation_name, profile_name, profile_version, coverage, commercial_preferences, metadata)
VALUES (
  'STM Group (UK) Ltd',
  'STM Group Core Capability Profile',
  'stm-website-v1',
  '{"country":"United Kingdom","national_coverage":true,"offices":["London","Manchester"],"control_room":"Manchester - 24 Hour Control Room"}',
  '{"preferred_contract_value_min":null,"preferred_contract_value_max":null,"target_margin":null,"mobilisation_capacity":"unknown","requires_client_confirmation":true}',
  '{"source":"stmsecurity.com","seeded_from_public_website":true}'
)
ON CONFLICT (organisation_name, profile_name, profile_version)
DO UPDATE SET coverage=EXCLUDED.coverage,
              commercial_preferences=EXCLUDED.commercial_preferences,
              metadata=security.capability_profiles.metadata || EXCLUDED.metadata,
              updated_at=NOW();

WITH p AS (
  SELECT id FROM security.capability_profiles
  WHERE organisation_name='STM Group (UK) Ltd'
    AND profile_name='STM Group Core Capability Profile'
    AND profile_version='stm-website-v1'
  LIMIT 1
)
INSERT INTO security.service_capabilities
(capability_profile_id,service_code,service_name,priority,positive_terms,cpv_prefixes,verified_capabilities,source_evidence)
SELECT p.id, x.code, x.name, x.priority, x.terms, x.cpvs, x.caps, x.sources
FROM p CROSS JOIN (
VALUES
('security_guarding','Security Guarding',100,
 ARRAY['security guarding','manned guarding','static guarding','security officers','security personnel','security patrol','patrolling','site security']::text[],
 ARRAY['7971']::text[],
 '["Professional trained/licensed security personnel","Static guarding","Patrolling","Protection of people and assets"]'::jsonb,
 '["https://www.stmsecurity.com/stm-services/security/","https://www.stmsecurity.com/about-stm/stm-people/"]'::jsonb),
('close_protection','Close Protection & Personal Guarding',75,
 ARRAY['close protection','personal guarding','bodyguard','body guarding','executive protection']::text[],
 ARRAY['7971']::text[],
 '["Close Protection","Personal/body guarding"]'::jsonb,
 '["https://www.stmsecurity.com/stm-services/security/"]'::jsonb),
('transport_security','Rail & Transport Security',100,
 ARRAY['rail security','railway security','transport security','station security','revenue protection','route crime','trespass','welfare','gateline','transport security officer','rsas','station search','depot search']::text[],
 ARRAY['7971','6371']::text[],
 '["Rail security","Suicide mitigation","Route crime reduction","Revenue protection","TSOs","RSAS teams","Station/customer security","Depot and station search"]'::jsonb,
 '["https://www.stmsecurity.com/stm-services/transport-services/","https://www.stmsecurity.com/about-stm/stm-people/"]'::jsonb),
('event_security','Events Safety, Security & Staffing',90,
 ARRAY['event security','event safety','stewarding','crowd management','crowd control','event staff','venue security']::text[],
 ARRAY['7971','7995']::text[],
 '["Event safety/security management","Security staffing","Customer-interface staffing"]'::jsonb,
 '["https://www.stmsecurity.com/stm-services/event-services/"]'::jsonb),
('cleaning','Cleaning',70,
 ARRAY['cleaning services','commercial cleaning','fleet cleaning','depot cleaning','station cleaning']::text[],
 ARRAY['9091']::text[],
 '["Cleaning services","Rail fleet/depot cleaning"]'::jsonb,
 '["https://www.stmsecurity.com/","https://www.stmsecurity.com/about-stm/stm-people/"]'::jsonb),
('customer_experience','Customer Experience & Frontline Staffing',80,
 ARRAY['customer service staff','customer experience','frontline staff','customer interface']::text[],
 ARRAY[]::text[],
 '["Customer service staffing","High-footfall public-facing teams","Transport customer experience"]'::jsonb,
 '["https://www.stmsecurity.com/","https://www.stmsecurity.com/stm-services/transport-services/"]'::jsonb)
) AS x(code,name,priority,terms,cpvs,caps,sources)
ON CONFLICT (capability_profile_id, service_code)
DO UPDATE SET service_name=EXCLUDED.service_name, priority=EXCLUDED.priority,
 positive_terms=EXCLUDED.positive_terms, cpv_prefixes=EXCLUDED.cpv_prefixes,
 verified_capabilities=EXCLUDED.verified_capabilities, source_evidence=EXCLUDED.source_evidence,
 updated_at=NOW();

WITH p AS (
  SELECT id FROM security.capability_profiles
  WHERE organisation_name='STM Group (UK) Ltd'
    AND profile_name='STM Group Core Capability Profile'
    AND profile_version='stm-website-v1'
  LIMIT 1
)
INSERT INTO security.sector_preferences
(capability_profile_id,sector_code,sector_name,affinity)
SELECT p.id,x.code,x.name,x.affinity FROM p CROSS JOIN (
VALUES
('public_sector','Central & Local Government',95),
('healthcare','Healthcare',95),
('transport','Rail & Transport',100),
('education','Education',90),
('leisure','Leisure & Entertainment',90),
('property','Property & Estates',90),
('retail','Retail',80),
('construction','Construction',85),
('business_industry','Business & Industry',85)
) x(code,name,affinity)
ON CONFLICT (capability_profile_id,sector_code)
DO UPDATE SET sector_name=EXCLUDED.sector_name, affinity=EXCLUDED.affinity, updated_at=NOW();

WITH p AS (
  SELECT id FROM security.capability_profiles
  WHERE organisation_name='STM Group (UK) Ltd'
    AND profile_name='STM Group Core Capability Profile'
    AND profile_version='stm-website-v1'
  LIMIT 1
)
INSERT INTO security.compliance_capabilities
(capability_profile_id,compliance_code,compliance_name,status,scope,evidence_url,last_verified_at)
SELECT p.id,x.code,x.name,'verified',x.scope,
'https://www.stmsecurity.com/about-stm/accreditations-membership/',NOW()
FROM p CROSS JOIN (
VALUES
('sia_acs','SIA Approved Contractor Scheme','Security Guarding Services'),
('nsi_gold','NSI Gold','Security Guarding / management systems'),
('iso_9001','ISO 9001','Quality Management'),
('iso_14001','ISO 14001','Environmental Management'),
('iso_45001','ISO 45001','Occupational Health & Safety'),
('rsas','Railway Safety Accreditation Scheme','Railway environment'),
('csas','Community Safety Accreditation Scheme','Community safety'),
('risqs','Railway Industry Supplier Qualification Scheme','Rail supply chain'),
('acs_pacesetters','ACS Pacesetters','Website states top 15% ACS'),
('bsia','British Security Industry Association','Security industry membership'),
('safecontractor','Alcumus SafeContractor','Supply-chain H&S/compliance'),
('acclaim','Acclaim Accreditation','Health & Safety'),
('fors','Fleet Operator Recognition Scheme','Fleet management')
) x(code,name,scope)
ON CONFLICT (capability_profile_id,compliance_code)
DO UPDATE SET status=EXCLUDED.status,scope=EXCLUDED.scope,evidence_url=EXCLUDED.evidence_url,
 last_verified_at=EXCLUDED.last_verified_at,updated_at=NOW();

WITH p AS (
  SELECT id FROM security.capability_profiles
  WHERE organisation_name='STM Group (UK) Ltd'
    AND profile_name='STM Group Core Capability Profile'
    AND profile_version='stm-website-v1'
  LIMIT 1
)
INSERT INTO security.scoring_profiles
(capability_profile_id,name,is_default,weights,thresholds,rules,created_by)
SELECT p.id,'STM Core Revenue Fit',TRUE,
'{"service_fit":25,"geographic_fit":15,"commercial_fit":15,"eligibility_compliance":20,"timing_mobilisation":10,"strategic_value":10,"relationship_evidence":5}',
'{"strong_match":85,"review":65,"ignore_below":65}',
'{"confidence_is_separate":true,"human_bid_no_bid_required":true,"auto_promote_to_ghl":false}',
'system-seed'
FROM p
ON CONFLICT (capability_profile_id,name)
DO UPDATE SET weights=EXCLUDED.weights,thresholds=EXCLUDED.thresholds,rules=EXCLUDED.rules,
 is_default=TRUE,updated_at=NOW();

COMMIT;

