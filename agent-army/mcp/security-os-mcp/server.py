import os
import hmac
import uuid
from decimal import Decimal
from datetime import date, datetime
from typing import Any

import psycopg
from psycopg.rows import dict_row

from mcp.server import MCPServer
from mcp.server.transport_security import TransportSecuritySettings

from starlette.applications import Starlette
from starlette.middleware.base import BaseHTTPMiddleware
from starlette.requests import Request
from starlette.responses import JSONResponse
from starlette.routing import Mount, Route


DB_HOST = os.environ["SECURITY_DB_HOST"]
DB_PORT = int(os.getenv("SECURITY_DB_PORT", "5432"))
DB_NAME = os.environ["SECURITY_DB_NAME"]
DB_USER = os.environ["SECURITY_DB_USER"]
DB_PASSWORD = os.environ["SECURITY_DB_PASSWORD"]

MCP_API_TOKEN = os.environ["MCP_API_TOKEN"]


def connect():
    return psycopg.connect(
        host=DB_HOST,
        port=DB_PORT,
        dbname=DB_NAME,
        user=DB_USER,
        password=DB_PASSWORD,
        connect_timeout=5,
        autocommit=True,
        row_factory=dict_row,
        options=(
            "-c default_transaction_read_only=on "
            "-c statement_timeout=8000 "
            "-c lock_timeout=2000"
        ),
    )


def jsonable(value: Any) -> Any:
    if isinstance(value, dict):
        return {str(k): jsonable(v) for k, v in value.items()}

    if isinstance(value, (list, tuple)):
        return [jsonable(v) for v in value]

    if isinstance(value, Decimal):
        return float(value)

    if isinstance(value, (datetime, date)):
        return value.isoformat()

    if isinstance(value, uuid.UUID):
        return str(value)

    return value


def one(query: str, params=None):
    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(query, params or ())
            row = cur.fetchone()
            return jsonable(row) if row else None


def many(query: str, params=None):
    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(query, params or ())
            return jsonable(cur.fetchall())


mcp = MCPServer(
    name="security-os",
    title="Security Revenue OS",
    description=(
        "Read-only commercial intelligence interface for the "
        "Security Revenue OS."
    ),
    instructions=(
        "Use these tools only to retrieve authoritative Security Revenue OS "
        "data. The server is read-only. Do not infer missing database facts."
    ),
)


@mcp.tool()
def get_system_context() -> dict:
    """Return current Security Revenue OS counts and active scoring context."""
    result = one("""
        SELECT *
        FROM security_agent.v_system_context
        LIMIT 1
    """)

    return result or {}


@mcp.tool()
def get_priority_opportunities(
    limit: int = 20,
    review_only: bool = False,
    include_expired: bool = False,
) -> list[dict]:
    """
    Return prioritised opportunities from the canonical opportunity radar.

    review_only:
        Only return opportunities currently requiring agent review.

    include_expired:
        Include expired opportunities in the result.
    """

    limit = max(1, min(int(limit), 100))

    clauses = []
    params = []

    if review_only:
        clauses.append("requires_agent_review = true")

    if not include_expired:
        clauses.append("lifecycle_bucket <> 'expired'")

    where = ""
    if clauses:
        where = "WHERE " + " AND ".join(clauses)

    query = f"""
        SELECT *
        FROM security_agent.v_priority_opportunities
        {where}
        ORDER BY
            requires_agent_review DESC,
            fit_score DESC NULLS LAST,
            relevance_score DESC NULLS LAST,
            deadline_at ASC NULLS LAST
        LIMIT %s
    """

    params.append(limit)

    return many(query, params)


@mcp.tool()
def get_opportunity_dossier(opportunity_id: str) -> dict:
    """
    Return the full read-only dossier for one opportunity.

    opportunity_id must be the Security Revenue OS UUID.
    """

    oid = uuid.UUID(opportunity_id)

    result = one("""
        SELECT *
        FROM security_agent.v_opportunity_dossier
        WHERE opportunity_id = %s
        LIMIT 1
    """, (oid,))

    return result or {
        "found": False,
        "opportunity_id": opportunity_id,
    }


@mcp.tool()
def get_capability_profile(
    capability_profile_id: str | None = None,
) -> dict:
    """
    Return a capability profile and its service, compliance,
    sector and scoring configuration.

    If no ID is supplied, return the profile associated with
    the active/default scoring profile.
    """

    if capability_profile_id:
        cid = uuid.UUID(capability_profile_id)

        result = one("""
            SELECT *
            FROM security_agent.v_capability_profiles
            WHERE capability_profile_id = %s
            LIMIT 1
        """, (cid,))

    else:
        result = one("""
            SELECT cp.*
            FROM security_agent.v_capability_profiles cp
            JOIN security_agent.v_scoring_profiles sp
              ON sp.capability_profile_id = cp.capability_profile_id
            WHERE sp.active = true
            ORDER BY
                sp.is_default DESC,
                sp.updated_at DESC
            LIMIT 1
        """)

    return result or {
        "found": False,
    }


@mcp.tool()
def get_scoring_profiles(
    active_only: bool = True,
) -> list[dict]:
    """Return scoring profiles used by the Security Revenue OS."""

    if active_only:
        return many("""
            SELECT *
            FROM security_agent.v_scoring_profiles
            WHERE active = true
            ORDER BY is_default DESC, updated_at DESC
        """)

    return many("""
        SELECT *
        FROM security_agent.v_scoring_profiles
        ORDER BY active DESC, is_default DESC, updated_at DESC
    """)


@mcp.tool()
def get_opportunity_scores(
    opportunity_id: str,
    current_only: bool = False,
) -> list[dict]:
    """Return scores and score evidence for an opportunity."""

    oid = uuid.UUID(opportunity_id)

    if current_only:
        return many("""
            SELECT *
            FROM security_agent.v_opportunity_scores
            WHERE opportunity_id = %s
              AND is_current = true
            ORDER BY score_type
        """, (oid,))

    return many("""
        SELECT *
        FROM security_agent.v_opportunity_scores
        WHERE opportunity_id = %s
        ORDER BY score_type, created_at DESC
    """, (oid,))


@mcp.tool()
def get_buyer_history(organisation_id: str) -> dict:
    """
    Return the buyer organisation and its opportunity history.
    """

    oid = uuid.UUID(organisation_id)

    result = one("""
        SELECT *
        FROM security_agent.v_buyer_history
        WHERE organisation_id = %s
        LIMIT 1
    """, (oid,))

    return result or {
        "found": False,
        "organisation_id": organisation_id,
    }


async def health(_: Request):
    try:
        result = one("SELECT 1 AS ok")

        return JSONResponse({
            "status": "ok",
            "database": bool(result and result.get("ok") == 1),
            "mode": "read_only",
        })

    except Exception:
        return JSONResponse(
            {
                "status": "error",
                "database": False,
            },
            status_code=503,
        )


class BearerMiddleware(BaseHTTPMiddleware):
    async def dispatch(self, request: Request, call_next):
        if request.url.path == "/health":
            return await call_next(request)

        supplied = request.headers.get("authorization", "")
        expected = f"Bearer {MCP_API_TOKEN}"

        if not hmac.compare_digest(supplied, expected):
            return JSONResponse(
                {"error": "unauthorized"},
                status_code=401,
            )

        return await call_next(request)


transport_security = TransportSecuritySettings(
    allowed_hosts=[
        "security-os-mcp",
        "security-os-mcp:*",
        "127.0.0.1",
        "127.0.0.1:*",
        "localhost",
        "localhost:*",
    ],
    allowed_origins=[],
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
        Route("/health", health),
        Mount("/mcp", app=mcp_app),
    ],
    lifespan=lifespan,
)

app.add_middleware(BearerMiddleware)
