STM REVENUE OS — UI v0.2

WHAT CHANGED
- Reframed from generic security dashboard to STM-specific Revenue OS.
- Premium STM-inspired dark UI with service-excellence accent treatment.
- Executive Command Centre built around decisions, funnel and management conversion.
- Opportunity Radar now separates live records from demo data.
- Opportunity Cockpit explains why a tender matched and what the system refuses to assume.
- Added Market Strategy, STM Capability Graph, Accreditation Evidence, Buyer 360 and Scoring Studio.
- Added explicit PostgreSQL -> n8n -> GHL execution model.
- Fit, confidence, eligibility and human promotion are intentionally separated.
- GHL is presented as the commercial execution layer, not the raw-data store.

HOW TO RUN
1. Extract the ZIP.
2. Double-click index.html.
or
3. Run: python -m http.server 8080
4. Open http://localhost:8080

RECOMMENDED DEMO FLOW (8-10 minutes)
1. Command Centre
2. Opportunity Radar
3. Open RA359859 Opportunity Cockpit
4. Explain relevance vs business fit vs confidence vs eligibility
5. Open STM Capability
6. Open Scoring Studio and adjust a weight
7. Promote to Pursuit
8. Show Revenue Pipeline / GHL handoff story

TRUTH / DEMO BOUNDARY
- RA359859, its buyer, CPV, deadline and current classifier result are grounded in the live backend work.
- Cyber Security Services 3 suppression is grounded in the live classifier test.
- STM capabilities/accreditations shown are derived from STM's public website.
- Values marked with * are illustrative demo KPIs/records and must not be presented as live production facts.

PRODUCTION DIRECTION
Next.js frontend -> API/PostgreSQL -> n8n orchestration -> GHL commercial execution.
