import os
import uuid
import hmac

import httpx
import psycopg

from psycopg.rows import dict_row
from psycopg.types.json import Jsonb

from starlette.applications import Starlette
from starlette.requests import Request
from starlette.responses import JSONResponse
from starlette.routing import Route


DB_URL = os.environ["DATABASE_URL"]

EXECUTOR_TOKEN = os.environ["EXECUTOR_TOKEN"]

MODE = os.getenv(
    "EXECUTION_MODE",
    "dry_run",
).lower()

N8N_URL = os.getenv(
    "N8N_EXECUTION_URL",
    "",
)

N8N_TOKEN = os.getenv(
    "N8N_EXECUTION_TOKEN",
    "",
)

TIMEOUT = float(
    os.getenv(
        "EXECUTION_TIMEOUT_SECONDS",
        "30",
    )
)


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


def authorised(request):
    supplied = request.headers.get(
        "authorization",
        "",
    )

    expected = f"Bearer {EXECUTOR_TOKEN}"

    return hmac.compare_digest(
        supplied,
        expected,
    )


async def fetch_action(action_id):
    action_id = uuid.UUID(action_id)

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

            return await cur.fetchone()


def make_payload(row):
    return {
        "action_id": str(row["id"]),

        "tenant_id":
            row["tenant_id"],

        "opportunity_id":
            (
                str(row["opportunity_id"])
                if row["opportunity_id"]
                else None
            ),

        "action_type":
            row["action_type"],

        "payload":
            row["payload"],

        "rationale":
            row["rationale"],

        "requested_by":
            row["requested_by"],

        "governance": {
            "recommendation":
                row["governance_recommendation"],

            "notes":
                row["governance_notes"],
        },

        "human": {
            "decision":
                row["human_decision"],

            "decided_by":
                row["human_decided_by"],

            "decided_at":
                (
                    row["human_decided_at"].isoformat()
                    if row["human_decided_at"]
                    else None
                ),
        },

        "idempotency_key":
            row["idempotency_key"],
    }


async def health(_):
    try:
        async with await psycopg.AsyncConnection.connect(
            DB_URL
        ) as conn:
            async with conn.cursor() as cur:
                await cur.execute("SELECT 1")
                await cur.fetchone()

        return JSONResponse({
            "status": "ok",
            "database": True,
            "execution_mode": MODE,
            "n8n_configured": bool(N8N_URL),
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


async def preview(request: Request):
    if not authorised(request):
        return JSONResponse(
            {"error": "unauthorized"},
            status_code=401,
        )

    action_id = request.path_params[
        "action_id"
    ]

    try:
        row = await fetch_action(action_id)

    except Exception as exc:
        return JSONResponse(
            {"error": str(exc)},
            status_code=400,
        )

    if not row:
        return JSONResponse(
            {"error": "action not found"},
            status_code=404,
        )

    return JSONResponse({
        "execution_mode": MODE,
        "eligible":
            row["status"]
            == "human_approved",

        "current_status":
            row["status"],

        "destination":
            N8N_URL,

        "request":
            make_payload(row),
    })


async def dispatch(request: Request):
    if not authorised(request):
        return JSONResponse(
            {"error": "unauthorized"},
            status_code=401,
        )

    action_id = request.path_params[
        "action_id"
    ]

    try:
        action_uuid = uuid.UUID(action_id)

    except Exception:
        return JSONResponse(
            {"error": "invalid action id"},
            status_code=400,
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
                WHERE id = %s
                FOR UPDATE
                """,
                (action_uuid,),
            )

            row = await cur.fetchone()

            if not row:
                return JSONResponse(
                    {"error": "action not found"},
                    status_code=404,
                )

            if row["status"] != "human_approved":
                return JSONResponse(
                    {
                        "error":
                            "action is not human_approved",

                        "status":
                            row["status"],
                    },
                    status_code=409,
                )

            payload = make_payload(row)

            if MODE != "live":
                return JSONResponse({
                    "execution_mode": MODE,
                    "executed": False,
                    "would_post_to":
                        N8N_URL,
                    "request":
                        payload,
                })

            if not N8N_URL:
                return JSONResponse(
                    {
                        "error":
                            "N8N_EXECUTION_URL not configured"
                    },
                    status_code=503,
                )

            await cur.execute(
                """
                UPDATE security_action.requests
                SET
                    status = 'queued',
                    last_error = NULL
                WHERE id = %s
                """,
                (action_uuid,),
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
                    action_uuid,
                    "execution_queued",
                    "execution-adapter",
                    Jsonb({
                        "destination":
                            N8N_URL
                    }),
                ),
            )

        await conn.commit()

    headers = {
        "Authorization":
            f"Bearer {N8N_TOKEN}",

        "Content-Type":
            "application/json",

        "X-Security-Action-ID":
            action_id,

        "Idempotency-Key":
            payload["idempotency_key"],
    }

    try:
        async with httpx.AsyncClient(
            timeout=TIMEOUT
        ) as client:

            response = await client.post(
                N8N_URL,
                headers=headers,
                json=payload,
            )

            response.raise_for_status()

            execution_ref = (
                response.headers.get(
                    "X-Execution-Id"
                )
                or f"n8n-http-{response.status_code}"
            )

        async with await psycopg.AsyncConnection.connect(
            DB_URL
        ) as conn:

            async with conn.cursor() as cur:
                await cur.execute(
                    """
                    UPDATE security_action.requests
                    SET
                        status = 'executed',
                        execution_ref = %s,
                        last_error = NULL
                    WHERE id = %s
                    """,
                    (
                        execution_ref,
                        action_uuid,
                    ),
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
                        action_uuid,
                        "execution_completed",
                        "execution-adapter",
                        Jsonb({
                            "execution_ref":
                                execution_ref
                        }),
                    ),
                )

            await conn.commit()

        return JSONResponse({
            "executed": True,
            "execution_ref":
                execution_ref,
        })

    except Exception as exc:

        async with await psycopg.AsyncConnection.connect(
            DB_URL
        ) as conn:

            async with conn.cursor() as cur:
                await cur.execute(
                    """
                    UPDATE security_action.requests
                    SET
                        status = 'failed',
                        last_error = %s
                    WHERE id = %s
                    """,
                    (
                        str(exc)[:2000],
                        action_uuid,
                    ),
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
                        action_uuid,
                        "execution_failed",
                        "execution-adapter",
                        Jsonb({
                            "error":
                                type(exc).__name__
                        }),
                    ),
                )

            await conn.commit()

        return JSONResponse(
            {
                "executed": False,
                "error":
                    type(exc).__name__,
            },
            status_code=502,
        )


app = Starlette(
    routes=[
        Route(
            "/health",
            health,
        ),

        Route(
            "/preview/{action_id}",
            preview,
            methods=["GET"],
        ),

        Route(
            "/dispatch/{action_id}",
            dispatch,
            methods=["POST"],
        ),
    ]
)
