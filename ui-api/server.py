import os
import uuid
import httpx
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel

COMMANDER_URL = os.environ["COMMANDER_URL"]
COMMANDER_KEY = os.environ["COMMANDER_API_KEY"]

app = FastAPI()

class ChatRequest(BaseModel):
    messages: list[dict]
    session_id: str | None = None

@app.get("/health")
async def health():
    return {"status": "ok"}

@app.post("/chat")
async def chat(body: ChatRequest):
    session_id = body.session_id or str(uuid.uuid4())

    messages = body.messages[-20:]

    payload = {
        "model": "commander",
        "messages": messages,
        "temperature": 0,
        "max_tokens": 2500,
    }

    try:
        async with httpx.AsyncClient(timeout=900) as client:
            r = await client.post(
                COMMANDER_URL,
                headers={
                    "Authorization": f"Bearer {COMMANDER_KEY}",
                    "Content-Type": "application/json",
                    "X-Hermes-Session-Key": f"stm-ui:{session_id}",
                },
                json=payload,
            )

        if r.status_code != 200:
            raise HTTPException(
                status_code=r.status_code,
                detail=r.text[:1000],
            )

        data = r.json()

        return {
            "session_id": session_id,
            "message": data["choices"][0]["message"]["content"],
        }

    except httpx.TimeoutException:
        raise HTTPException(
            status_code=504,
            detail="Commander is still working. Try again shortly.",
        )
