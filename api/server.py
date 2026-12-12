"""Small standalone API host for the single-player Saltwater runtime.

The game runtime, authorization gateway and trusted host adapter remain the
existing implementations. Only the HTTP hosting layer is added here.
"""
from __future__ import annotations

import hmac
import os
from collections import OrderedDict, deque
from datetime import date, datetime, timedelta, timezone
from threading import Lock
from time import monotonic
from uuid import UUID

import psycopg
from fastapi import FastAPI, Header, HTTPException, Request, Response
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field

from runtime.player_activation import PostgresPlayerActivationService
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
from runtime.security import AuthorizationService, SecurityAuditRecord, PrincipalKind
from runtime.bp36_postgres_authorization import create_bp36_postgres_authorizer
from runtime.bp02_player_road_navigation import BP02PlayerRoadNavigation, PlayerRoadNavigationUnavailable
from runtime.bp38_record_store import PostgresRecordStore
from runtime.academy_recruitment import (
    academy_application_record_references, initial_academy_review_fields,
)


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


class PlayerRoadPreviewRequest(BaseModel):
    mode: str = Field(min_length=3, max_length=8)
    origin_ref: str = Field(min_length=1, max_length=160)
    destination_ref: str = Field(min_length=1, max_length=160)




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
        raise HTTPException(status_code=503, detail="Player session unavailable.")
    if len(expected) < 13:
        raise HTTPException(status_code=503, detail="Player session unavailable.")
    if not hmac.compare_digest(payload.access_key, expected):
        player_sign_in_limiter.record_failure(client_key)
        raise HTTPException(status_code=401, detail="Player sign-in failed.")
    player_sign_in_limiter.reset(client_key)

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

def _verified_player_context(authorization: str | None):
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Sign in to the player session.")
    credential = authorization[7:].strip()
    if not credential or len(credential) > 512:
        raise HTTPException(status_code=401, detail="Player session unavailable.")
    try:
        session = PostgresSessionVerifier(_connect).verify(credential)
        expected_principal = UUID(_required("SALTWATER_PLAYER_PRINCIPAL_ID"))
        if (
            session is None
            or session.principal_kind != PrincipalKind.PLAYER
            or session.principal_status.value != "active"
            or session.principal_id != expected_principal
            or session.session_status.value != "active"
            or session.active_person_id is None
        ):
            raise HTTPException(status_code=401, detail="Player session unavailable.")
        context = PostgresPlayerContextResolver(_connect).resolve(
            session.principal_id, session.active_person_id
        )
        return session, context
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=503, detail="Player session unavailable.")


@app.get("/api/player/road-navigation/position")
def player_road_position(authorization: str | None = Header(default=None)):
    """Return the authenticated player's latest persisted BP03 road position."""
    session, context = _verified_player_context(authorization)
    try:
        with _connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT world_tick, state, player_present
                       FROM sw_runtime.state WHERE singleton=true"""
                )
                clock = cur.fetchone()
                if clock is None:
                    raise RuntimeError("simulation clock unavailable")
                cur.execute("SELECT to_regclass('sw_people.person_movement_event')")
                movement_table = cur.fetchone()
                if movement_table is None or movement_table[0] is None:
                    return {
                        "ok": True, "movement_history_ready": False,
                        "position_ref": None, "position_tick": None,
                        "travel_mode": None, "world_tick": int(clock[0]),
                        "message": "BP03 movement history is not installed on this runtime branch.",
                    }
                cur.execute(
                    """SELECT to_location_ref, occurred_tick, travel_mode
                       FROM sw_people.person_movement_event
                       WHERE person_id=%s
                       ORDER BY occurred_tick DESC, movement_id DESC
                       LIMIT 1""",
                    (context.person_id,),
                )
                movement = cur.fetchone()
        if movement is None:
            return {
                "ok": True, "movement_history_ready": True,
                "position_ref": None, "position_tick": None,
                "travel_mode": None, "world_tick": int(clock[0]),
                "message": "No player road position has been recorded yet.",
            }
        return {
            "ok": True, "movement_history_ready": True,
            "position_ref": str(movement[0]),
            "position_tick": int(movement[1]), "travel_mode": str(movement[2]),
            "world_tick": int(clock[0]),
        }
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=503, detail="Player position unavailable.")


@app.post("/api/player/road-navigation/preview")
def player_road_route_preview(
    payload: PlayerRoadPreviewRequest,
    authorization: str | None = Header(default=None),
):
    """Plan a route against accepted BP02 data without moving or advancing time."""
    _session, _context = _verified_player_context(authorization)
    if payload.mode not in {"car", "walk"}:
        raise HTTPException(status_code=422, detail="Choose car or walk.")
    try:
        with _connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT world_tick, state, player_present FROM sw_runtime.state WHERE singleton=true"
                )
                clock = cur.fetchone()
        if clock is None or int(clock[1]) != 2 or clock[2] is not True:
            raise HTTPException(status_code=409, detail="The game world is not currently running.")
        preview = BP02PlayerRoadNavigation.postgres(_connect).preview(
            mode=payload.mode,
            origin_ref=payload.origin_ref,
            destination_ref=payload.destination_ref,
            effective_tick=int(clock[0]),
        )
        return {"ok": True, "preview": preview, "world_tick": int(clock[0]), "movement_started": False}
    except PlayerRoadNavigationUnavailable as exc:
        raise HTTPException(status_code=422, detail=str(exc))
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=503, detail="BP02 route preview unavailable.")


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
