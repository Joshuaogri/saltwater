"""Dedicated tester API for the isolated Saltwater test-world branch.

This host has no player bootstrap route and accepts only individual test
principals. It must be deployed with SALTWATER_TEST_DATABASE_URL pointing at
saltwater-testers-isolated, never the live runtime branch.
"""
from __future__ import annotations

import hashlib
import hmac
import logging
import os
import re
import secrets
from collections import OrderedDict, deque
from datetime import datetime, timedelta, timezone
from threading import Lock
from time import monotonic
from uuid import UUID, uuid4

import psycopg
from fastapi import FastAPI, Header, HTTPException, Request
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field

from runtime.player_command_runtime import PostgresPlayerCommandRuntime
from runtime.postgres_security import (
    PostgresAuditSink,
    PostgresGrantProvider,
    PostgresSessionVerifier,
)
from runtime.postgres_sessions import PostgresSessionLifecycle
from runtime.security import AuthorizationService, PrincipalKind, SecurityAuditRecord
from runtime.tester_player_context import PostgresTesterPlayerContextResolver


EXPECTED_TEST_BRANCH_ID = "br-weathered-forest-bdoe9i96"


def _connect():
    conn = psycopg.connect(os.environ["SALTWATER_TEST_DATABASE_URL"])
    try:
        with conn.cursor() as cur:
            cur.execute(
                "SELECT branch_id FROM sw_test.environment_guard WHERE singleton=true"
            )
            row = cur.fetchone()
        if row is None or row[0] != EXPECTED_TEST_BRANCH_ID:
            raise RuntimeError("tester API is not connected to its approved isolated branch")
        return conn
    except Exception:
        conn.close()
        raise


def _required(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if not value:
        raise RuntimeError(f"Missing required tester API setting: {name}")
    return value


class AttemptLimiter:
    def __init__(self, maximum: int = 5, window_seconds: int = 600):
        self.maximum = maximum
        self.window_seconds = window_seconds
        self._attempts: OrderedDict[str, deque[float]] = OrderedDict()
        self._lock = Lock()

    def check(self, key: str) -> tuple[bool, int]:
        now = monotonic()
        with self._lock:
            bucket = self._attempts.setdefault(key, deque())
            while bucket and bucket[0] <= now - self.window_seconds:
                bucket.popleft()
            if len(bucket) >= self.maximum:
                return False, max(1, int(bucket[0] + self.window_seconds - now + 0.999))
            return True, 0

    def fail(self, key: str) -> None:
        now = monotonic()
        with self._lock:
            bucket = self._attempts.setdefault(key, deque())
            while bucket and bucket[0] <= now - self.window_seconds:
                bucket.popleft()
            bucket.append(now)

    def reset(self, key: str) -> None:
        with self._lock:
            self._attempts.pop(key, None)


limiter = AttemptLimiter()
USERNAME = re.compile(r"^[a-z0-9][a-z0-9._-]{2,31}$")
PASSWORD_N = 2**14
PASSWORD_R = 8
PASSWORD_P = 1


class RegisterRequest(BaseModel):
    invitation_token: str = Field(min_length=32, max_length=128)
    username: str = Field(min_length=3, max_length=32)
    display_name: str = Field(min_length=1, max_length=80)
    password: str = Field(min_length=12, max_length=256)


class SignInRequest(BaseModel):
    username: str = Field(min_length=3, max_length=32)
    password: str = Field(min_length=1, max_length=256)


class CommandRequest(BaseModel):
    command_text: str = Field(min_length=1, max_length=256)


class InvitationRequest(BaseModel):
    lifetime_hours: int = Field(default=24, ge=1, le=168)


class DisableTesterRequest(BaseModel):
    username: str = Field(min_length=3, max_length=32)


def _password_hash(password: str, salt: bytes) -> bytes:
    return hashlib.scrypt(
        password.encode("utf-8"), salt=salt, n=PASSWORD_N,
        r=PASSWORD_R, p=PASSWORD_P, dklen=32,
    )


def _audit(cur, *, principal_id, session_id, action: str, resource: str,
           purpose: str, reason: str, policy_version: str, at=None) -> None:
    PostgresAuditSink.append_in_transaction(
        cur,
        SecurityAuditRecord(
            principal_id=principal_id,
            session_id=session_id,
            action=action,
            resource=resource,
            purpose=purpose,
            allowed=True,
            reason=reason,
            policy_version=policy_version,
            decided_at=at or datetime.now(timezone.utc),
        ),
    )


def _bearer(authorization: str | None) -> str:
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Tester session unavailable.")
    credential = authorization[7:].strip()
    if not credential or len(credential) > 512:
        raise HTTPException(status_code=401, detail="Tester session unavailable.")
    return credential


def _tester_session(credential: str):
    verified = PostgresSessionVerifier(_connect).verify(credential)
    if (
        verified is None
        or verified.principal_kind != PrincipalKind.TEST
        or verified.principal_status.value != "active"
        or verified.session_status.value != "active"
    ):
        raise HTTPException(status_code=401, detail="Tester session unavailable.")
    return verified


verifier = PostgresSessionVerifier(_connect)
authorization = AuthorizationService(
    verifier, PostgresAuditSink(_connect), PostgresGrantProvider(_connect)
)
runtime = PostgresPlayerCommandRuntime(
    _connect,
    verifier,
    authorization,
    allow_test_principals=True,
    context_resolver=PostgresTesterPlayerContextResolver(_connect),
)

app = FastAPI(title="Saltwater Tester API", docs_url=None, redoc_url=None)
allowed_origin = os.environ.get(
    "SALTWATER_TESTER_ALLOWED_ORIGIN", "https://saltwater-player-website.onrender.com"
).strip()
app.add_middleware(
    CORSMiddleware,
    allow_origins=[allowed_origin],
    allow_credentials=False,
    allow_methods=["GET", "POST", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type", "Accept", "X-Tester-Admin-Key"],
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
    # Do not expose branch identifiers, database names or credentials.
    return {"ok": True, "service": "saltwater-tester-api", "environment": "isolated-test"}


@app.post("/api/tester/admin/invitations")
def create_invitation(
    payload: InvitationRequest,
    x_tester_admin_key: str | None = Header(default=None),
):
    try:
        expected = _required("SALTWATER_TESTER_ADMIN_KEY")
    except RuntimeError:
        raise HTTPException(status_code=503, detail="Tester administration unavailable.")
    if not x_tester_admin_key or not hmac.compare_digest(x_tester_admin_key, expected):
        raise HTTPException(status_code=401, detail="Tester administration denied.")

    token = secrets.token_urlsafe(36)
    digest = hashlib.sha256(token.encode("utf-8")).digest()
    now = datetime.now(timezone.utc)
    invitation_id = uuid4()
    with _connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                INSERT INTO sw_test.invitation
                  (invitation_id,token_digest,created_at,expires_at)
                VALUES (%s,%s,%s,%s)
                """,
                (invitation_id, digest, now, now + timedelta(hours=payload.lifetime_hours)),
            )
    # The raw token is returned once and is never stored.
    return {
        "ok": True,
        "invitation_id": str(invitation_id),
        "invitation_token": token,
        "expires_at": (now + timedelta(hours=payload.lifetime_hours)).isoformat(),
    }


@app.post("/api/tester/admin/disable")
def disable_tester(
    payload: DisableTesterRequest,
    x_tester_admin_key: str | None = Header(default=None),
):
    try:
        expected = _required("SALTWATER_TESTER_ADMIN_KEY")
    except RuntimeError:
        raise HTTPException(status_code=503, detail="Tester administration unavailable.")
    if not x_tester_admin_key or not hmac.compare_digest(x_tester_admin_key, expected):
        raise HTTPException(status_code=401, detail="Tester administration denied.")
    username = payload.username.strip().lower()
    if not USERNAME.fullmatch(username):
        raise HTTPException(status_code=422, detail="Enter a valid tester username.")

    now = datetime.now(timezone.utc)
    try:
        with _connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT principal_id FROM sw_test.tester_account WHERE username=%s FOR UPDATE",
                    (username,),
                )
                row = cur.fetchone()
                if row is None:
                    raise HTTPException(status_code=404, detail="Tester account not found.")
                principal_id = row[0]
                cur.execute(
                    """
                    UPDATE sw_test.tester_account
                    SET status='disabled',updated_at=%s
                    WHERE principal_id=%s AND status<>'disabled'
                    RETURNING tester_id
                    """,
                    (now, principal_id),
                )
                changed = cur.fetchone()
                cur.execute(
                    """
                    UPDATE sw_auth.principal
                    SET status='disabled',updated_at=%s
                    WHERE principal_id=%s AND status<>'disabled'
                    """,
                    (now, principal_id),
                )
                cur.execute(
                    """
                    UPDATE sw_auth.session
                    SET status='revoked',revoked_at=%s
                    WHERE principal_id=%s AND status IN ('active','restricted')
                    RETURNING session_id
                    """,
                    (now, principal_id),
                )
                revoked = len(cur.fetchall())
                cur.execute(
                    """
                    INSERT INTO sw_auth.audit
                      (decided_at,principal_id,session_id,action,resource,purpose,
                       allowed,reason,policy_version)
                    SELECT %s,NULL,NULL,'tester.account.disable',%s,
                           'tester_account_administration',true,
                           'owner_admin_key_authorized',policy_version
                    FROM sw_auth.policy_version WHERE active=true
                    """,
                    (now, "tester:" + username),
                )
        return {"ok": True, "disabled": changed is not None, "revoked_sessions": revoked}
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=503, detail="Tester account administration unavailable.")


@app.post("/api/tester/register")
def register(payload: RegisterRequest, request: Request):
    client_key = request.client.host if request.client else "unknown-client"
    permitted, retry_after = limiter.check(client_key)
    if not permitted:
        raise HTTPException(
            status_code=429,
            detail="Too many registration attempts. Try again later.",
            headers={"Retry-After": str(retry_after)},
        )
    username = payload.username.strip().lower()
    display_name = payload.display_name.strip()
    if not USERNAME.fullmatch(username) or not display_name:
        limiter.fail(client_key)
        raise HTTPException(status_code=422, detail="Enter a valid username and display name.")
    if payload.password.strip() != payload.password:
        raise HTTPException(status_code=422, detail="Password cannot start or end with whitespace.")

    invitation_digest = hashlib.sha256(payload.invitation_token.encode("utf-8")).digest()
    salt = secrets.token_bytes(16)
    password_digest = _password_hash(payload.password, salt)
    now = datetime.now(timezone.utc)
    principal_id = uuid4()
    tester_id = uuid4()

    try:
        with _connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    SELECT invitation_id,expires_at,redeemed_at
                    FROM sw_test.invitation
                    WHERE token_digest=%s
                    FOR UPDATE
                    """,
                    (invitation_digest,),
                )
                invitation = cur.fetchone()
                if (
                    invitation is None
                    or invitation[2] is not None
                    or invitation[1] <= now
                ):
                    limiter.fail(client_key)
                    raise HTTPException(status_code=400, detail="Invitation is invalid or expired.")

                cur.execute(
                    """
                    SELECT player_id,person_id
                    FROM sw_player.identity_binding
                    ORDER BY binding_id
                    LIMIT 1
                    """
                )
                actor = cur.fetchone()
                if actor is None:
                    raise RuntimeError("isolated test-world character binding is unavailable")
                player_id, person_id = actor

                cur.execute(
                    """
                    INSERT INTO sw_auth.principal
                      (principal_id,issuer,subject,principal_kind,status,person_id)
                    VALUES (%s,'saltwater-test',%s,'test','active',%s)
                    """,
                    (principal_id, "tester:" + username, person_id),
                )
                cur.execute(
                    """
                    INSERT INTO sw_auth.principal_role(principal_id,role_code)
                    VALUES (%s,'tester')
                    """,
                    (principal_id,),
                )
                cur.execute(
                    """
                    INSERT INTO sw_test.tester_account
                      (tester_id,principal_id,username,display_name,password_salt,password_hash)
                    VALUES (%s,%s,%s,%s,%s,%s)
                    """,
                    (tester_id, principal_id, username, display_name, salt, password_digest),
                )
                cur.execute(
                    """
                    INSERT INTO sw_test.actor_binding(principal_id,player_id,person_id)
                    VALUES (%s,%s,%s)
                    """,
                    (principal_id, player_id, person_id),
                )
                cur.execute(
                    """
                    UPDATE sw_test.invitation
                    SET redeemed_at=%s,redeemed_by=%s
                    WHERE invitation_id=%s AND redeemed_at IS NULL
                    """,
                    (now, principal_id, invitation[0]),
                )
                issued = PostgresSessionLifecycle.issue_in_transaction(
                    cur, principal_id, active_person_id=int(person_id), now=now
                )
                _audit(
                    cur, principal_id=principal_id, session_id=issued.session_id,
                    action="tester.register", resource="tester:" + username,
                    purpose="tester_account_registration", reason="invitation_redeemed",
                    policy_version=issued.policy_version, at=now,
                )
        limiter.reset(client_key)
        return {
            "ok": True,
            "credential": issued.credential,
            "expires_at": issued.expires_at.isoformat(),
            "tester": {"username": username, "display_name": display_name},
            "environment": "isolated-test",
        }
    except HTTPException:
        raise
    except Exception as exc:
        # Log only safe diagnostics. Never log passwords, invitation tokens,
        # bearer credentials, connection strings, or request bodies.
        logging.getLogger("saltwater.tester").exception(
            "Tester registration failed: type=%s sqlstate=%s constraint=%s",
            type(exc).__name__,
            getattr(exc, "sqlstate", None),
            getattr(getattr(exc, "diag", None), "constraint_name", None),
        )
        limiter.fail(client_key)
        raise HTTPException(status_code=503, detail="Tester registration unavailable.")


@app.post("/api/tester/sign-in")
def sign_in(payload: SignInRequest, request: Request):
    client_key = request.client.host if request.client else "unknown-client"
    permitted, retry_after = limiter.check(client_key)
    if not permitted:
        raise HTTPException(
            status_code=429,
            detail="Too many sign-in attempts. Try again later.",
            headers={"Retry-After": str(retry_after)},
        )
    username = payload.username.strip().lower()
    with _connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT account.tester_id,account.principal_id,account.display_name,
                       account.password_salt,account.password_hash,account.status,
                       principal.status
                FROM sw_test.tester_account account
                JOIN sw_auth.principal principal
                  ON principal.principal_id=account.principal_id
                WHERE account.username=%s
                """,
                (username,),
            )
            row = cur.fetchone()

    salt = row[3] if row else bytes(16)
    expected_hash = row[4] if row else bytes(32)
    actual_hash = _password_hash(payload.password, salt)
    valid = hmac.compare_digest(actual_hash, expected_hash)
    if (
        not valid or row is None or row[5] != "active" or row[6] != "active"
        or not USERNAME.fullmatch(username)
    ):
        limiter.fail(client_key)
        raise HTTPException(status_code=401, detail="Tester sign-in failed.")

    now = datetime.now(timezone.utc)
    try:
        with _connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "UPDATE sw_test.tester_account SET last_login_at=%s,updated_at=%s WHERE tester_id=%s",
                    (now, now, row[0]),
                )
                issued = PostgresSessionLifecycle.issue_in_transaction(
                    cur, row[1], active_person_id=_tester_person_id(cur, row[1]), now=now
                )
                _audit(
                    cur, principal_id=row[1], session_id=issued.session_id,
                    action="tester.session.login", resource="tester:" + username,
                    purpose="tester_sign_in", reason="password_verified",
                    policy_version=issued.policy_version, at=now,
                )
        limiter.reset(client_key)
        return {
            "ok": True,
            "credential": issued.credential,
            "expires_at": issued.expires_at.isoformat(),
            "tester": {"username": username, "display_name": row[2]},
            "environment": "isolated-test",
        }
    except Exception:
        raise HTTPException(status_code=503, detail="Tester session unavailable.")


def _tester_person_id(cur, principal_id: UUID) -> int:
    cur.execute(
        "SELECT person_id FROM sw_test.actor_binding WHERE principal_id=%s",
        (principal_id,),
    )
    row = cur.fetchone()
    if row is None:
        raise RuntimeError("tester character binding is unavailable")
    return int(row[0])


@app.get("/api/tester/me")
def who_am_i(authorization_header: str | None = Header(default=None, alias="Authorization")):
    credential = _bearer(authorization_header)
    verified = _tester_session(credential)
    with _connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                "SELECT username,display_name FROM sw_test.tester_account WHERE principal_id=%s AND status='active'",
                (verified.principal_id,),
            )
            row = cur.fetchone()
    if row is None:
        raise HTTPException(status_code=401, detail="Tester session unavailable.")
    return {"ok": True, "tester": {"username": row[0], "display_name": row[1]}, "environment": "isolated-test"}


@app.post("/api/tester/command")
def tester_command(
    payload: CommandRequest,
    authorization_header: str | None = Header(default=None, alias="Authorization"),
):
    credential = _bearer(authorization_header)
    verified = _tester_session(credential)
    result = runtime.execute(credential, payload.command_text)
    return {
        "ok": bool(result.ok),
        "message": result.message,
        "quit_requested": bool(getattr(result, "quit_requested", False)),
        "tester_principal_id": str(verified.principal_id),
        "environment": "isolated-test",
    }


@app.post("/api/tester/logout")
def tester_logout(authorization_header: str | None = Header(default=None, alias="Authorization")):
    credential = _bearer(authorization_header)
    verified = _tester_session(credential)
    now = datetime.now(timezone.utc)
    with _connect() as conn:
        with conn.cursor() as cur:
            revoked = PostgresSessionLifecycle.revoke_in_transaction(
                cur, verified.session_id, principal_id=verified.principal_id, now=now
            )
            if not revoked:
                raise HTTPException(status_code=401, detail="Tester session unavailable.")
            _audit(
                cur, principal_id=verified.principal_id, session_id=verified.session_id,
                action="tester.session.logout", resource=f"session:{verified.session_id}",
                purpose="tester_logout", reason="tester_session_revoked",
                policy_version=verified.policy_version, at=now,
            )
    return {"ok": True}
