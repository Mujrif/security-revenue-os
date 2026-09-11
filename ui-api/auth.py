import hashlib
import os
import secrets
import uuid
from datetime import datetime, timedelta, timezone

from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError
from fastapi import APIRouter, Depends, HTTPException, Request, Response
from pydantic import BaseModel
from psycopg.rows import dict_row
from psycopg_pool import AsyncConnectionPool


COOKIE_NAME = "stm_session"

COOKIE_SECURE = (
    os.getenv("SESSION_COOKIE_SECURE", "true").lower() == "true"
)

TTL_HOURS = int(os.getenv("SESSION_TTL_HOURS", "168"))

AUTH_DB_URL = (
    f"postgresql://{os.environ['AUTH_DB_USER']}:{os.environ['AUTH_DB_PASSWORD']}"
    f"@{os.environ['AUTH_DB_HOST']}:{os.environ.get('AUTH_DB_PORT', '5432')}"
    f"/{os.environ['AUTH_DB_NAME']}"
)

auth_db = AsyncConnectionPool(
    AUTH_DB_URL,
    min_size=1,
    max_size=5,
    open=False,
    kwargs={"row_factory": dict_row},
)

ph = PasswordHasher()

router = APIRouter(prefix="/auth", tags=["auth"])


class LoginRequest(BaseModel):
    email: str
    password: str


def hash_token(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


async def get_current_user(request: Request):
    token = request.cookies.get(COOKIE_NAME)

    if not token:
        raise HTTPException(
            status_code=401,
            detail="Authentication required",
        )

    async with auth_db.connection() as conn:
        async with conn.cursor() as cur:
            await cur.execute(
                """
                SELECT
                    u.id,
                    u.email,
                    u.full_name,
                    u.role
                FROM security_ui.sessions s
                JOIN security_ui.users u
                  ON u.id = s.user_id
                WHERE s.token_hash = %s
                  AND s.revoked_at IS NULL
                  AND s.expires_at > now()
                  AND u.is_active = true
                LIMIT 1
                """,
                [hash_token(token)],
            )

            user = await cur.fetchone()

    if not user:
        raise HTTPException(
            status_code=401,
            detail="Session expired",
        )

    return user


def require_roles(*roles):
    async def checker(user=Depends(get_current_user)):
        if user["role"] not in roles:
            raise HTTPException(
                status_code=403,
                detail="Insufficient permission",
            )

        return user

    return checker


@router.post("/login")
async def login(body: LoginRequest, request: Request):
    email = body.email.strip().lower()

    async with auth_db.connection() as conn:
        async with conn.cursor() as cur:
            await cur.execute(
                """
                SELECT *
                FROM security_ui.users
                WHERE email = %s
                  AND is_active = true
                LIMIT 1
                """,
                [email],
            )

            user = await cur.fetchone()

            if not user:
                raise HTTPException(
                    status_code=401,
                    detail="Invalid credentials",
                )

            try:
                ph.verify(
                    user["password_hash"],
                    body.password,
                )
            except VerifyMismatchError:
                raise HTTPException(
                    status_code=401,
                    detail="Invalid credentials",
                )

            token = secrets.token_urlsafe(48)

            expires_at = (
                datetime.now(timezone.utc)
                + timedelta(hours=TTL_HOURS)
            )

            forwarded = request.headers.get("x-forwarded-for")

            ip_address = (
                forwarded.split(",")[0].strip()
                if forwarded
                else request.client.host
                if request.client
                else None
            )

            await cur.execute(
                """
                INSERT INTO security_ui.sessions (
                    id,
                    user_id,
                    token_hash,
                    expires_at,
                    user_agent,
                    ip_address
                )
                VALUES (%s,%s,%s,%s,%s,%s)
                """,
                [
                    uuid.uuid4(),
                    user["id"],
                    hash_token(token),
                    expires_at,
                    request.headers.get("user-agent"),
                    ip_address,
                ],
            )

            await cur.execute(
                """
                UPDATE security_ui.users
                SET last_login_at = now()
                WHERE id = %s
                """,
                [user["id"]],
            )

            await conn.commit()

    response = Response(
        content='{"status":"ok"}',
        media_type="application/json",
    )

    response.set_cookie(
        COOKIE_NAME,
        token,
        max_age=TTL_HOURS * 3600,
        httponly=True,
        secure=COOKIE_SECURE,
        samesite="strict",
        path="/",
    )

    return response


@router.get("/me")
async def me(user=Depends(get_current_user)):
    return {
        "id": str(user["id"]),
        "email": user["email"],
        "full_name": user["full_name"],
        "role": user["role"],
    }


@router.post("/logout")
async def logout(
    request: Request,
    user=Depends(get_current_user),
):
    token = request.cookies.get(COOKIE_NAME)

    if token:
        async with auth_db.connection() as conn:
            async with conn.cursor() as cur:
                await cur.execute(
                    """
                    UPDATE security_ui.sessions
                    SET revoked_at = now()
                    WHERE token_hash = %s
                    """,
                    [hash_token(token)],
                )

                await conn.commit()

    response = Response(
        content='{"status":"ok"}',
        media_type="application/json",
    )

    response.delete_cookie(
        COOKIE_NAME,
        path="/",
        secure=COOKIE_SECURE,
        httponly=True,
        samesite="strict",
    )

    return response
