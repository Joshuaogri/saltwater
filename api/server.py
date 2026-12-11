"""Small standalone API host for the single-player Saltwater runtime.

The game runtime, authorization gateway and trusted host adapter remain the
existing implementations. Only the HTTP hosting layer is added here.
"""
from __future__ import annotations

import hmac
import os
from datetime import datetime, timedelta, timezone
from uuid import UUID

import psycopg
from fastapi import FastAPI, Header, HTTPException, Response
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field

from runtime.player_activation import PostgresPlayerActivationService
from runtime.player_command_runtime import PostgresPlayerCommandRuntime
from runtime.player_host_adapter import (
    HostCommandRequest,
    TrustedHostContext,
    TrustedPlayerHostAdapter,
)
from runtime.postgres_security import (
    PostgresAuditSink,
    PostgresGrantProvider,
    PostgresSessionVerifier,
)
from runtime.postgres_sessions import PostgresSessionLifecycle
from runtime.security import AuthorizationService, SecurityAuditRecord


def _connect():
    return psycopg.connect(os.environ["SALTWATER_RUNTIME_DATABASE_URL"])


def _required(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if not value:
        raise RuntimeError(f"Missing required server setting: {name}")
    return value


class SignInRequest(BaseModel):
    access_key: str = Field(min_length=32, max_length=256)


class PlayerCommandRequest(BaseModel):
    command_text: str = Field(min_length=1, max_length=256)
    request_reference: str | None = Field(default=None, min_length=1, max_length=128)


class _BearerCredentialProvider:
    def resolve(self, context: TrustedHostContext) -> str | None:
        return context.host_session_ref


def _adapter() -> TrustedPlayerHostAdapter:
    connect = _connect
    verifier = PostgresSessionVerifier(connect)
    authorization = AuthorizationService(
        verifier,
        PostgresAuditSink(connect),
        PostgresGrantProvider(connect),
    )
    runtime = PostgresPlayerCommandRuntime(connect, verifier, authorization)
    return TrustedPlayerHostAdapter(_BearerCredentialProvider(), runtime)


app = FastAPI(title="Saltwater Player API", docs_url=None, redoc_url=None)
allowed_origin = os.environ.get(
    "SALTWATER_ALLOWED_ORIGIN", "https://joshuaogri.github.io"
).strip()
app.add_middleware(
    CORSMiddleware,
    allow_origins=[allowed_origin],
    allow_credentials=False,
    allow_methods=["GET", "POST", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type", "Accept"],
)


@app.middleware("http")
async def no_store_headers(request, call_next):
    response = await call_next(request)
    response.headers["Cache-Control"] = "no-store"
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["Referrer-Policy"] = "no-referrer"
    return response


@app.get("/health")
def health():
    return {"ok": True, "service": "saltwater-player-api"}


@app.post("/api/player/bootstrap")
def bootstrap(payload: SignInRequest, response: Response):
    try:
        expected = _required("SALTWATER_PLAYER_ACCESS_KEY")
    except RuntimeError:
        raise HTTPException(status_code=503, detail="Player session unavailable.")
    if len(expected) < 32:
        raise HTTPException(status_code=503, detail="Player session unavailable.")
    if not hmac.compare_digest(payload.access_key, expected):
        raise HTTPException(status_code=401, detail="Player sign-in failed.")

    player_id = UUID(_required("SALTWATER_PLAYER_ID"))
    principal_id = UUID(_required("SALTWATER_PLAYER_PRINCIPAL_ID"))
    connect = _connect
    try:
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    SELECT person_id
                    FROM sw_player.identity_binding
                    WHERE player_id=%s AND principal_id=%s
                    """,
                    (player_id, principal_id),
                )
                binding = cur.fetchone()

        if binding is None:
            activated = PostgresPlayerActivationService(connect).activate(
                principal_id, player_id
            )
            session = activated.session
        else:
            session = PostgresSessionLifecycle(connect).issue(
                principal_id, active_person_id=int(binding[0])
            )
        return {
            "ok": True,
            "active": True,
            "credential": session.credential,
            "expires_at": session.expires_at.isoformat(),
            "player": "Winnersroadmap",
        }
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=503, detail="Player session unavailable.")


@app.post("/api/player/logout")
def player_logout(authorization: str | None = Header(default=None)):
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Player session unavailable.")
    credential = authorization[7:].strip()
    if not credential or len(credential) > 512:
        raise HTTPException(status_code=401, detail="Player session unavailable.")
    connect = _connect
    try:
        verified = PostgresSessionVerifier(connect).verify(credential)
        if verified is None or verified.principal_id != UUID(_required("SALTWATER_PLAYER_PRINCIPAL_ID")):
            raise HTTPException(status_code=401, detail="Player session unavailable.")
        now = datetime.now(timezone.utc)
        record = SecurityAuditRecord(
            principal_id=verified.principal_id,
            session_id=verified.session_id,
            action="session.logout",
            resource=f"session:{verified.session_id}",
            purpose="player_logout",
            allowed=True,
            reason="player_session_revoked",
            policy_version=verified.policy_version,
            decided_at=now,
        )
        # Revocation and its audit event commit together; an audit failure
        # rolls back the logout rather than creating an unaudited state change.
        with connect() as conn:
            with conn.cursor() as cur:
                revoked = PostgresSessionLifecycle.revoke_in_transaction(
                    cur, verified.session_id,
                    principal_id=verified.principal_id, now=now,
                )
                if not revoked:
                    raise HTTPException(status_code=401, detail="Player session unavailable.")
                PostgresAuditSink.append_in_transaction(cur, record)
        return {"ok": True}
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=503, detail="Player session unavailable.")


@app.post("/api/player/command")
def player_command(
    payload: PlayerCommandRequest,
    authorization: str | None = Header(default=None),
):
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Sign in to the player session.")
    credential = authorization[7:].strip()
    if not credential or len(credential) > 512:
        raise HTTPException(status_code=401, detail="Sign in to the player session.")

    context = TrustedHostContext(
        host_session_ref=credential,
        expires_at=datetime.now(timezone.utc) + timedelta(minutes=2),
    )
    try:
        result = _adapter().execute(
            context,
            HostCommandRequest(payload.command_text, payload.request_reference),
        )
        return {"ok": bool(result.ok), "message": str(result.message)}
    except Exception:
        raise HTTPException(status_code=503, detail="Command unavailable.")
