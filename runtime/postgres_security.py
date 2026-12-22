"""PostgreSQL-backed game session verification and durable authorization audit."""
from __future__ import annotations

import hashlib
from typing import Any, Callable
from uuid import UUID

from runtime.security import (
    AuditSink,
    PrincipalKind,
    PrincipalStatus,
    SecurityAuditRecord,
    SessionStatus,
    Effect,
    Grant,
    VerifiedSession,
)


class PostgresSessionVerifier:
    """Resolve an opaque high-entropy game token to a persisted actor session.

    Only SHA-256(token) is queried/stored. The raw token is never sent to SQL.
    The caller supplies a connection factory; no provider or secret is assumed.
    """

    def __init__(self, connect: Callable):
        self._connect = connect

    def verify(self, credential: str) -> VerifiedSession | None:
        if not credential:
            return None
        digest = hashlib.sha256(credential.encode("utf-8")).digest()
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    SELECT s.session_id, p.principal_id, p.principal_kind,
                           p.status, s.status, s.issued_at, s.expires_at,
                           s.active_person_id, p.person_id, s.authentication_strength,
                           s.policy_version, s.correlation_id, pv.active
                    FROM sw_auth.session s
                    JOIN sw_auth.principal p ON p.principal_id=s.principal_id
                    JOIN sw_auth.policy_version pv ON pv.policy_version=s.policy_version
                    WHERE s.credential_digest=%s
                    """,
                    (digest,),
                )
                row = cur.fetchone()
                if row is None:
                    return None
                (session_id, principal_id, principal_kind, principal_status,
                 session_status, issued_at, expires_at, active_person_id,
                 principal_person_id, authentication_strength, policy_version,
                 correlation_id, policy_active) = row
                cur.execute(
                    """
                    SELECT role_code FROM sw_auth.principal_role
                    WHERE principal_id=%s AND revoked_at IS NULL
                    ORDER BY role_code
                    """,
                    (principal_id,),
                )
                roles = frozenset(item[0] for item in cur.fetchall())

        # An officer session may only activate the canonical person bound to
        # that principal; it cannot switch to another person's dossier.
        if PrincipalKind(principal_kind) == PrincipalKind.OFFICER and (
            principal_person_id is None or active_person_id != principal_person_id
        ):
            return None

        # A session minted under an inactive policy is restricted until renewed.
        resolved_status = SessionStatus(session_status)
        if not policy_active and resolved_status == SessionStatus.ACTIVE:
            resolved_status = SessionStatus.RESTRICTED
        return VerifiedSession(
            session_id=UUID(str(session_id)),
            principal_id=UUID(str(principal_id)),
            principal_kind=PrincipalKind(principal_kind),
            principal_status=PrincipalStatus(principal_status),
            session_status=resolved_status,
            issued_at=issued_at,
            expires_at=expires_at,
            roles=roles,
            active_person_id=active_person_id,
            authentication_strength=authentication_strength,
            policy_version=policy_version,
            correlation_id=UUID(str(correlation_id)) if correlation_id else None,
        )


class PostgresAuditSink(AuditSink):
    """Durable append-only authorization audit adapter."""

    def __init__(self, connect: Callable):
        self._connect = connect

    @staticmethod
    def append_in_transaction(cur: Any, record: SecurityAuditRecord) -> None:
        cur.execute(
            """
            INSERT INTO sw_auth.audit
              (decided_at, principal_id, session_id, action, resource,
               purpose, allowed, reason, policy_version)
            VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s)
            """,
            (
                record.decided_at, record.principal_id, record.session_id,
                record.action, record.resource, record.purpose,
                record.allowed, record.reason, record.policy_version,
            ),
        )

    def append(self, record: SecurityAuditRecord) -> None:
        with self._connect() as conn:
            with conn.cursor() as cur:
                self.append_in_transaction(cur, record)



class PostgresAuditReader:
    """Narrow, independently authorized reader for security audit review.

    The adapter exposes audit metadata only, applies a bounded newest-first
    query, and fails closed when review authorization is unavailable.
    Retention/deletion is deliberately not implemented here: the audit table
    remains append-only and any retention policy requires separately approved
    archival governance.
    """

    def __init__(self, connect: Callable, authorize: Callable[[str, str, str, str], bool],
                 record_access: Callable[[str, str, str, str], None]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        if not callable(authorize):
            raise TypeError("audit review authorization provider is required")
        if not callable(record_access):
            raise TypeError("durable audit-review access recorder is required")
        self._connect = connect
        self._authorize = authorize
        self._record_access = record_access

    def recent(self, *, credential: str, limit: int = 100, since=None,
               allowed: bool | None = None) -> tuple[dict, ...]:
        from datetime import datetime

        if not isinstance(credential, str) or not credential.strip() or len(credential) > 200:
            raise ValueError("a bounded audit reviewer credential is required")
        if type(limit) is not int or not 1 <= limit <= 500:
            raise ValueError("audit review limit must be between 1 and 500")
        if since is not None and (not isinstance(since, datetime) or since.tzinfo is None):
            raise ValueError("audit review start time must be timezone-aware")
        if allowed is not None and type(allowed) is not bool:
            raise ValueError("audit outcome filter must be boolean")
        try:
            permitted = self._authorize(
                credential, "audit.read", "security-audit", "security_audit_review"
            )
        except Exception as exc:
            raise PermissionError("security audit review authorization is unavailable") from exc
        if permitted is not True:
            raise PermissionError("security audit review denied")
        try:
            # Reviewing the audit trail is itself a privileged action and must
            # leave a durable audit event before any audit rows are disclosed.
            self._record_access(
                credential, "audit.read", "security-audit", "security_audit_review"
            )
        except Exception as exc:
            raise PermissionError("security audit review could not be audited") from exc

        clauses, params = [], []
        if since is not None:
            clauses.append("decided_at >= %s")
            params.append(since)
        if allowed is not None:
            clauses.append("allowed = %s")
            params.append(allowed)
        where = (" WHERE " + " AND ".join(clauses)) if clauses else ""
        params.append(limit)
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT audit_id, decided_at, principal_id, session_id, action, "
                    "resource, purpose, allowed, reason, policy_version, correlation_id "
                    "FROM sw_auth.audit" + where +
                    " ORDER BY decided_at DESC, audit_id DESC LIMIT %s",
                    tuple(params),
                )
                rows = cur.fetchall()
        fields = (
            "audit_id", "decided_at", "principal_id", "session_id", "action",
            "resource", "purpose", "allowed", "reason", "policy_version",
            "correlation_id",
        )
        return tuple(dict(zip(fields, row)) for row in rows)


    def health_summary(self, *, credential: str, since) -> dict:
        """Return non-content audit-volume and freshness metadata for monitoring."""
        from datetime import datetime

        if not isinstance(credential, str) or not credential.strip() or len(credential) > 200:
            raise ValueError("a bounded audit monitor credential is required")
        if not isinstance(since, datetime) or since.tzinfo is None:
            raise ValueError("audit monitoring start time must be timezone-aware")
        try:
            permitted = self._authorize(
                credential, "audit.monitor", "security-audit", "security_audit_monitoring"
            )
        except Exception as exc:
            raise PermissionError("security audit monitoring authorization is unavailable") from exc
        if permitted is not True:
            raise PermissionError("security audit monitoring denied")
        try:
            self._record_access(
                credential, "audit.monitor", "security-audit", "security_audit_monitoring"
            )
        except Exception as exc:
            raise PermissionError("security audit monitoring could not be audited") from exc
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT COUNT(*),
                              COUNT(*) FILTER (WHERE allowed = false),
                              MIN(decided_at), MAX(decided_at)
                       FROM sw_auth.audit
                       WHERE decided_at >= %s""",
                    (since,),
                )
                row = cur.fetchone()
        if row is None:
            raise RuntimeError("security audit monitoring returned no aggregate")
        return {
            "since": since,
            "event_count": int(row[0]),
            "denied_count": int(row[1]),
            "first_event_at": row[2],
            "last_event_at": row[3],
        }


def evaluate_audit_health(summary: dict, *, checked_at, max_silence, max_denied_events: int) -> tuple[str, ...]:
    """Evaluate metadata-only audit health against caller-approved thresholds.

    This is a pure policy evaluator: it never reads audit rows or sends alerts.
    A scheduler/alert adapter must supply its approved thresholds and delivery
    destination; no arbitrary operational threshold is embedded here.
    """
    from datetime import datetime, timedelta

    if not isinstance(summary, dict):
        raise TypeError("audit health summary must be a mapping")
    if not isinstance(checked_at, datetime) or checked_at.tzinfo is None:
        raise ValueError("audit health check time must be timezone-aware")
    if not isinstance(max_silence, timedelta) or max_silence <= timedelta(0):
        raise ValueError("audit maximum silence must be a positive duration")
    if type(max_denied_events) is not int or max_denied_events < 0:
        raise ValueError("audit denied-event threshold must be a non-negative integer")

    event_count = summary.get("event_count")
    denied_count = summary.get("denied_count")
    if type(event_count) is not int or event_count < 0:
        raise ValueError("audit event count must be a non-negative integer")
    if type(denied_count) is not int or denied_count < 0 or denied_count > event_count:
        raise ValueError("audit denied count must be within the event count")

    alerts = []
    last_event_at = summary.get("last_event_at")
    if event_count == 0 or last_event_at is None:
        alerts.append("no_audit_events")
    elif not isinstance(last_event_at, datetime) or last_event_at.tzinfo is None:
        raise ValueError("last audit event time must be timezone-aware")
    elif last_event_at > checked_at:
        alerts.append("audit_timestamp_in_future")
    elif checked_at - last_event_at > max_silence:
        alerts.append("audit_stream_stale")

    if denied_count > max_denied_events:
        alerts.append("denied_event_threshold_exceeded")
    return tuple(alerts)


def run_audit_health_check(
    reader, *, credential: str, since, checked_at, max_silence,
    max_denied_events: int, notify,
) -> dict:
    """Run one authorized metadata-only audit check and send coded alerts.

    A trusted host scheduler calls this function at its approved cadence. The
    notifier receives only alert codes and aggregate timestamps/counts; it
    never receives audit rows, protected payloads or the monitor credential.
    """
    from datetime import datetime, timedelta

    if not callable(getattr(reader, "health_summary", None)):
        raise TypeError("an authorized audit health reader is required")
    if not callable(notify):
        raise TypeError("a trusted audit alert notifier is required")
    if not isinstance(credential, str) or not credential.strip() or len(credential) > 200:
        raise ValueError("a bounded audit monitor credential is required")
    if not isinstance(since, datetime) or since.tzinfo is None:
        raise ValueError("audit monitoring start time must be timezone-aware")
    if not isinstance(checked_at, datetime) or checked_at.tzinfo is None:
        raise ValueError("audit health check time must be timezone-aware")
    if not isinstance(max_silence, timedelta) or max_silence <= timedelta(0):
        raise ValueError("audit maximum silence must be a positive duration")
    if type(max_denied_events) is not int or max_denied_events < 0:
        raise ValueError("audit denied-event threshold must be a non-negative integer")

    summary = reader.health_summary(credential=credential, since=since)
    alerts = evaluate_audit_health(
        summary, checked_at=checked_at, max_silence=max_silence,
        max_denied_events=max_denied_events,
    )
    metadata = {
        "checked_at": checked_at,
        "since": since,
        "event_count": summary["event_count"],
        "denied_count": summary["denied_count"],
        "first_event_at": summary.get("first_event_at"),
        "last_event_at": summary.get("last_event_at"),
    }
    if alerts:
        try:
            notify(alerts, metadata)
        except Exception as exc:
            raise RuntimeError("audit health alert delivery failed") from exc
    return {"alerts": alerts, **metadata}


class PostgresGrantProvider:
    """Fetch only grants matching a verified session and one requested read/action.

    PostgreSQL derives the principal, active roles and policy from the persisted
    session. The application never loads the global permission-grant catalogue.
    """

    def __init__(self, connect: Callable):
        self._connect = connect

    def matching(self, *, session, action: str, resource: str, purpose: str, at):
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    SELECT grant_id, action, resource_pattern, purpose, effect,
                           principal_id, principal_kind, role_code, expires_at
                    FROM sw_auth.matching_permission_grants(%s,%s,%s,%s,%s)
                    """,
                    (session.session_id, action, resource, purpose, at),
                )
                rows = cur.fetchall()
        return tuple(
            Grant(
                action=row[1],
                resource_pattern=row[2],
                purpose=row[3],
                effect=Effect(row[4]),
                principal_id=row[5],
                principal_kind=PrincipalKind(row[6]) if row[6] else None,
                role=row[7],
                expires_at=row[8],
            )
            for row in rows
        )



class PostgresDelegatedAuthorityStore:
    """Narrow adapter for BP42's durable, issuer-bound delegation functions."""

    def __init__(self, connect: Callable):
        self._connect = connect

    @staticmethod
    def _require_active_session(session) -> None:
        from runtime.security import PrincipalStatus, SessionStatus
        if (session is None
                or session.principal_status != PrincipalStatus.ACTIVE
                or session.session_status != SessionStatus.ACTIVE
                or session.session_id is None
                or session.principal_id is None):
            raise PermissionError("an active verified BP42 session is required")

    def issue(self, session, *, recipient_principal_id: UUID, action: str,
              resource_pattern: str, purpose: str, starts_at, expires_at,
              at=None) -> int:
        from datetime import datetime, timezone
        self._require_active_session(session)
        decided_at = at or datetime.now(timezone.utc)
        if not isinstance(recipient_principal_id, UUID):
            raise ValueError("recipient principal UUID is required")
        if not all(isinstance(value, str) and value.strip()
                   for value in (action, resource_pattern, purpose)):
            raise ValueError("delegated action, resource and purpose are required")
        if any(not isinstance(value, datetime) or value.tzinfo is None
               for value in (starts_at, expires_at, decided_at)):
            raise ValueError("delegation times must be timezone-aware datetimes")
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT sw_auth.issue_delegated_authority(
                         %s,%s,%s,%s,%s,%s,%s,%s
                       )""",
                    (session.session_id, recipient_principal_id, action,
                     resource_pattern, purpose, starts_at, expires_at, decided_at),
                )
                row = cur.fetchone()
                if row is None or not isinstance(row[0], int):
                    raise RuntimeError("BP42 delegation writer returned no identifier")
                return row[0]

    def revoke(self, session, delegation_id: int, *, at=None) -> bool:
        from datetime import datetime, timezone
        self._require_active_session(session)
        decided_at = at or datetime.now(timezone.utc)
        if not isinstance(delegation_id, int) or isinstance(delegation_id, bool) or delegation_id < 1:
            raise ValueError("positive delegation identifier is required")
        if not isinstance(decided_at, datetime) or decided_at.tzinfo is None:
            raise ValueError("revocation time must be timezone-aware")
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT sw_auth.revoke_delegated_authority(%s,%s,%s)",
                    (session.session_id, delegation_id, decided_at),
                )
                row = cur.fetchone()
                return bool(row and row[0])


class PostgresPersonnelReferenceVerifier:
    """Verify an officer personnel reference against the authoritative BP06 view.

    The supplied person_id must come from the verified authentication session.
    The reference must be the BP06 personnel dossier UUID for that same person,
    whose current service is active and whose category is sworn_officer.
    Database errors propagate so the caller's protected operation fails closed.
    """

    def __init__(self, connect: Callable):
        self._connect = connect

    def __call__(self, person_id: int, personnel_ref: str) -> bool:
        from uuid import UUID

        if type(person_id) is not int or person_id < 1:
            return False
        if not isinstance(personnel_ref, str) or not personnel_ref.strip():
            return False
        try:
            personnel_id = UUID(personnel_ref)
        except (ValueError, TypeError, AttributeError):
            return False
        if str(personnel_id) != personnel_ref.casefold():
            return False

        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    SELECT 1
                    FROM sw_police.personnel_service_current
                    WHERE person_id=%s
                      AND personnel_id=%s
                      AND service_status='active'
                      AND personnel_category='sworn_officer'
                      AND service_state='active'
                    LIMIT 1
                    """,
                    (person_id, personnel_id),
                )
                return cur.fetchone() is not None


class PostgresOfficerSessionVerifier:
    """Accept an officer session only while its BP06 sworn service is active.

    The identity comes from the persisted session. Neither command text nor the
    model may choose a person or personnel dossier reference.
    """

    def __init__(self, connect: Callable, session_verifier: PostgresSessionVerifier | None = None):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect
        self._sessions = session_verifier or PostgresSessionVerifier(connect)

    def verify(self, credential: str):
        session = self._sessions.verify(credential)
        if session is None:
            return None
        if session.principal_kind != PrincipalKind.OFFICER:
            return session
        if "officer" not in session.roles or type(session.active_person_id) is not int or session.active_person_id < 1:
            return None
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    SELECT 1
                    FROM sw_police.personnel_service_current
                    WHERE person_id=%s
                      AND service_status='active'
                      AND personnel_category='sworn_officer'
                      AND service_state='active'
                    LIMIT 1
                    """,
                    (session.active_person_id,),
                )
                if cur.fetchone() is None:
                    return None
        return session
