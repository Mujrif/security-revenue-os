import os
import json
import uuid
import hmac
import hashlib
from contextlib import asynccontextmanager

import psycopg
from psycopg.rows import dict_row
from psycopg.types.json import Jsonb

from mcp.server import MCPServer

from starlette.applications import Starlette
from starlette.middleware.base import BaseHTTPMiddleware
from starlette.requests import Request
from starlette.responses import JSONResponse
from starlette.routing import Route, Mount


DB_URL = os.environ["DATABASE_URL"]

COMMANDER_TOKEN = os.environ["COMMANDER_ACTION_TOKEN"]
REVENUE_TOKEN = os.environ["REVENUE_OPS_ACTION_TOKEN"]
GOVERNANCE_TOKEN = os.environ["GOVERNANCE_ACTION_TOKEN"]
HUMAN_TOKEN = os.environ["HUMAN_APPROVAL_TOKEN"]

EXECUTION_ENABLED = (
    os.getenv("EXECUTION_ENABLED", "false").lower()
    == "true"
)


ACTION_TYPES = {
    "crm_upsert_opportunity",
    "crm_create_contact",
    "crm_create_task",
    "calendar_create_deadline",
    "n8n_trigger_followup",
    "tender_draft_prepare",
    "report_generate",
    "buyer_contact_prepare",
}


REVENUE_ALLOWED = {
    "crm_upsert_opportunity",
    "crm_create_contact",
    "crm_create_task",
    "calendar_create_deadline",
    "n8n_trigger_followup",
    "report_generate",
}


def serial(row):
    if row is None:
        return None

    out = {}

    for k, v in dict(row).items():
        if isinstance(v, uuid.UUID):
            out[k] = str(v)
        elif hasattr(v, "isoformat"):
            out[k] = v.isoformat()
        else:
            out[k] = v

    return out


def validate_uuid(value):
    if value in (None, ""):
        return None

    return uuid.UUID(str(value))


def make_idempotency(
    tenant_id,
    opportunity_id,
    action_type,
    payload,
):
    canonical = json.dumps(
        payload,
        sort_keys=True,
        separators=(",", ":"),
    )

    raw = (
        f"{tenant_id}|"
        f"{opportunity_id}|"
        f"{action_type}|"
        f"{canonical}"
    )

    return hashlib.sha256(
        raw.encode()
    ).hexdigest()


async def prepare(
    actor,
    allowed,
    opportunity_id,
    action_type,
    payload,
    rationale="",
    tenant_id="stm",
):
    if action_type not in ACTION_TYPES:
        raise ValueError(
            "Unsupported action_type"
        )

    if allowed is not None and action_type not in allowed:
        raise PermissionError(
            f"{actor} cannot prepare {action_type}"
        )

    if not isinstance(payload, dict):
        raise ValueError(
            "payload must be an object"
        )

    opp = validate_uuid(opportunity_id)

    idem = make_idempotency(
        tenant_id,
        opp,
        action_type,
        payload,
    )

    async with await psycopg.AsyncConnection.connect(
        DB_URL,
        row_factory=dict_row,
    ) as conn:

        async with conn.cursor() as cur:

            await cur.execute(
                """
                SELECT *
                FROM security_action.requests
                WHERE tenant_id = %s
                  AND idempotency_key = %s
                """,
                (tenant_id, idem),
            )

            existing = await cur.fetchone()

            if existing:
                result = serial(existing)
                result["idempotent_reuse"] = True
                return result

            await cur.execute(
                """
                INSERT INTO security_action.requests (
                    tenant_id,
                    opportunity_id,
                    action_type,
                    payload,
                    rationale,
                    requested_by,
                    idempotency_key
                )
                VALUES (
                    %s,%s,%s,%s,%s,%s,%s
                )
                RETURNING *
                """,
                (
                    tenant_id,
                    opp,
                    action_type,
                    Jsonb(payload),
                    rationale,
                    actor,
                    idem,
                ),
            )

            row = await cur.fetchone()

            await cur.execute(
                """
                INSERT INTO security_action.events (
                    request_id,
                    event_type,
                    actor,
                    details
                )
                VALUES (%s,%s,%s,%s)
                """,
                (
                    row["id"],
                    "action_prepared",
                    actor,
                    Jsonb({
                        "action_type":
                            action_type
                    }),
                ),
            )

        await conn.commit()

    result = serial(row)
    result["idempotent_reuse"] = False
    return result


async def get_request(action_id):
    action_id = validate_uuid(action_id)

    async with await psycopg.AsyncConnection.connect(
        DB_URL,
        row_factory=dict_row,
    ) as conn:

        async with conn.cursor() as cur:

            await cur.execute(
                """
                SELECT *
                FROM security_action.requests
                WHERE id = %s
                """,
                (action_id,),
            )

            return serial(
                await cur.fetchone()
            )


async def pending(limit=50):
    limit = max(
        1,
        min(int(limit), 100),
    )

    async with await psycopg.AsyncConnection.connect(
        DB_URL,
        row_factory=dict_row,
    ) as conn:

        async with conn.cursor() as cur:

            await cur.execute(
                """
                SELECT *
                FROM security_action.requests
                WHERE status IN (
                    'pending_governance',
                    'governance_blocked',
                    'pending_human',
                    'human_approved'
                )
                ORDER BY created_at DESC
                LIMIT %s
                """,
                (limit,),
            )

            return [
                serial(row)
                for row in await cur.fetchall()
            ]


async def governance_review_db(
    action_id,
    recommendation,
    notes,
):
    action_id = validate_uuid(action_id)

    recommendation = (
        recommendation
        .strip()
        .upper()
    )

    mapping = {
        "PASS":
            "pending_human",

        "BLOCK":
            "governance_blocked",

        "NEEDS_INFO":
            "pending_governance",
    }

    if recommendation not in mapping:
        raise ValueError(
            "recommendation must be "
            "PASS, BLOCK or NEEDS_INFO"
        )

    status = mapping[recommendation]

    async with await psycopg.AsyncConnection.connect(
        DB_URL,
        row_factory=dict_row,
    ) as conn:

        async with conn.cursor() as cur:

            await cur.execute(
                """
                UPDATE security_action.requests
                SET
                    status = %s,
                    governance_recommendation = %s,
                    governance_notes = %s,
                    governance_reviewed_by = 'governance',
                    governance_reviewed_at = now()
                WHERE id = %s
                  AND status IN (
                    'pending_governance',
                    'governance_blocked'
                  )
                RETURNING *
                """,
                (
                    status,
                    recommendation,
                    notes,
                    action_id,
                ),
            )

            row = await cur.fetchone()

            if not row:
                raise ValueError(
                    "Action is not eligible "
                    "for governance review"
                )

            await cur.execute(
                """
                INSERT INTO security_action.events (
                    request_id,
                    event_type,
                    actor,
                    details
                )
                VALUES (%s,%s,%s,%s)
                """,
                (
                    action_id,
                    "governance_review",
                    "governance",
                    Jsonb({
                        "recommendation":
                            recommendation,

                        "status":
                            status
                    }),
                ),
            )

        await conn.commit()

    return serial(row)


commander_mcp = MCPServer(
    name="security-action-commander",
)

revenue_mcp = MCPServer(
    name="security-action-revenue-ops",
)

governance_mcp = MCPServer(
    name="security-action-governance",
)


@commander_mcp.tool()
async def prepare_action(
    opportunity_id: str,
    action_type: str,
    payload: dict,
    rationale: str = "",
) -> dict:
    """Prepare an action. Never executes it."""

    return await prepare(
        "commander",
        None,
        opportunity_id,
        action_type,
        payload,
        rationale,
    )


@commander_mcp.tool()
async def get_action(
    action_id: str,
) -> dict:
    return await get_request(action_id)


@commander_mcp.tool()
async def list_pending_actions(
    limit: int = 50,
) -> list:
    return await pending(limit)


@revenue_mcp.tool()
async def prepare_action(
    opportunity_id: str,
    action_type: str,
    payload: dict,
    rationale: str = "",
) -> dict:
    """Prepare Revenue Ops action. Never executes."""

    return await prepare(
        "revenue-ops",
        REVENUE_ALLOWED,
        opportunity_id,
        action_type,
        payload,
        rationale,
    )


@revenue_mcp.tool()
async def get_action(
    action_id: str,
) -> dict:
    return await get_request(action_id)


@revenue_mcp.tool()
async def list_pending_actions(
    limit: int = 50,
) -> list:
    return await pending(limit)


@governance_mcp.tool()
async def review_action(
    action_id: str,
    recommendation: str,
    notes: str = "",
) -> dict:
    """Governance review only. Cannot human-approve."""

    return await governance_review_db(
        action_id,
        recommendation,
        notes,
    )


@governance_mcp.tool()
async def get_action(
    action_id: str,
) -> dict:
    return await get_request(action_id)


@governance_mcp.tool()
async def list_pending_actions(
    limit: int = 50,
) -> list:
    return await pending(limit)


class BearerMiddleware(
    BaseHTTPMiddleware
):
    def __init__(
        self,
        app,
        expected,
    ):
        super().__init__(app)
        self.expected = (
            f"Bearer {expected}"
        )

    async def dispatch(
        self,
        request,
        call_next,
    ):
        supplied = request.headers.get(
            "authorization",
            "",
        )

        if not hmac.compare_digest(
            supplied,
            self.expected,
        ):
            return JSONResponse(
                {"error": "unauthorized"},
                status_code=401,
            )

        return await call_next(request)


def protect(app, token):
    app.add_middleware(
        BearerMiddleware,
        expected=token,
    )
    return app


commander_app = protect(
    commander_mcp.streamable_http_app(
        streamable_http_path="/",
        stateless_http=True,
        json_response=True,
        host="0.0.0.0",
    ),
    COMMANDER_TOKEN,
)

revenue_app = protect(
    revenue_mcp.streamable_http_app(
        streamable_http_path="/",
        stateless_http=True,
        json_response=True,
        host="0.0.0.0",
    ),
    REVENUE_TOKEN,
)

governance_app = protect(
    governance_mcp.streamable_http_app(
        streamable_http_path="/",
        stateless_http=True,
        json_response=True,
        host="0.0.0.0",
    ),
    GOVERNANCE_TOKEN,
)


async def health(_):
    try:
        async with await psycopg.AsyncConnection.connect(
            DB_URL
        ) as conn:
            async with conn.cursor() as cur:
                await cur.execute(
                    "SELECT 1"
                )
                await cur.fetchone()

        return JSONResponse({
            "status": "ok",
            "database": True,
            "execution_enabled":
                EXECUTION_ENABLED,
        })

    except Exception as exc:
        return JSONResponse(
            {
                "status": "error",
                "database": False,
                "error":
                    type(exc).__name__,
            },
            status_code=503,
        )


async def human_decision(request: Request):
    supplied = request.headers.get(
        "x-human-approval-token",
        "",
    )

    if not hmac.compare_digest(
        supplied,
        HUMAN_TOKEN,
    ):
        return JSONResponse(
            {"error": "unauthorized"},
            status_code=401,
        )

    body = await request.json()

    action_id = validate_uuid(
        body.get("action_id")
    )

    decision = (
        str(body.get("decision", ""))
        .strip()
        .lower()
    )

    decided_by = (
        str(body.get(
            "decided_by",
            "human"
        ))
        .strip()
    )

    if decision not in {
        "approved",
        "rejected",
    }:
        return JSONResponse(
            {
                "error":
                    "decision must be "
                    "approved or rejected"
            },
            status_code=400,
        )

    status = (
        "human_approved"
        if decision == "approved"
        else "rejected"
    )

    async with await psycopg.AsyncConnection.connect(
        DB_URL,
        row_factory=dict_row,
    ) as conn:

        async with conn.cursor() as cur:

            await cur.execute(
                """
                UPDATE security_action.requests
                SET
                    status = %s,
                    human_decision = %s,
                    human_decided_by = %s,
                    human_decided_at = now()
                WHERE id = %s
                  AND status = 'pending_human'
                RETURNING *
                """,
                (
                    status,
                    decision,
                    decided_by,
                    action_id,
                ),
            )

            row = await cur.fetchone()

            if not row:
                return JSONResponse(
                    {
                        "error":
                            "Action is not "
                            "pending human approval"
                    },
                    status_code=409,
                )

            await cur.execute(
                """
                INSERT INTO security_action.events (
                    request_id,
                    event_type,
                    actor,
                    details
                )
                VALUES (%s,%s,%s,%s)
                """,
                (
                    action_id,
                    "human_decision",
                    decided_by,
                    Jsonb({
                        "decision":
                            decision
                    }),
                ),
            )

        await conn.commit()

    return JSONResponse(
        serial(row)
    )


@asynccontextmanager
async def lifespan(app):
    async with commander_mcp.session_manager.run():
        async with revenue_mcp.session_manager.run():
            async with governance_mcp.session_manager.run():
                yield


app = Starlette(
    routes=[
        Route(
            "/health",
            health,
        ),

        Route(
            "/human/decision",
            human_decision,
            methods=["POST"],
        ),

        Mount(
            "/mcp/commander",
            app=commander_app,
        ),

        Mount(
            "/mcp/revenue-ops",
            app=revenue_app,
        ),

        Mount(
            "/mcp/governance",
            app=governance_app,
        ),
    ],

    lifespan=lifespan,
)
