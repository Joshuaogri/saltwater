"""Small standalone API host for the single-player Saltwater runtime.

The game runtime, authorization gateway and trusted host adapter remain the
existing implementations. Only the HTTP hosting layer is added here.
"""
from __future__ import annotations

import base64
import hashlib
import hmac
import json
import os
import re
import secrets
from html import escape as html_escape
from urllib.parse import parse_qs, urlencode, urlsplit
from contextlib import asynccontextmanager
from collections import OrderedDict, deque
from datetime import date, datetime, timedelta, timezone
from threading import Lock
from time import monotonic
from uuid import UUID
import logging

import psycopg
from fastapi import FastAPI, Header, HTTPException, Request, Response
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field
from mcp.server.fastmcp import Context, FastMCP
from mcp.types import CallToolResult, TextContent
from mcp.server.transport_security import TransportSecuritySettings

from runtime.player_activation import (
    PostgresPlayerActivationService,
    PostgresStandalonePlayerBootstrapService,
)
from runtime.player_command_runtime import PostgresPlayerCommandRuntime, PostgresPlayerContextResolver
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
from runtime.security import AuthorizationService, SecurityAuditRecord, PrincipalKind, PrincipalStatus, SessionStatus
from runtime.bp36_postgres_authorization import create_bp36_postgres_authorizer
from runtime.bp38_record_store import PostgresRecordStore
from runtime.academy_recruitment import (
    academy_application_record_references, initial_academy_review_fields,
)
from runtime.bp13_classification_service import (
    PostgresBP13ClassificationService, BP13ClassificationServiceError,
)
from runtime.bp14_crime_candidate_provider import PostgresBP14CrimeCandidateProvider
from runtime.bp16_npc_director_providers import PostgresBP16NPCDirectorProviders


logger = logging.getLogger(__name__)


def _oauth_database_target() -> tuple[str, str]:
    """Return only non-secret connection target fields for OAuth diagnostics."""
    parsed = urlsplit(os.environ.get("SALTWATER_RUNTIME_DATABASE_URL", ""))
    return parsed.hostname or "unavailable", parsed.path.lstrip("/") or "unavailable"


def _connect():
    return psycopg.connect(os.environ["SALTWATER_RUNTIME_DATABASE_URL"])


def _required(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if not value:
        raise RuntimeError(f"Missing required server setting: {name}")
    return value


class InProcessAttemptLimiter:
    """Bound failed sign-in attempts per client address within one API process.

    This is a local defence-in-depth control, not a substitute for a shared
    limiter at the edge when the API runs multiple workers or instances.
    """

    def __init__(self, *, max_attempts: int = 5, window_seconds: int = 600):
        if type(max_attempts) is not int or max_attempts < 1:
            raise ValueError("max_attempts must be a positive integer")
        if type(window_seconds) is not int or window_seconds < 1:
            raise ValueError("window_seconds must be a positive integer")
        self.max_attempts = max_attempts
        self.window_seconds = window_seconds
        self._attempts: OrderedDict[str, deque[float]] = OrderedDict()
        self._lock = Lock()

    def _bucket(self, key: str) -> deque[float]:
        bucket = self._attempts.get(key)
        if bucket is None:
            if len(self._attempts) >= 4096:
                self._attempts.popitem(last=False)
            bucket = deque()
            self._attempts[key] = bucket
        else:
            self._attempts.move_to_end(key)
        return bucket

    def check(self, key: str, *, now: float | None = None) -> tuple[bool, int]:
        if not isinstance(key, str) or not key.strip() or len(key) > 128:
            raise ValueError("a bounded client key is required")
        at = monotonic() if now is None else now
        with self._lock:
            attempts = self._bucket(key)
            cutoff = at - self.window_seconds
            while attempts and attempts[0] <= cutoff:
                attempts.popleft()
            if len(attempts) >= self.max_attempts:
                return False, max(1, int(attempts[0] + self.window_seconds - at + 0.999))
            return True, 0

    def record_failure(self, key: str, *, now: float | None = None) -> None:
        at = monotonic() if now is None else now
        with self._lock:
            attempts = self._attempts.setdefault(key, deque())
            cutoff = at - self.window_seconds
            while attempts and attempts[0] <= cutoff:
                attempts.popleft()
            attempts.append(at)

    def reset(self, key: str) -> None:
        with self._lock:
            self._attempts.pop(key, None)


player_sign_in_limiter = InProcessAttemptLimiter()


class SignInRequest(BaseModel):
    access_key: str = Field(min_length=13, max_length=256)


class PlayerCommandRequest(BaseModel):
    command_text: str = Field(min_length=1, max_length=256)
    request_reference: str | None = Field(default=None, min_length=1, max_length=128)


class BP13ClassificationRequest(BaseModel):
    decision_ref: str = Field(min_length=1, max_length=128)
    category_code: str | None = Field(default=None, max_length=64)
    family_code: str | None = Field(default=None, max_length=64)
    status: str = Field(default="PROVISIONAL", min_length=1, max_length=16)
    reason: str = Field(min_length=1, max_length=2000)
    supersedes_decision_ref: str | None = Field(default=None, min_length=1, max_length=128)




class RecruitApplicationRequest(BaseModel):
    given_name: str = Field(min_length=1, max_length=80)
    middle_name: str | None = Field(default=None, max_length=80)
    family_name: str = Field(min_length=1, max_length=80)
    date_of_birth: str = Field(min_length=10, max_length=10)
    email: str = Field(min_length=3, max_length=254)
    phone: str = Field(min_length=5, max_length=40)
    address_line_1: str = Field(min_length=2, max_length=160)
    address_line_2: str | None = Field(default=None, max_length=160)
    city: str = Field(min_length=1, max_length=80)
    state: str = Field(min_length=2, max_length=80)
    postal_code: str = Field(min_length=3, max_length=20)
    education: str = Field(min_length=2, max_length=3000)
    employment_history: str = Field(min_length=2, max_length=5000)
    certifications: str = Field(default="", max_length=2000)
    references: str = Field(default="", max_length=2000)
    cv_text: str = Field(default="", max_length=14000)
    motivation: str = Field(min_length=20, max_length=1800)
    communication_style: str = Field(min_length=10, max_length=1200)
    teamwork: str = Field(min_length=10, max_length=1200)
    learning_style: str = Field(min_length=10, max_length=1200)
    response_to_feedback: str = Field(min_length=10, max_length=1200)
    responsibility_example: str = Field(min_length=10, max_length=1500)
    role_interests: list[str] = Field(min_length=1, max_length=8)
    judgement_scenario: str = Field(min_length=20, max_length=1800)
    ethics_scenario: str = Field(min_length=20, max_length=1800)
    written_communication: str = Field(min_length=30, max_length=1800)
    declaration_confirmed: bool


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
    bp16_npc_director = PostgresBP16NPCDirectorProviders(connect)
    runtime = PostgresPlayerCommandRuntime(
        connect, verifier, authorization,
        npc_investigation_proposal_provider=bp16_npc_director.next_assignment,
        npc_investigation_context_provider=bp16_npc_director.director_context,
        npc_investigation_task_action_provider=bp16_npc_director.next_task_action,
        bp14_crime_candidate_provider=PostgresBP14CrimeCandidateProvider(connect),
    )
    return TrustedPlayerHostAdapter(_BearerCredentialProvider(), runtime)


def _issue_player_session():
    """Issue a session for the configured player, standalone until accepted."""
    player_id = UUID(_required("SALTWATER_PLAYER_ID"))
    principal_id = UUID(_required("SALTWATER_PLAYER_PRINCIPAL_ID"))
    with _connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """SELECT person_id FROM sw_auth.principal
                   WHERE principal_id=%s AND principal_kind='player'
                     AND status='active'""",
                (principal_id,),
            )
            principal = cur.fetchone()
            cur.execute(
                "SELECT to_regprocedure('sw_auth.register_standalone_player(uuid,uuid,text)') IS NOT NULL"
            )
            standalone_ready = bool(cur.fetchone()[0])
            cur.execute("SELECT to_regclass('sw_player.identity_binding') IS NOT NULL")
            legacy_ready = bool(cur.fetchone()[0])
            binding = None
            if legacy_ready:
                cur.execute(
                    """SELECT person_id FROM sw_player.identity_binding
                       WHERE player_id=%s AND principal_id=%s""",
                    (player_id, principal_id),
                )
                binding = cur.fetchone()
    if standalone_ready and (principal is None or principal[0] is None):
        return PostgresStandalonePlayerBootstrapService(_connect).bootstrap(
            principal_id, player_id, display_name="Winnersroadmap"
        ).session
    if principal is not None and principal[0] is not None:
        return PostgresSessionLifecycle(_connect).issue(principal_id, active_person_id=int(principal[0]))
    if binding is not None:
        return PostgresSessionLifecycle(_connect).issue(principal_id, active_person_id=int(binding[0]))
    if not standalone_ready:
        return PostgresPlayerActivationService(_connect).activate(principal_id, player_id).session
    raise RuntimeError("standalone player identity could not be resolved")


mcp_transport_security = TransportSecuritySettings(
    allowed_hosts=[
        "saltwater-player-api.onrender.com",
        "saltwater-player-api.onrender.com:443",
        "saltwater-player-api.vercel.app",
        "saltwater-player-api.vercel.app:443",
        "testserver",
    ],
    allowed_origins=["https://chatgpt.com", "https://chat.openai.com"],
)
mcp_server = FastMCP(
    "Saltwater Player Bridge",
    stateless_http=True,
    json_response=True,
    streamable_http_path="/",
    transport_security=mcp_transport_security,
)


@mcp_server.tool(
    name="saltwater_command",
    description=(
        "Execute one Saltwater player command through the existing authenticated "
        "player runtime. Commands are limited to the configured player and retain "
        "the game's normal authorization and audit checks."
    ),
    meta={"securitySchemes": [{"type": "oauth2", "scopes": ["mcp"]}]},
    structured_output=False,
)
def saltwater_command(command_text: str, ctx: Context) -> CallToolResult:
    """Execute one player command after validating the MCP bearer credential."""
    request = None
    try:
        request = ctx.request_context.request
    except (AttributeError, ValueError):
        pass

    authorization = request.headers.get("authorization", "") if request is not None else ""
    supplied = authorization[7:].strip() if authorization.startswith("Bearer ") else ""
    if not supplied:
        return _mcp_auth_required_result()

    client_key = request.client.host if request and request.client else "unknown-client"
    limiter_key = f"mcp:{client_key}"
    permitted, _retry_after = player_sign_in_limiter.check(limiter_key)
    if not permitted:
        return _mcp_auth_required_result()

    expected = os.environ.get("SALTWATER_PLAYER_ACCESS_KEY", "").strip()
    legacy_key_valid = (
        len(expected) >= 13
        and hmac.compare_digest(supplied, expected)
    )
    verified_session = None
    if not legacy_key_valid:
        try:
            principal_id = UUID(_required("SALTWATER_PLAYER_PRINCIPAL_ID"))
            verified_session = PostgresSessionVerifier(_connect).verify(supplied)
            valid = (
                verified_session is not None
                and verified_session.principal_id == principal_id
                and verified_session.principal_status == PrincipalStatus.ACTIVE
                and verified_session.session_status == SessionStatus.ACTIVE
                and verified_session.expires_at > datetime.now(timezone.utc)
            )
        except Exception:
            valid = False
        if not valid:
            player_sign_in_limiter.record_failure(limiter_key)
            return _mcp_auth_required_result()

    player_sign_in_limiter.reset(limiter_key)
    if not isinstance(command_text, str) or not command_text.strip() or len(command_text) > 256:
        return CallToolResult(
            content=[TextContent(type="text", text="Command rejected: enter one valid Saltwater command.")],
            isError=True,
        )
    try:
        command = HostCommandRequest(command_text)
        # Reuse a verified bearer session; only the legacy access-key path
        # bootstraps a new session. This prevents one new DB session per command.
        credential = supplied if verified_session is not None else _issue_player_session().credential
        context = TrustedHostContext(
            host_session_ref=credential,
            expires_at=datetime.now(timezone.utc) + timedelta(minutes=2),
        )
        result = _adapter().execute(context, command)
        prefix = "Saltwater: " if result.ok else "Command rejected: "
        return CallToolResult(
            content=[TextContent(type="text", text=prefix + str(result.message))],
            isError=not bool(result.ok),
        )
    except ValueError:
        return CallToolResult(
            content=[TextContent(type="text", text="Command rejected: enter one supported Saltwater command.")],
            isError=True,
        )
    except Exception:
        return CallToolResult(
            content=[TextContent(type="text", text="Command unavailable.")],
            isError=True,
        )


def _mcp_auth_required_result() -> CallToolResult:
    """Return the structured challenge ChatGPT uses to launch OAuth linking."""
    challenge = (
        f'Bearer resource_metadata="{OAUTH_ISSUER}/.well-known/oauth-protected-resource/mcp", '
        'error="invalid_token", '
        'error_description="Connect your Saltwater player account to continue."'
    )
    return CallToolResult(
        content=[TextContent(type="text", text="Authentication required. Connect Saltwater to continue.")],
        isError=True,
        _meta={"mcp/www_authenticate": [challenge]},
    )


@asynccontextmanager
async def _app_lifespan(_app):
    async with mcp_server.session_manager.run():
        yield


app = FastAPI(title="Saltwater Player API", docs_url=None, redoc_url=None, lifespan=_app_lifespan)
allowed_origin = os.environ.get(
    "SALTWATER_ALLOWED_ORIGIN", "https://joshuaogri.github.io"
).strip()
app.add_middleware(
    CORSMiddleware,
    allow_origins=[allowed_origin, "https://chatgpt.com", "https://chat.openai.com"],
    allow_credentials=False,
    allow_methods=["GET", "POST", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type", "Accept"],
)


app.mount("/mcp", mcp_server.streamable_http_app())


@app.middleware("http")
async def no_store_headers(request, call_next):
    response = await call_next(request)
    response.headers["Cache-Control"] = "no-store"
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["Referrer-Policy"] = "no-referrer"
    return response


OAUTH_ISSUER = "https://saltwater-player-api.vercel.app"
OAUTH_RESOURCE = "https://saltwater-player-api.vercel.app/mcp"
OAUTH_CLIENT_ID = "https://chatgpt.com/oauth/client.json"
OAUTH_REDIRECT_URI = "https://chatgpt.com/connector_platform_oauth_redirect"
OAUTH_SCOPE = "mcp"


def _oauth_b64(value: bytes) -> str:
    return base64.urlsafe_b64encode(value).rstrip(b"=").decode("ascii")


def _oauth_sign_ticket(payload: dict) -> str:
    key = _required("SALTWATER_PLAYER_ACCESS_KEY").encode("utf-8")
    body = _oauth_b64(json.dumps(payload, separators=(",", ":"), sort_keys=True).encode("utf-8"))
    signature = _oauth_b64(hmac.new(key, body.encode("ascii"), hashlib.sha256).digest())
    return body + "." + signature


def _oauth_read_ticket(ticket: str, *, stage: str) -> dict | None:
    if not isinstance(ticket, str) or len(ticket) > 8192 or ticket.count(".") != 1:
        return None
    body, signature = ticket.split(".", 1)
    key = _required("SALTWATER_PLAYER_ACCESS_KEY").encode("utf-8")
    expected = _oauth_b64(hmac.new(key, body.encode("ascii"), hashlib.sha256).digest())
    if not hmac.compare_digest(signature, expected):
        return None
    try:
        payload = json.loads(base64.urlsafe_b64decode(body + "=" * (-len(body) % 4)))
    except Exception:
        return None
    if not isinstance(payload, dict) or payload.get("stage") != stage:
        return None
    issued = payload.get("issued")
    if not isinstance(issued, int) or issued > int(datetime.now(timezone.utc).timestamp()) + 30:
        return None
    if int(datetime.now(timezone.utc).timestamp()) - issued > 600:
        return None
    return payload


def _oauth_client_is_allowed(client_id: str, redirect_uri: str) -> bool:
    # Pin both the ChatGPT CIMD identity and its stable callback. Do not accept
    # caller-supplied redirect hosts or fetch arbitrary client metadata URLs.
    return (
        client_id == OAUTH_CLIENT_ID
        and redirect_uri == OAUTH_REDIRECT_URI
    )


def _oauth_login_html(ticket: str, error: str = "") -> str:
    message = f'<p role="alert">{html_escape(error)}</p>' if error else ""
    safe_ticket = html_escape(ticket, quote=True)
    return (
        "<!doctype html><html lang='en'><meta charset='utf-8'>"
        "<meta name='viewport' content='width=device-width,initial-scale=1'>"
        "<title>Saltwater sign in</title><body style='font:16px system-ui;max-width:440px;margin:10vh auto;padding:24px'>"
        "<h1>Sign in to Saltwater</h1>"
        "<p>Use your Saltwater player access key to connect ChatGPT to your game.</p>"
        + message +
        "<form method='post' action='/oauth/login'>"
        f"<input type='hidden' name='ticket' value='{safe_ticket}'>"
        "<label for='access_key'>Player access key</label><br>"
        "<input id='access_key' name='access_key' type='password' required minlength='13' "
        "autocomplete='current-password' style='box-sizing:border-box;width:100%;padding:12px;margin:8px 0 16px'>"
        "<button type='submit' style='padding:12px 20px'>Continue</button></form>"
        "</body></html>"
    )


def _oauth_consent_html(ticket: str) -> str:
    safe_ticket = html_escape(ticket, quote=True)
    return (
        "<!doctype html><html lang='en'><meta charset='utf-8'>"
        "<meta name='viewport' content='width=device-width,initial-scale=1'>"
        "<title>Saltwater consent</title><body style='font:16px system-ui;max-width:440px;margin:10vh auto;padding:24px'>"
        "<h1>Allow ChatGPT to connect?</h1>"
        "<p>ChatGPT will be able to send commands to your Saltwater player account and receive the game responses.</p>"
        "<p>This connection uses your existing player identity. Saltwater remains the authority for game permissions.</p>"
        "<form method='post' action='/oauth/consent' accept-charset='UTF-8'>"
        f"<input type='hidden' name='ticket' value='{safe_ticket}'>"
        "<button name='decision' value='approve' type='submit' style='padding:12px 20px'>Approve</button> "
        "<button name='decision' value='deny' type='submit'>Cancel</button>"
        "</form></body></html>"
    )


def _oauth_form(body: bytes) -> dict[str, str]:
    if len(body) > 16384:
        raise ValueError("OAuth form is too large")
    parsed = parse_qs(body.decode("utf-8", errors="strict"), keep_blank_values=True, max_num_fields=32)
    return {key: values[-1] for key, values in parsed.items() if values}


@app.get("/.well-known/oauth-protected-resource/mcp")
def oauth_protected_resource():
    return {
        "resource": OAUTH_RESOURCE,
        "authorization_servers": [OAUTH_ISSUER],
        "bearer_methods_supported": ["header"],
        "scopes_supported": [OAUTH_SCOPE],
    }


@app.get("/.well-known/oauth-authorization-server")
def oauth_authorization_server():
    return {
        "issuer": OAUTH_ISSUER,
        "authorization_endpoint": OAUTH_ISSUER + "/oauth/authorize",
        "token_endpoint": OAUTH_ISSUER + "/oauth/token",
        "response_types_supported": ["code"],
        "response_modes_supported": ["query"],
        "grant_types_supported": ["authorization_code"],
        "token_endpoint_auth_methods_supported": ["none"],
        "code_challenge_methods_supported": ["S256"],
        "scopes_supported": [OAUTH_SCOPE],
        "client_id_metadata_document_supported": True,
        "authorization_response_iss_parameter_supported": True,
    }


@app.get("/oauth/authorize")
def oauth_authorize(
    response_type: str,
    client_id: str,
    redirect_uri: str,
    state: str,
    code_challenge: str,
    code_challenge_method: str = "S256",
    resource: str = OAUTH_RESOURCE,
    scope: str = OAUTH_SCOPE,
):
    if (
        response_type != "code"
        or not _oauth_client_is_allowed(client_id, redirect_uri)
        or resource != OAUTH_RESOURCE
        or scope != OAUTH_SCOPE
        or code_challenge_method != "S256"
        or not re.fullmatch(r"[A-Za-z0-9_-]{43}", code_challenge or "")
        or not state
        or len(state) > 512
    ):
        raise HTTPException(status_code=400, detail="Invalid OAuth authorization request.")
    ticket = _oauth_sign_ticket({
        "stage": "login", "client_id": client_id, "redirect_uri": redirect_uri,
        "state": state, "challenge": code_challenge, "resource": resource,
        "scope": scope, "issued": int(datetime.now(timezone.utc).timestamp()),
    })
    return Response(
        content=_oauth_login_html(ticket),
        media_type="text/html",
        headers={"Cache-Control": "no-store", "Content-Security-Policy": "default-src 'none'; form-action 'self'; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'"},
    )


@app.post("/oauth/login")
async def oauth_login(request: Request):
    client_key = request.client.host if request.client else "unknown-client"
    limiter_key = f"oauth:{client_key}"
    permitted, retry_after = player_sign_in_limiter.check(limiter_key)
    if not permitted:
        raise HTTPException(
            status_code=429, detail="Too many sign-in attempts. Try again later.",
            headers={"Retry-After": str(retry_after)},
        )
    try:
        form = _oauth_form(await request.body())
        ticket = form.get("ticket", "")
        payload = _oauth_read_ticket(ticket, stage="login")
        supplied = form.get("access_key", "")
        expected = _required("SALTWATER_PLAYER_ACCESS_KEY")
    except Exception:
        raise HTTPException(status_code=400, detail="Invalid sign-in request.")
    if payload is None or not supplied or len(supplied) > 256 or not hmac.compare_digest(supplied, expected):
        player_sign_in_limiter.record_failure(limiter_key)
        return Response(
            content=_oauth_login_html(ticket, "Sign-in failed. Check the player access key and try again."),
            status_code=401,
            media_type="text/html",
            headers={"Cache-Control": "no-store"},
        )
    player_sign_in_limiter.reset(limiter_key)
    payload["stage"] = "consent"
    payload["issued"] = int(datetime.now(timezone.utc).timestamp())
    consent_ticket = _oauth_sign_ticket(payload)
    return Response(
        content=_oauth_consent_html(consent_ticket),
        media_type="text/html",
        headers={"Cache-Control": "no-store", "Content-Security-Policy": "default-src 'none'; form-action 'self'; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'"},
    )


@app.post("/oauth/consent")
async def oauth_consent(request: Request):
    try:
        form = _oauth_form(await request.body())
        payload = _oauth_read_ticket(form.get("ticket", ""), stage="consent")
    except Exception:
        payload = None
        form = {}
    if payload is None:
        raise HTTPException(status_code=400, detail="Consent session expired. Restart sign-in.")
    redirect_uri = payload.get("redirect_uri", "")
    if not _oauth_client_is_allowed(payload.get("client_id", ""), redirect_uri):
        raise HTTPException(status_code=400, detail="OAuth client is not allowed.")
    if form.get("decision") != "approve":
        target = redirect_uri + "?" + urlencode({
            "error": "access_denied", "state": payload["state"], "iss": OAUTH_ISSUER,
        })
        from fastapi.responses import RedirectResponse
        return RedirectResponse(target, status_code=303)
    try:
        code = secrets.token_urlsafe(32)
        digest = hashlib.sha256(code.encode("utf-8")).digest()
        principal_id = UUID(_required("SALTWATER_PLAYER_PRINCIPAL_ID"))
        now = datetime.now(timezone.utc)
        with _connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    INSERT INTO sw_auth.oauth_authorization_code
                      (code_digest, client_id, redirect_uri, code_challenge,
                       code_challenge_method, resource, scope, principal_id,
                       issued_at, expires_at)
                    VALUES (%s,%s,%s,%s,'S256',%s,%s,%s,%s,%s)
                    """,
                    (
                        digest, payload["client_id"], redirect_uri, payload["challenge"],
                        payload["resource"], payload["scope"], principal_id,
                        now, now + timedelta(minutes=5),
                    ),
                )
        target = redirect_uri + "?" + urlencode({
            "code": code, "state": payload["state"], "iss": OAUTH_ISSUER,
        })
        from fastapi.responses import RedirectResponse
        return RedirectResponse(target, status_code=303, headers={"Cache-Control": "no-store"})
    except Exception as exc:
        db_host, db_name = _oauth_database_target()
        logger.error(
            "OAuth consent code persistence failed (error_type=%s, sqlstate=%s, db_host=%s, db_name=%s)",
            type(exc).__name__, getattr(exc, "sqlstate", None), db_host, db_name,
        )
        raise HTTPException(status_code=503, detail="Saltwater authorization is temporarily unavailable.")


@app.post("/oauth/token")
async def oauth_token(request: Request):
    try:
        form = _oauth_form(await request.body())
    except Exception:
        raise HTTPException(status_code=400, detail="Invalid token request.")
    if (
        form.get("grant_type") != "authorization_code"
        or form.get("client_id") != OAUTH_CLIENT_ID
        or form.get("redirect_uri") != OAUTH_REDIRECT_URI
        or form.get("resource") != OAUTH_RESOURCE
    ):
        raise HTTPException(status_code=400, detail="Invalid OAuth token request.")
    code = form.get("code", "")
    verifier = form.get("code_verifier", "")
    if not (8 <= len(code) <= 256 and re.fullmatch(r"[A-Za-z0-9._~-]{43,128}", verifier or "")):
        raise HTTPException(status_code=400, detail="Invalid authorization code or PKCE verifier.")
    challenge = _oauth_b64(hashlib.sha256(verifier.encode("ascii")).digest())
    digest = hashlib.sha256(code.encode("utf-8")).digest()
    try:
        principal_id = UUID(_required("SALTWATER_PLAYER_PRINCIPAL_ID"))
        lifecycle = PostgresSessionLifecycle(_connect)
        with _connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    SELECT client_id, redirect_uri, code_challenge, resource,
                           scope, principal_id, expires_at, consumed_at
                    FROM sw_auth.oauth_authorization_code
                    WHERE code_digest=%s
                    FOR UPDATE
                    """,
                    (digest,),
                )
                row = cur.fetchone()
                now = datetime.now(timezone.utc)
                if row is None:
                    raise ValueError("authorization code not found")
                (stored_client, stored_redirect, stored_challenge, stored_resource,
                 stored_scope, stored_principal, expires_at, consumed_at) = row
                if (
                    consumed_at is not None or expires_at <= now
                    or stored_client != OAUTH_CLIENT_ID
                    or stored_redirect != OAUTH_REDIRECT_URI
                    or stored_resource != OAUTH_RESOURCE
                    or stored_scope != OAUTH_SCOPE
                    or UUID(str(stored_principal)) != principal_id
                    or not hmac.compare_digest(stored_challenge, challenge)
                ):
                    raise ValueError("authorization code invalid")
                cur.execute(
                    """SELECT person_id FROM sw_auth.principal
                       WHERE principal_id=%s AND principal_kind='player'
                         AND status='active'""",
                    (principal_id,),
                )
                principal = cur.fetchone()
                if principal is None:
                    raise RuntimeError("configured player principal is not registered")
                active_person_id = principal[0]
                if active_person_id is None and cur.execute(
                    "SELECT to_regclass('sw_player.identity_binding') IS NOT NULL"
                ).fetchone()[0]:
                    cur.execute(
                        """SELECT person_id FROM sw_player.identity_binding
                           WHERE player_id=%s AND principal_id=%s""",
                        (UUID(_required("SALTWATER_PLAYER_ID")), principal_id),
                    )
                    binding = cur.fetchone()
                    active_person_id = binding[0] if binding else None
                cur.execute(
                    """
                    UPDATE sw_auth.oauth_authorization_code
                    SET consumed_at=%s
                    WHERE code_digest=%s AND consumed_at IS NULL
                    """,
                    (now, digest),
                )
                if cur.rowcount != 1:
                    raise ValueError("authorization code already consumed")
                session = lifecycle.issue_in_transaction(
                    cur, principal_id,
                    active_person_id=int(active_person_id) if active_person_id is not None else None,
                    authentication_strength="strong", now=now,
                )
        return {
            "access_token": session.credential,
            "token_type": "Bearer",
            "expires_in": max(1, int((session.expires_at - now).total_seconds())),
            "scope": OAUTH_SCOPE,
        }
    except ValueError:
        raise HTTPException(status_code=400, detail="Authorization code is invalid, expired, or already used.")
    except Exception:
        raise HTTPException(status_code=503, detail="Saltwater token service is temporarily unavailable.")


@app.get("/health")
def health():
    return {"ok": True, "service": "saltwater-player-api"}


def _player_bootstrap_diagnostics(exc: BaseException) -> tuple[str, str]:
    """Return bounded exception type and PostgreSQL SQLSTATE only.

    Never include exception messages, connection details, credentials, or SQL
    parameters in authentication diagnostics.
    """
    chain: list[str] = []
    sqlstate = "none"
    current: BaseException | None = exc
    seen: set[int] = set()
    for _ in range(8):
        if current is None or id(current) in seen:
            break
        seen.add(id(current))
        chain.append(type(current).__name__)
        candidate = getattr(current, "sqlstate", None)
        if isinstance(candidate, str) and re.fullmatch(r"[0-9A-Z]{5}", candidate):
            sqlstate = candidate
        current = current.__cause__ or current.__context__
    return "->".join(chain) or "unknown", sqlstate


@app.post("/api/player/bootstrap")
def bootstrap(payload: SignInRequest, request: Request, response: Response):
    client_key = request.client.host if request.client else "unknown-client"
    permitted, retry_after = player_sign_in_limiter.check(client_key)
    if not permitted:
        raise HTTPException(
            status_code=429,
            detail="Too many sign-in attempts. Try again later.",
            headers={"Retry-After": str(retry_after)},
        )
    try:
        expected = _required("SALTWATER_PLAYER_ACCESS_KEY")
    except RuntimeError:
        logger.error("player bootstrap unavailable stage=missing_access_key")
        raise HTTPException(status_code=503, detail="Player session unavailable.")
    if len(expected) < 13:
        logger.error("player bootstrap unavailable stage=invalid_access_key_configuration")
        raise HTTPException(status_code=503, detail="Player session unavailable.")
    if not hmac.compare_digest(payload.access_key, expected):
        player_sign_in_limiter.record_failure(client_key)
        raise HTTPException(status_code=401, detail="Player sign-in failed.")
    player_sign_in_limiter.reset(client_key)

    try:
        session = _issue_player_session()
        return {
            "ok": True,
            "active": True,
            "credential": session.credential,
            "expires_at": session.expires_at.isoformat(),
            "player": "Winnersroadmap",
        }
    except HTTPException:
        raise
    except Exception as exc:
        exception_chain, postgres_sqlstate = _player_bootstrap_diagnostics(exc)
        logger.error(
            "player bootstrap unavailable stage=session_issue "
            "exception_chain=%s postgres_sqlstate=%s",
            exception_chain,
            postgres_sqlstate,
        )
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




@app.post("/api/player/recruit-application")
def submit_recruit_application(
    payload: RecruitApplicationRequest,
    authorization: str | None = Header(default=None),
):
    """Save the player's complete recruit application and candidate assessment
    into their single BP06 Personnel File, using BP38 append-only storage.
    """
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Sign in to the player session.")
    credential = authorization[7:].strip()
    if not credential or len(credential) > 512:
        raise HTTPException(status_code=401, detail="Sign in to the player session.")
    try:
        session = PostgresSessionVerifier(_connect).verify(credential)
        if session is None or session.principal_kind != PrincipalKind.PLAYER:
            raise HTTPException(status_code=401, detail="Player session unavailable.")
        if session.active_person_id is None:
            raise HTTPException(status_code=409, detail="Your standalone player account is not a police recruit. No canonical person or personnel file has been created.")
        context = PostgresPlayerContextResolver(_connect).resolve(
            session.principal_id, session.active_person_id
        )
        if context.profile.career_stage != "not_started":
            raise HTTPException(status_code=409, detail="A new recruit application is only available when no police career is active.")

        submitted_at = datetime.now(timezone.utc)
        if submitted_at.month != 1:
            raise HTTPException(status_code=409, detail="Recruit applications are closed. Applications reopen on January 1.")
        try:
            birth_date = date.fromisoformat(payload.date_of_birth)
        except ValueError:
            raise HTTPException(status_code=422, detail="Enter a valid date of birth.")
        if birth_date > submitted_at.date():
            raise HTTPException(status_code=422, detail="Date of birth cannot be in the future.")
        age = submitted_at.date().year - birth_date.year - (
            (submitted_at.date().month, submitted_at.date().day) < (birth_date.month, birth_date.day)
        )
        if age > 35:
            raise HTTPException(status_code=422, detail="Recruit applicants must be 35 or younger on the date of application.")
        if payload.declaration_confirmed is not True:
            raise HTTPException(status_code=422, detail="Confirm the applicant declaration before submitting.")
        allowed_roles = {
            "Patrol Officer", "Detective", "Traffic Officer", "Community Policing",
            "Crime Scene Investigator", "Dispatch", "Cybercrime", "Specialist Units",
        }
        if not payload.role_interests or any(role not in allowed_roles for role in payload.role_interests):
            raise HTTPException(status_code=422, detail="Select one or more recognised police role interests.")
        if len(payload.role_interests) != len(set(payload.role_interests)):
            raise HTTPException(status_code=422, detail="Duplicate role interests are not allowed.")

        player_id = context.profile.player_id
        person_id = context.person_id
        actor_ref = f"player:{session.principal_id}"
        def credential_for_player(ref: str):
            return credential if ref == actor_ref else None
        bp36_authorize = create_bp36_postgres_authorizer(_connect, credential_for_player)
        records = PostgresRecordStore(
            _connect,
            lambda actor, action, resource, purpose: bp36_authorize(
                "player", actor, action, resource, purpose
            ),
        )
        person_ref = f"person:{person_id}"
        existing = records.find_by_reference(person_ref, actor_ref=actor_ref)
        personnel_file = next(
            (item for item in existing
             if item.owner_domain == "police_personnel" and item.record_type == "personnel.file"),
            None,
        )
        application_year = submitted_at.year
        if personnel_file:
            prior_payload = personnel_file.payload()
            prior_applications = list(prior_payload.get("applications", []))
            prior_application = next(
                (item for item in prior_applications
                 if item.get("recruitment_year") == application_year),
                None,
            )
            if prior_application is not None:
                # A retry after a partial API failure must finish the intake link,
                # not create a second application or a second Personnel File.
                # The durable queue marker and unique application reference live
                # on this same Personnel File; no separate applicant register exists.
                existing_application_id = f"recruit-application:{player_id}:{application_year}"
                expected_references = academy_application_record_references(
                    person_ref, existing_application_id, personnel_file.references,
                )
                needs_metadata = not prior_application.get("academy_application_id")
                needs_queue_reference = not set(expected_references).issubset(
                    set(personnel_file.references)
                )
                if needs_metadata or needs_queue_reference:
                    if needs_metadata:
                        prior_submitted = datetime.fromisoformat(
                            str(prior_application["submitted_at"]).replace("Z", "+00:00")
                        )
                        prior_application.update(
                            initial_academy_review_fields(
                                existing_application_id, prior_submitted,
                            )
                        )
                        prior_payload["applications"] = prior_applications
                    with _connect() as conn:
                        with conn.cursor() as cur:
                            cur.execute(
                                "SELECT world_tick FROM sw_runtime.state WHERE singleton=true"
                            )
                            retry_tick_row = cur.fetchone()
                    if retry_tick_row is None:
                        raise RuntimeError("simulation clock unavailable")
                    records.correct_record(
                        personnel_file.record_id,
                        payload=prior_payload,
                        references=expected_references,
                        source_ref="source:recruitment-application",
                        actor_ref=actor_ref,
                        authorization_actor_ref=actor_ref,
                        recorded_tick=int(retry_tick_row[0]),
                        reason="Ensured the saved recruit application has its durable Academy review routing metadata and queue references.",
                        idempotency_key=f"academy-review-intake-backfill-v2:{player_id}:{application_year}",
                    )
                retry_key = f"recruit-application:{player_id}:{application_year}"
                with _connect() as conn:
                    with conn.cursor() as cur:
                        cur.execute(
                            "SELECT sw_police.link_recruit_application_to_intake(%s,%s,%s,%s,%s)",
                            (
                                player_id, person_id,
                                f"{payload.given_name.strip()} {payload.family_name.strip()}",
                                personnel_file.record_id, retry_key,
                            ),
                        )
                        intake_row = cur.fetchone()
                if intake_row is None or intake_row[0] is None:
                    raise RuntimeError("recruit intake link was not returned")
                return {
                    "ok": True,
                    "personnel_file_id": str(personnel_file.record_id),
                    "intake_id": str(intake_row[0]),
                    "application_status": prior_application.get("decision_status", "pending"),
                    "status": prior_application.get("decision_status", "pending"),
                    "academy_application_id": prior_application.get("academy_application_id"),
                    "academy_workflow_status": prior_application.get("academy_workflow_status", "awaiting_hr"),
                    "hr_recommendation": prior_application.get("academy_hr_recommendation"),
                    "head_decision": prior_application.get("academy_head_decision"),
                    "role_interests": prior_application.get("candidate_assessment", {}).get("role_interests", []),
                    "submitted_at": prior_application.get("submitted_at"),
                    "decision_due_at": prior_application.get("decision_due_at"),
                    "decision_window_hours": 24,
                    "message": "Your existing application remains on your Police Personnel File. Its recruit intake link has been confirmed; no duplicate application was created.",
                }
        else:
            prior_payload = {
                "person_id": person_id,
                "file_type": "police_personnel",
                "status": "applicant",
                "applications": [],
            }
            prior_applications = []

        decision_due = submitted_at + timedelta(hours=24)
        application = {
            "application_type": "recruit",
            "recruitment_year": application_year,
            "submitted_at": submitted_at.isoformat(),
            "decision_due_at": decision_due.isoformat(),
            "decision_status": "pending",
            "age_at_application": age,
            "date_of_birth": birth_date.isoformat(),
            "identity": {
                "given_name": payload.given_name.strip(),
                "middle_name": (payload.middle_name or "").strip() or None,
                "family_name": payload.family_name.strip(),
                "email": payload.email.strip(),
                "phone": payload.phone.strip(),
                "address": {
                    "line_1": payload.address_line_1.strip(),
                    "line_2": (payload.address_line_2 or "").strip() or None,
                    "city": payload.city.strip(),
                    "state": payload.state.strip(),
                    "postal_code": payload.postal_code.strip(),
                    "country": "United States",
                },
            },
            "education": payload.education.strip(),
            "employment_history": payload.employment_history.strip(),
            "certifications": payload.certifications.strip(),
            "references": payload.references.strip(),
            "cv_original_text": payload.cv_text.strip(),
            "candidate_assessment": {
                "motivation": payload.motivation.strip(),
                "communication_style": payload.communication_style.strip(),
                "teamwork": payload.teamwork.strip(),
                "learning_style": payload.learning_style.strip(),
                "response_to_feedback": payload.response_to_feedback.strip(),
                "responsibility_example": payload.responsibility_example.strip(),
                "role_interests": payload.role_interests,
                "situational_judgement": payload.judgement_scenario.strip(),
                "ethical_decision_making": payload.ethics_scenario.strip(),
                "written_communication_sample": payload.written_communication.strip(),
                "assessment_note": "Descriptive, job-related candidate evidence only. Not a psychological diagnosis or an automatic hiring decision.",
            },
        }
        application_id = f"recruit-application:{player_id}:{application_year}"
        application.update(initial_academy_review_fields(application_id, submitted_at))
        application_references = academy_application_record_references(
            person_ref, application_id,
            personnel_file.references if personnel_file else (),
        )
        prior_applications.append(application)
        file_payload = {
            **prior_payload,
            "person_id": person_id,
            "file_type": "police_personnel",
            "status": "applicant",
            "applications": prior_applications,
            "latest_application_year": application_year,
        }
        with _connect() as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT world_tick FROM sw_runtime.state WHERE singleton=true")
                tick_row = cur.fetchone()
        if tick_row is None:
            raise RuntimeError("simulation clock unavailable")
        tick = int(tick_row[0])
        source_ref = "source:recruitment-application"
        idempotency_key = f"recruit-application:{player_id}:{application_year}"
        if personnel_file:
            saved = records.correct_record(
                personnel_file.record_id,
                payload=file_payload,
                references=application_references,
                source_ref=source_ref,
                actor_ref=actor_ref,
                authorization_actor_ref=actor_ref,
                recorded_tick=tick,
                reason="Applicant submitted the complete recruit application and initial candidate assessment.",
                idempotency_key=f"recruit-application-correction:{player_id}:{application_year}",
            )
        else:
            saved = records.create_record(
                owner_domain="police_personnel",
                record_type="personnel.file",
                schema_version=1,
                payload=file_payload,
                references=application_references,
                source_ref=source_ref,
                actor_ref=actor_ref,
                authorization_actor_ref=actor_ref,
                recorded_tick=tick,
                idempotency_key=idempotency_key,
            )
        with _connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT sw_police.link_recruit_application_to_intake(%s,%s,%s,%s,%s)",
                    (
                        player_id, person_id,
                        f"{payload.given_name.strip()} {payload.family_name.strip()}",
                        saved.record_id, idempotency_key,
                    ),
                )
                intake_row = cur.fetchone()
        if intake_row is None or intake_row[0] is None:
            raise RuntimeError("recruit intake link was not returned")
        return {
            "ok": True,
            "personnel_file_id": str(saved.record_id),
            "intake_id": str(intake_row[0]),
            "application_status": "pending",
            "status": "pending",
            "academy_application_id": application_id,
            "academy_workflow_status": "awaiting_hr",
            "hr_recommendation": None,
            "head_decision": None,
            "role_interests": payload.role_interests,
            "submitted_at": submitted_at.isoformat(),
            "decision_due_at": decision_due.isoformat(),
            "decision_window_hours": 24,
            "message": "Your recruit application and initial candidate assessment have been added to your Police Personnel File. The application is pending review; this is not an appointment.",
        }
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=503, detail="Recruit application could not be saved. No appointment was created.")




@app.get("/api/player/recruit-application")
def get_recruit_application(authorization: str | None = Header(default=None)):
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Sign in to the player session.")
    credential = authorization[7:].strip()
    if not credential or len(credential) > 512:
        raise HTTPException(status_code=401, detail="Sign in to the player session.")
    try:
        session = PostgresSessionVerifier(_connect).verify(credential)
        if session is None or session.principal_kind != PrincipalKind.PLAYER:
            raise HTTPException(status_code=401, detail="Player session unavailable.")
        if session.active_person_id is None:
            return {"ok": True, "application": None}
        context = PostgresPlayerContextResolver(_connect).resolve(
            session.principal_id, session.active_person_id
        )
        actor_ref = f"player:{session.principal_id}"
        def credential_for_player(ref: str):
            return credential if ref == actor_ref else None
        bp36_authorize = create_bp36_postgres_authorizer(_connect, credential_for_player)
        records = PostgresRecordStore(
            _connect,
            lambda actor, action, resource, purpose: bp36_authorize(
                "player", actor, action, resource, purpose
            ),
        )
        found = records.find_by_reference(
            f"person:{context.person_id}", actor_ref=actor_ref
        )
        personnel_file = next(
            (item for item in found
             if item.owner_domain == "police_personnel" and item.record_type == "personnel.file"),
            None,
        )
        if personnel_file is None:
            return {"ok": True, "application": None}
        applications = personnel_file.payload().get("applications", [])
        if not applications:
            return {"ok": True, "application": None}
        latest = applications[-1]
        intake_status = None
        career = None
        with _connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT intake_id,intake_status,career_id,career_stage,
                              career_status,service_number,service_standing
                       FROM sw_police.player_career_status
                       WHERE player_id=%s
                       ORDER BY requested_tick DESC,intake_id DESC
                       LIMIT 1""",
                    (context.profile.player_id,),
                )
                career = cur.fetchone()
        if career is not None:
            intake_status = career[1]
        effective_status = (
            "accepted" if intake_status == "accepted"
            else "rejected" if intake_status == "rejected"
            else latest.get("decision_status", "pending")
        )
        return {
            "ok": True,
            "application": {
                "status": effective_status,
                "academy_application_id": latest.get("academy_application_id"),
                "academy_workflow_status": latest.get("academy_workflow_status", "awaiting_hr"),
                "hr_recommendation": latest.get("academy_hr_recommendation"),
                "hr_recorded_at": latest.get("academy_hr_recorded_at"),
                "head_decision": latest.get("academy_head_decision"),
                "head_recorded_at": latest.get("academy_head_recorded_at"),
                "recruitment_year": latest.get("recruitment_year"),
                "submitted_at": latest.get("submitted_at"),
                "decision_due_at": latest.get("decision_due_at"),
                "role_interests": latest.get("candidate_assessment", {}).get("role_interests", []),
                "personnel_file_id": str(personnel_file.record_id),
                "intake_id": str(career[0]) if career is not None else None,
                "career_stage": career[3] if career is not None else None,
                "career_status": career[4] if career is not None else None,
                "service_number": career[5] if career is not None else None,
                "service_standing": career[6] if career is not None else None,
            },
        }
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=503, detail="Recruit application record unavailable.")


def _bp13_verified_player(authorization: str | None):
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Sign in to the player session.")
    credential = authorization[7:].strip()
    if not credential or len(credential) > 512:
        raise HTTPException(status_code=401, detail="Sign in to the player session.")
    try:
        session = PostgresSessionVerifier(_connect).verify(credential)
        expected_principal = UUID(_required("SALTWATER_PLAYER_PRINCIPAL_ID"))
        if (session is None or session.principal_kind != PrincipalKind.PLAYER
                or session.principal_id != expected_principal
                or session.principal_status.value != "active"
                or session.session_status.value != "active"):
            raise HTTPException(status_code=401, detail="Player session unavailable.")
        return session
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=503, detail="Player session verification is unavailable.")


@app.get("/api/player/crime-classification/catalogue")
def bp13_classification_catalogue(authorization: str | None = Header(default=None)):
    _bp13_verified_player(authorization)
    try:
        return PostgresBP13ClassificationService.catalogue()
    except Exception:
        raise HTTPException(status_code=503, detail="BP13 classification catalogue is unavailable.")


@app.get("/api/player/incidents/{incident_id}/classification")
def bp13_incident_classification_history(
    incident_id: int, authorization: str | None = Header(default=None),
):
    _bp13_verified_player(authorization)
    try:
        return {"incident_id": incident_id,
                "decisions": PostgresBP13ClassificationService(_connect).incident_history(incident_id)}
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc))
    except PermissionError:
        raise HTTPException(status_code=403, detail="Classification access denied.")
    except BP13ClassificationServiceError:
        raise HTTPException(status_code=503, detail="BP13 classification history is unavailable.")


@app.post("/api/player/incidents/{incident_id}/classification")
def bp13_player_classify_incident(
    incident_id: int, payload: BP13ClassificationRequest,
    authorization: str | None = Header(default=None),
):
    _bp13_verified_player(authorization)
    if type(incident_id) is not int or incident_id < 1:
        raise HTTPException(status_code=422, detail="A positive incident ID is required.")
    try:
        with _connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT world_tick FROM sw_runtime.state WHERE singleton=1 AND state=2 AND player_present"
                )
                tick_row = cur.fetchone()
                if tick_row is None or type(tick_row[0]) is not int or tick_row[0] < 0:
                    raise HTTPException(status_code=409, detail="Classification requires an active player-present simulation.")
                tick = tick_row[0]
        result = PostgresBP13ClassificationService(_connect).record_player_incident(
            decision_ref=payload.decision_ref, incident_id=incident_id,
            category_code=payload.category_code, family_code=payload.family_code,
            status=payload.status, reason=payload.reason, effective_tick=tick,
            supersedes_decision_ref=payload.supersedes_decision_ref,
        )
        return {"ok": True, "decision": result}
    except HTTPException:
        raise
    except PermissionError:
        raise HTTPException(status_code=403, detail="Classification action denied.")
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc))
    except BP13ClassificationServiceError:
        raise HTTPException(status_code=409, detail="Classification decision could not be committed; check the current decision history.")
    except Exception:
        raise HTTPException(status_code=503, detail="BP13 classification service is unavailable.")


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

@app.post("/api/player/access-points/approve")
def approve_gameworld_access_points(
    authorization: str | None = Header(default=None),
):
    """Record the player's fictional BP02 approval and run the NPC mapping pass.

    The session UUID is obtained only from the verified bearer credential. It
    is never accepted from request JSON, query parameters or browser identity.
    """
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Sign in to the player session.")
    credential = authorization[7:].strip()
    if not credential or len(credential) > 512:
        raise HTTPException(status_code=401, detail="Sign in to the player session.")

    try:
        session = PostgresSessionVerifier(_connect).verify(credential)
        expected_principal = UUID(_required("SALTWATER_PLAYER_PRINCIPAL_ID"))
        if (
            session is None
            or session.principal_kind != PrincipalKind.PLAYER
            or session.principal_id != expected_principal
            or session.session_status.value != "active"
            or session.active_person_id is None
        ):
            raise HTTPException(status_code=401, detail="Player session unavailable.")

        # Both operations run in one transaction. The database functions
        # re-check session validity and the accepted BP02 release.
        with _connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT sw_police.authorise_bp02_gameworld_access_points(
                           %s,%s,%s
                       )""",
                    (
                        session.session_id,
                        "PLAYER_CONFIRMATION:BP02_ACCESS_POINT_GAMEWORLD_APPROVAL",
                        "Player-authorised fictional game-world use of all 2,948 BP02 access points; unmappable locations remain NPC review exceptions.",
                    ),
                )
                approval_row = cur.fetchone()
                if approval_row is None or approval_row[0] is None:
                    raise RuntimeError("BP10 player approval returned no approval reference.")
                approval_id = approval_row[0]
                cur.execute(
                    "SELECT * FROM sw_police.review_bp02_access_points_gameworld(%s)",
                    (approval_id,),
                )
                review_row = cur.fetchone()
                if review_row is None:
                    raise RuntimeError("BP10 NPC review returned no result.")
                cur.execute(
                    "SELECT auto_mapped,npc_exceptions,reviewed "
                    "FROM sw_police.bp10_gameworld_mapping_totals(%s)",
                    (approval_id,),
                )
                totals = cur.fetchone()
                if totals is None or totals[2] != 2948:
                    raise RuntimeError("BP10 review did not account for all 2,948 access points.")

        return {
            "ok": True,
            "approval": "PLAYER_GAMEWORLD_APPROVAL",
            "reviewed": int(totals[2]),
            "auto_mapped": int(totals[0]),
            "npc_exceptions": int(totals[1]),
            "message": "Fictional game-world approval recorded; road mappings and NPC exceptions are ready.",
        }
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=503, detail="BP10 access-point approval is unavailable.")
