export type Opportunity = {
  opportunity_id: string
  external_id: string | null
  title: string
  buyer_name: string | null
  opportunity_type: string | null
  status: string | null

  published_at: string | null
  deadline_at: string | null

  estimated_value_min: number | string | null
  estimated_value_max: number | string | null
  currency: string | null

  region: string | null
  source_url: string | null

  relevance_score: number | string | null
  fit_score: number | string | null
  confidence_score: number | string | null
  evidence_coverage_percent: number | string | null

  matched_service_name: string | null
  matched_sector_name: string | null

  eligibility_status: string | null
  latest_decision: string | null
  lifecycle_bucket: string | null
  hours_to_deadline: number | string | null

  updated_at: string | null
  agent_priority_band: string | null
  requires_agent_review: boolean
}

export type OpportunityListResponse = {
  items: Opportunity[]
  total: number
  page: number
  page_size: number
}
