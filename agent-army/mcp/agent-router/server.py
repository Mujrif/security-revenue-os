import os
import hmac
import uuid
import asyncio
import hashlib
import time
from typing import Any

import httpx

from mcp.server import MCPServer
from mcp.server.transport_security import TransportSecuritySettings

from starlette.applications import Starlette
from starlette.middleware.base import BaseHTTPMiddleware
from starlette.requests import Request
from starlette.responses import JSONResponse
from starlette.routing import Mount, Route


INTELLIGENCE_URL = os.environ["INTELLIGENCE_URL"]
QUALIFICATION_URL = os.environ["QUALIFICATION_URL"]

INTELLIGENCE_API_KEY = os.environ["INTELLIGENCE_API_KEY"]
QUALIFICATION_API_KEY = os.environ["QUALIFICATION_API_KEY"]

PURSUIT_URL = os.environ["PURSUIT_URL"]
PURSUIT_API_KEY = os.environ["PURSUIT_API_KEY"]

REVENUE_OPS_URL = os.environ["REVENUE_OPS_URL"]
REVENUE_OPS_API_KEY = os.environ["REVENUE_OPS_API_KEY"]

GOVERNANCE_URL = os.environ["GOVERNANCE_URL"]
GOVERNANCE_API_KEY = os.environ["GOVERNANCE_API_KEY"]


ROUTER_TOKEN = os.environ["AGENT_ROUTER_TOKEN"]

WORKER_TIMEOUT = float(
    os.getenv("WORKER_TIMEOUT_SECONDS", "220")
)


CACHE_TTL = int(
    os.getenv("ROUTER_CACHE_TTL_SECONDS", "300")
)

_cache = {}
_inflight = {}
_cache_guard = asyncio.Lock()


def validate_opportunity_id(value: str) -> str:
    try:
        return str(uuid.UUID(value))
    except Exception as exc:
        raise ValueError(
            "opportunity_id must be a valid UUID"
        ) from exc


def clean_question(question: str | None) -> str:
    if not question:
        return ""

    question = question.strip()

    if len(question) > 2500:
        raise ValueError(
            "question exceeds 2500 characters"
        )

    return question


async def call_worker(
    *,
    worker: str,
    url: str,
    api_key: str,
    opportunity_id: str,
    prompt: str,
) -> dict[str, Any]:

    session_id = uuid.uuid4().hex

    payload = {
        "model": worker,
        "messages": [
            {
                "role": "user",
                "content": prompt,
            }
        ],
        "temperature": 0,
        "max_tokens": 2200,
    }

    headers = {
        "Authorization": f"Bearer {api_key}",
        "Content-Type": "application/json",
        "X-Hermes-Session-Key": (
            f"stm:router:{worker}:{session_id}"
        ),
    }

    timeout = httpx.Timeout(
        WORKER_TIMEOUT,
        connect=10.0,
    )

    async with httpx.AsyncClient(
        timeout=timeout
    ) as client:

        response = await client.post(
            url,
            json=payload,
            headers=headers,
        )

        response.raise_for_status()

        body = response.json()

    try:
        content = (
            body["choices"][0]
            ["message"]["content"]
        )
    except Exception as exc:
        raise RuntimeError(
            f"{worker} returned an unexpected API response"
        ) from exc

    return {
        "status": "completed",
        "worker": worker,
        "opportunity_id": opportunity_id,
        "response": content,
    }


async def call_worker_cached(
    *,
    worker: str,
    url: str,
    api_key: str,
    opportunity_id: str,
    prompt: str,
) -> dict[str, Any]:

    digest = hashlib.sha256(
        prompt.encode()
    ).hexdigest()

    key = (
        worker,
        opportunity_id,
        digest,
    )

    now = time.monotonic()
    router_request_id = uuid.uuid4().hex

    async with _cache_guard:

        cached = _cache.get(key)

        if cached:
            created, result = cached

            if now - created < CACHE_TTL:
                out = dict(result)
                out["router_request_id"] = router_request_id
                out["cache"] = "hit"
                return out

            _cache.pop(key, None)

        task = _inflight.get(key)

        if task is None:
            task = asyncio.create_task(
                call_worker(
                    worker=worker,
                    url=url,
                    api_key=api_key,
                    opportunity_id=opportunity_id,
                    prompt=prompt,
                )
            )
            _inflight[key] = task
            owner = True
        else:
            owner = False

    try:
        result = await task
    finally:
        if owner:
            async with _cache_guard:
                _inflight.pop(key, None)

    if owner:
        async with _cache_guard:
            _cache[key] = (
                time.monotonic(),
                result,
            )

    out = dict(result)
    out["router_request_id"] = router_request_id
    out["cache"] = (
        "miss" if owner else "coalesced"
    )

    return out


mcp = MCPServer(
    name="security-agent-router",
    title="Security Revenue OS Agent Router",
    description=(
        "Private orchestration layer exposing controlled "
        "business-level actions to the Commander."
    ),
    instructions=(
        "Use these tools to delegate specialist analysis. "
        "The router exposes no worker credentials and performs "
        "no CRM, database, workflow or external-system writes."
    ),
)


@mcp.tool()
async def investigate_opportunity(
    opportunity_id: str,
    question: str = "",
) -> dict:
    """
    Ask the Intelligence Agent to investigate an opportunity.

    Use for procurement-stage verification, buyer context,
    dates, source contradictions, evidence gaps, incumbent or
    procurement intelligence.

    This action is read-only.
    """

    opportunity_id = validate_opportunity_id(
        opportunity_id
    )

    question = clean_question(question)

    extra = ""

    if question:
        extra = f"""
ADDITIONAL COMMANDER QUESTION

{question}
"""

    prompt = f"""
You are the Security Revenue OS Intelligence Agent.

You have been invoked by Commander through the trusted
Agent Router.

OPPORTUNITY

{opportunity_id}

You MUST use your Security OS tools before answering.

Investigate:

1. actual procurement stage;
2. buyer and procurement context;
3. important dates and their real meanings;
4. source contradictions;
5. weak evidence;
6. missing evidence;
7. useful buyer history where available;
8. highest-value next research step.

If outside research is available and materially useful,
you may use it, but distinguish external verified facts
from Security OS facts.

Return:

VERIFIED POSITION

CONTRADICTIONS

UNKNOWN / MISSING

COMMERCIAL IMPLICATION

NEXT RESEARCH ACTION

Use the evidence labels:

SOURCE FACT
EXTERNAL VERIFIED FACT
INFERENCE
UNKNOWN
RECOMMENDATION

Never fabricate missing information.

Do not:
- send communications;
- alter CRM;
- modify Security OS;
- modify workflows;
- submit bids;
- make the final bid/no-bid decision.

{extra}
"""

    return await call_worker_cached(
        worker="intelligence",
        url=INTELLIGENCE_URL,
        api_key=INTELLIGENCE_API_KEY,
        opportunity_id=opportunity_id,
        prompt=prompt,
    )


@mcp.tool()
async def qualify_opportunity(
    opportunity_id: str,
    question: str = "",
) -> dict:
    """
    Ask the Qualification Agent to assess an opportunity
    against stored capability, scoring and eligibility evidence.

    This action is read-only.
    """

    opportunity_id = validate_opportunity_id(
        opportunity_id
    )

    question = clean_question(question)

    extra = ""

    if question:
        extra = f"""
ADDITIONAL COMMANDER QUESTION

{question}
"""

    prompt = f"""
You are the Security Revenue OS Qualification Agent.

You have been invoked by Commander through the trusted
Agent Router.

OPPORTUNITY

{opportunity_id}

You MUST use Security OS tools.

Retrieve and consider:

- opportunity dossier;
- current opportunity scores;
- capability profile;
- scoring profile.

Assess:

1. service capability fit;
2. eligibility / compliance evidence;
3. commercial fit;
4. geography;
5. sector fit;
6. mobilisation / timing;
7. relationship evidence;
8. evidence quality;
9. material qualification gaps.

Do not replace the deterministic Security Revenue OS
scores with a hidden score.

Do not invent company capability.

Return:

QUALIFICATION POSITION

STRONG FIT

RISKS / GAPS

EVIDENCE QUALITY

MATERIAL QUESTIONS

RECOMMENDATION

Recommendation may be only:

- INVESTIGATE
- MONITOR
- PREPARE FOR HUMAN REVIEW
- DEPRIORITISE

The final bid/no-bid decision belongs to a human.

Do not modify any system.

{extra}
"""

    return await call_worker_cached(
        worker="qualification",
        url=QUALIFICATION_URL,
        api_key=QUALIFICATION_API_KEY,
        opportunity_id=opportunity_id,
        prompt=prompt,
    )


@mcp.tool()
async def develop_pursuit_strategy(
    opportunity_id: str,
    question: str = "",
) -> dict:
    """Develop a read-only pursuit strategy."""

    opportunity_id = validate_opportunity_id(
        opportunity_id
    )

    question = clean_question(question)

    prompt = f"""
You are the Security Revenue OS Pursuit Agent.

Opportunity:
{opportunity_id}

Use Security OS tools.

Develop:
- buyer priorities
- likely evaluation logic
- differentiators
- win themes
- incumbent/competitor risks
- capability evidence needed
- clarification questions
- pursuit preparation priorities

Additional question:
{question}

Separate FACT, INFERENCE, EVIDENCE GAP,
and RECOMMENDATION.

Do not price, contact the buyer, modify systems,
submit a tender, or make final bid/no-bid decisions.
"""

    return await call_worker_cached(
        worker="pursuit",
        url=PURSUIT_URL,
        api_key=PURSUIT_API_KEY,
        opportunity_id=opportunity_id,
        prompt=prompt,
    )


@mcp.tool()
async def review_revenue_operations(
    opportunity_id: str,
    question: str = "",
) -> dict:
    """Review commercial operating readiness read-only."""

    opportunity_id = validate_opportunity_id(
        opportunity_id
    )

    question = clean_question(question)

    prompt = f"""
You are the Security Revenue OS Revenue Operations Agent.

Opportunity:
{opportunity_id}

Use Security OS tools.

Review:
- pipeline position
- commercial priority
- deadlines
- value information
- next actions
- CRM readiness
- missing commercial data
- management reporting needs

Additional question:
{question}

Return SYSTEM FACT, MISSING DATA, RISK,
and RECOMMENDED ACTION.

Do not write CRM, PostgreSQL, n8n, calendar,
messages, or make bid/no-bid decisions.
"""

    return await call_worker_cached(
        worker="revenue-ops",
        url=REVENUE_OPS_URL,
        api_key=REVENUE_OPS_API_KEY,
        opportunity_id=opportunity_id,
        prompt=prompt,
    )


@mcp.tool()
async def governance_review(
    opportunity_id: str,
    question: str = "",
) -> dict:
    """Review evidence, controls and approval requirements."""

    opportunity_id = validate_opportunity_id(
        opportunity_id
    )

    question = clean_question(question)

    prompt = f"""
You are the Security Revenue OS Governance Agent.

Opportunity:
{opportunity_id}

Use Security OS tools.

Review:
- evidence sufficiency
- eligibility uncertainty
- compliance gaps
- score/evidence contradictions
- approval requirements
- authority boundaries
- control risks
- auditability

Additional question:
{question}

Return:
GOVERNANCE POSITION
EVIDENCE GAPS
CONTROL RISKS
APPROVAL REQUIRED
RECOMMENDATION

Never approve your own action.
Never mutate any system.
Human authority remains mandatory.
"""

    return await call_worker_cached(
        worker="governance",
        url=GOVERNANCE_URL,
        api_key=GOVERNANCE_API_KEY,
        opportunity_id=opportunity_id,
        prompt=prompt,
    )


async def worker_health(
    url: str,
    api_key: str,
) -> bool:

    base = url.rsplit(
        "/v1/chat/completions",
        1
    )[0]

    target = (
        base + "/v1/models"
    )

    try:

        async with httpx.AsyncClient(
            timeout=5
        ) as client:

            r = await client.get(
                target,
                headers={
                    "Authorization":
                        f"Bearer {api_key}"
                },
            )

        return r.status_code == 200

    except Exception:
        return False


async def health(_: Request):

    intelligence = await worker_health(
        INTELLIGENCE_URL,
        INTELLIGENCE_API_KEY,
    )

    qualification = await worker_health(
        QUALIFICATION_URL,
        QUALIFICATION_API_KEY,
    )

    overall = (
        intelligence
        and qualification
    )

    return JSONResponse(
        {
            "status":
                "ok" if overall else "degraded",

            "intelligence": intelligence,
            "qualification": qualification,

            "mode": "read_only_router",
        },
        status_code=200 if overall else 503,
    )


class BearerMiddleware(
    BaseHTTPMiddleware
):

    async def dispatch(
        self,
        request: Request,
        call_next,
    ):

        if request.url.path == "/health":
            return await call_next(
                request
            )

        supplied = request.headers.get(
            "authorization",
            ""
        )

        expected = (
            f"Bearer {ROUTER_TOKEN}"
        )

        if not hmac.compare_digest(
            supplied,
            expected,
        ):
            return JSONResponse(
                {
                    "error":
                        "unauthorized"
                },
                status_code=401,
            )

        return await call_next(
            request
        )


transport_security = (
    TransportSecuritySettings(
        allowed_hosts=[
            "security-agent-router",
            "security-agent-router:*",
            "127.0.0.1",
            "127.0.0.1:*",
            "localhost",
            "localhost:*",
        ],
        allowed_origins=[],
    )
)


mcp_app = mcp.streamable_http_app(
    streamable_http_path="/",
    stateless_http=True,
    json_response=True,
    transport_security=transport_security,
)


async def lifespan(app):

    async with mcp.session_manager.run():
        yield


app = Starlette(
    routes=[
        Route(
            "/health",
            health,
        ),
        Mount(
            "/mcp",
            app=mcp_app,
        ),
    ],
    lifespan=lifespan,
)

app.add_middleware(
    BearerMiddleware
)
