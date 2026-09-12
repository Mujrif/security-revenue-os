import json
import os
import uuid
from contextlib import asynccontextmanager
from typing import Literal
from uuid import UUID

import httpx
from fastapi import Depends, FastAPI, HTTPException, Query
from pydantic import BaseModel
from psycopg.rows import dict_row
from psycopg_pool import AsyncConnectionPool

from auth import (
    auth_db,
    get_current_user,
    require_roles,
    router as auth_router,
)


COMMANDER_URL = os.environ["COMMANDER_URL"]
COMMANDER_KEY = os.environ["COMMANDER_API_KEY"]

ACTION_GATEWAY_URL = os.environ["ACTION_GATEWAY_URL"].rstrip("/")
HUMAN_APPROVAL_TOKEN = os.environ["HUMAN_APPROVAL_TOKEN"]

DB_URL = (
    f"postgresql://{os.environ['DB_USER']}:{os.environ['DB_PASSWORD']}"
    f"@{os.environ['DB_HOST']}:{os.environ.get('DB_PORT', '5432')}"
    f"/{os.environ['DB_NAME']}"
)

db = AsyncConnectionPool(
    DB_URL,
    min_size=1,
    max_size=6,
    open=False,
    kwargs={"row_factory": dict_row},
)


@asynccontextmanager
async def lifespan(app: FastAPI):
    await db.open()
    await auth_db.open()
    yield
    await auth_db.close()
    await db.close()


app = FastAPI(
    title="STM Revenue OS UI API",
    lifespan=lifespan,
)

app.include_router(auth_router)


class ChatRequest(BaseModel):
    messages: list[dict]
    session_id: str | None = None


class HumanDecisionRequest(BaseModel):
    decision: Literal["approved", "rejected"]


@app.get("/health")
async def health():
    try:
        async with db.connection() as conn:
            async with conn.cursor() as cur:
                await cur.execute("SELECT 1")
                await cur.fetchone()

        return {
            "status": "ok",
            "database": True,
        }
    except Exception:
        return {
            "status": "degraded",
            "database": False,
        }


@app.post("/chat")
async def chat(
    body: ChatRequest,
    user=Depends(get_current_user),
):
    session_id = body.session_id or str(uuid.uuid4())

    payload = {
        "model": "commander",
        "messages": body.messages[-20:],
        "temperature": 0,
        "max_tokens": 2500,
    }

    try:
        async with httpx.AsyncClient(timeout=900) as client:
            response = await client.post(
                COMMANDER_URL,
                headers={
                    "Authorization": f"Bearer {COMMANDER_KEY}",
                    "Content-Type": "application/json",
                    "X-Hermes-Session-Key": f"stm-ui:{session_id}",
                },
                json=payload,
            )

        if response.status_code != 200:
            raise HTTPException(
                status_code=response.status_code,
                detail=response.text[:1000],
            )

        data = response.json()

        return {
            "session_id": session_id,
            "message": data["choices"][0]["message"]["content"],
        }

    except httpx.TimeoutException:
        raise HTTPException(
            status_code=504,
            detail="Commander is still working.",
        )


@app.get("/opportunities")
async def opportunities(
    q: str | None = Query(default=None, max_length=120),
    band: str | None = Query(default=None, max_length=40),
    sector: str | None = Query(default=None, max_length=80),
    min_relevance: float | None = Query(default=None, ge=0, le=100),
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=25, ge=1, le=100),
    user=Depends(get_current_user),
):
    where = []
    params = []

    if q:
        where.append(
            "(title ILIKE %s OR buyer_name ILIKE %s OR external_id ILIKE %s)"
        )
        term = f"%{q}%"
        params.extend([term, term, term])

    if band:
        where.append("agent_priority_band = %s")
        params.append(band)

    if sector:
        where.append("matched_sector_name = %s")
        params.append(sector)

    if min_relevance is not None:
        where.append("relevance_score >= %s")
        params.append(min_relevance)

    where_sql = f"WHERE {' AND '.join(where)}" if where else ""

    offset = (page - 1) * page_size

    list_sql = f"""
        SELECT
            opportunity_id,
            external_id,
            title,
            buyer_name,
            opportunity_type,
            status,
            published_at,
            deadline_at,
            estimated_value_min,
            estimated_value_max,
            currency,
            region,
            source_url,
            relevance_score,
            fit_score,
            confidence_score,
            evidence_coverage_percent,
            matched_service_name,
            matched_sector_name,
            eligibility_status,
            latest_decision,
            lifecycle_bucket,
            hours_to_deadline,
            updated_at,
            agent_priority_band,
            requires_agent_review
        FROM security_agent.v_priority_opportunities
        {where_sql}
        ORDER BY
            CASE agent_priority_band
                WHEN 'strong_match' THEN 1
                WHEN 'review' THEN 2
                WHEN 'monitor' THEN 3
                WHEN 'expired' THEN 4
                ELSE 5
            END,
            relevance_score DESC NULLS LAST,
            updated_at DESC NULLS LAST
        LIMIT %s OFFSET %s
    """

    count_sql = f"""
        SELECT COUNT(*) AS total
        FROM security_agent.v_priority_opportunities
        {where_sql}
    """

    async with db.connection() as conn:
        async with conn.cursor() as cur:
            await cur.execute(count_sql, params)
            total = (await cur.fetchone())["total"]

            await cur.execute(
                list_sql,
                [*params, page_size, offset],
            )
            rows = await cur.fetchall()

    return {
        "items": rows,
        "total": total,
        "page": page,
        "page_size": page_size,
    }


@app.get("/opportunities/{opportunity_id}")
async def opportunity(
    opportunity_id: UUID,
    user=Depends(get_current_user),
):
    async with db.connection() as conn:
        async with conn.cursor() as cur:
            await cur.execute(
                """
                SELECT *
                FROM security_agent.v_priority_opportunities
                WHERE opportunity_id = %s
                LIMIT 1
                """,
                [opportunity_id],
            )

            row = await cur.fetchone()

    if not row:
        raise HTTPException(status_code=404, detail="Opportunity not found")

    return row

@app.get("/approvals")
async def approvals(
    user=Depends(get_current_user),
):
    async with db.connection() as conn:
        async with conn.cursor() as cur:
            await cur.execute("""
                SELECT to_jsonb(r) AS item
                FROM security_action.requests r
                LIMIT 100
            """)
            rows = await cur.fetchall()

    return {"items": [row["item"] for row in rows]}


@app.post("/approvals/{action_id}/decision")
async def approval_decision(
    action_id: UUID,
    body: HumanDecisionRequest,
    user=Depends(require_roles("admin", "manager")),
):
    payload = {
        "action_id": str(action_id),
        "decision": body.decision,
        "decided_by": user["full_name"] or user["email"],
    }

    try:
        async with httpx.AsyncClient(timeout=30) as client:
            response = await client.post(
                f"{ACTION_GATEWAY_URL}/human/decision",
                headers={
                    "X-Human-Approval-Token": HUMAN_APPROVAL_TOKEN,
                    "Content-Type": "application/json",
                },
                json=payload,
            )
    except httpx.RequestError:
        raise HTTPException(
            status_code=502,
            detail="Action gateway unavailable",
        )

    try:
        gateway_body = response.json()
    except Exception:
        gateway_body = {
            "detail": response.text[:1000],
        }

    if response.status_code >= 400:
        if isinstance(gateway_body, dict):
            detail = (
                gateway_body.get("error")
                or gateway_body.get("detail")
                or "Approval decision failed"
            )
        else:
            detail = "Approval decision failed"

        raise HTTPException(
            status_code=response.status_code,
            detail=detail,
        )

    async with auth_db.connection() as conn:
        async with conn.cursor() as cur:
            await cur.execute(
                """
                INSERT INTO security_ui.audit_log (
                    user_id,
                    event_type,
                    target_type,
                    target_id,
                    metadata
                )
                VALUES (%s,%s,%s,%s,%s::jsonb)
                """,
                [
                    user["id"],
                    "human_approval_decision",
                    "security_action.request",
                    str(action_id),
                    json.dumps({
                        "decision": body.decision,
                        "decided_by": (
                            user["full_name"]
                            or user["email"]
                        ),
                    }),
                ],
            )

            await conn.commit()

    return gateway_body


@app.get("/contacts")
async def contacts(
    user=Depends(get_current_user),
):
    async with db.connection() as conn:
        async with conn.cursor() as cur:
            await cur.execute("SELECT COUNT(*) AS total FROM security.contacts")
            total = (await cur.fetchone())["total"]

            await cur.execute("""
                SELECT to_jsonb(c) AS item
                FROM security.contacts c
                LIMIT 100
            """)
            rows = await cur.fetchall()

    return {
        "total": total,
        "items": [row["item"] for row in rows],
    }


@app.get("/scoring-profiles")
async def scoring_profiles(
    user=Depends(get_current_user),
):
    async with db.connection() as conn:
        async with conn.cursor() as cur:
            await cur.execute("""
                SELECT to_jsonb(s) AS item
                FROM security_agent.v_scoring_profiles s
            """)
            rows = await cur.fetchall()

    return {"items": [row["item"] for row in rows]}
