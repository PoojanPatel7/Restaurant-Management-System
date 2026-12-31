from __future__ import annotations

import httpx
from fastapi import HTTPException

from app.config import Settings


async def verify_turnstile_if_required(
    token: str | None,
    client_ip: str,
    settings: Settings,
    *,
    missing_detail: str = "Human verification check is required.",
) -> None:
    """Verify Cloudflare Turnstile token when `settings.turnstile_secret_key` is configured."""
    secret = settings.turnstile_secret_key.strip()
    if not secret:
        return
    if not token or not token.strip():
        raise HTTPException(status_code=403, detail=missing_detail)
    try:
        async with httpx.AsyncClient(timeout=5.0) as client:
            resp = await client.post(
                "https://challenges.cloudflare.com/turnstile/v0/siteverify",
                data={
                    "secret": secret,
                    "response": token.strip(),
                    "remoteip": client_ip,
                },
            )
            data = resp.json()
            if not data.get("success"):
                raise HTTPException(status_code=403, detail="Bot verification failed.")
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=503, detail="Verification service unavailable.") from exc
