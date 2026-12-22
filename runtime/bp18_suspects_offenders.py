"""Compact BP18 role records and additive BP27/BP38/BP42 owner adapters for Saltwater.

BP03 owns identity, BP15 cases, BP16 investigations, BP27 charges and BP28
findings. This module records case-specific roles only; it never creates people,
cases, charges, findings, evidence, or reads generator truth.
"""
from dataclasses import dataclass, replace

ROLES = frozenset({"PERSON_OF_INTEREST", "SUSPECT", "ACCUSED_PERSON", "ADJUDICATED_OFFENDER"})
STATES = frozenset({"PROPOSED", "ACTIVE", "DISPUTED", "EXCLUDED", "WITHDRAWN", "ENDED", "REOPENED"})
_ALLOWED = {
    "PROPOSED": {"ACTIVE", "DISPUTED", "WITHDRAWN", "ENDED"},
    "ACTIVE": {"DISPUTED", "EXCLUDED", "WITHDRAWN", "ENDED"},
    "DISPUTED": {"ACTIVE", "EXCLUDED", "WITHDRAWN", "ENDED"},
    "EXCLUDED": {"REOPENED", "ENDED"}, "WITHDRAWN": {"REOPENED", "ENDED"},
    "ENDED": {"REOPENED"}, "REOPENED": {"ACTIVE", "DISPUTED", "ENDED"},
}
_FORBIDDEN_BASIS = ("because of race", "because of religion", "because of ethnicity",
                    "family association", "friendship", "same address", "group membership",
                    "prior unrelated case", "rumour only", "anonymous rumour only")


class SuspectError(ValueError):
    """Invalid suspect/offender role or history event."""


@dataclass(frozen=True)
class RoleEvent:
    event_id: str
    actor: str
    tick: int
    action: str
    detail: str = ""


@dataclass(frozen=True)
class SuspectRole:
    role_id: str
    person_ref: str
    case_id: str
    role: str
    state: str
    basis: str
    source_refs: tuple[str, ...]
    created_actor: str
    created_tick: int
    events: tuple[RoleEvent, ...]
    identity_kind: str = "BP03_PERSON"
    confidence: str = "UNASSESSED"
    limitations: tuple[str, ...] = ()
    scope: str = ""
    sensitivity: str = "STANDARD"
    restricted_to: tuple[str, ...] = ()
    alternatives: tuple[str, ...] = ()
    legal_process_refs: tuple[str, ...] = ()
    charge_refs: tuple[str, ...] = ()
    court_proceeding_refs: tuple[str, ...] = ()
    bp03_person_id: int | None = None


def _actor(value):
    if value != "player" and not (isinstance(value, str) and value.startswith("npc-director:") and value.split(":", 1)[1].strip()):
        raise SuspectError("actor must be player or NPC Director")


def _tick(value, minimum=0):
    if isinstance(value, bool) or not isinstance(value, int) or value < minimum:
        raise SuspectError("tick must be a valid non-negative integer")


def _event_id(value, events=()):
    if not isinstance(value, str) or not value.strip() or value in {e.event_id for e in events}:
        raise SuspectError("event ID must be new and non-empty")


def create_role(*, role_id, person_ref, case_id, role, basis, source_refs,
                actor, tick, event_id, identity_kind="UNRESOLVED", bp03_person_id=None,
                confidence="UNASSESSED", limitations=(), scope="",
                sensitivity="STANDARD", restricted_to=()):
    _actor(actor)
    if not all(isinstance(x, str) and x.strip() for x in (role_id, person_ref, case_id, basis, event_id)):
        raise SuspectError("stable IDs and documented basis are required")
    if role not in ROLES:
        raise SuspectError("unknown role")
    if identity_kind not in {"BP03_PERSON", "UNRESOLVED"}:
        raise SuspectError("identity must be BP03 canonical or explicitly unresolved")
    if identity_kind == "UNRESOLVED" and not source_refs:
        raise SuspectError("unresolved identity requires source-backed reference")
    if identity_kind == "BP03_PERSON":
        if isinstance(bp03_person_id, bool) or not isinstance(bp03_person_id, int) or bp03_person_id <= 0:
            raise SuspectError("canonical BP03 identity requires its positive person_id")
    elif bp03_person_id is not None:
        raise SuspectError("unresolved identity cannot carry a canonical person_id")
    if confidence not in {"UNASSESSED", "LOW", "MODERATE", "HIGH", "DISPUTED"}:
        raise SuspectError("confidence must use the controlled vocabulary")
    if sensitivity not in {"STANDARD", "RESTRICTED", "SEALED"}:
        raise SuspectError("unknown sensitivity level")
    if not isinstance(scope, str) or not isinstance(basis, str):
        raise SuspectError("basis and scope must be text")
    if any(term in basis.casefold() for term in _FORBIDDEN_BASIS):
        raise SuspectError("association or protected-trait basis cannot establish suspicion")
    _tick(tick)
    refs = tuple(source_refs)
    if not refs or any(not isinstance(x, str) or not x.strip() for x in refs) or len(set(refs)) != len(refs):
        raise SuspectError("unique source references are required")
    limits = tuple(limitations)
    recipients = tuple(restricted_to)
    if any(not isinstance(x, str) or not x.strip() for x in limits + recipients):
        raise SuspectError("limitations and access principals must be non-empty text")
    if sensitivity != "STANDARD" and not recipients:
        raise SuspectError("restricted records require an explicit authorised audience")
    event = RoleEvent(event_id, actor, tick, "CREATED", basis)
    return SuspectRole(
        role_id, person_ref, case_id, role, "PROPOSED", basis, refs,
        actor, tick, (event,), identity_kind, confidence, limits, scope,
        sensitivity, recipients, alternatives=(), legal_process_refs=(),
        charge_refs=(), court_proceeding_refs=(), bp03_person_id=bp03_person_id,
    )


def transition(role_record, *, state, actor, tick, event_id, source_refs=(), detail=""):
    _actor(actor)
    if state not in STATES or state not in _ALLOWED.get(role_record.state, set()):
        raise SuspectError("invalid role-state transition")
    _tick(tick, role_record.events[-1].tick + 1)
    _event_id(event_id, role_record.events)
    refs = tuple(source_refs)
    if any(not isinstance(x, str) or not x.strip() for x in refs) or len(set(refs)) != len(refs):
        raise SuspectError("source references must be unique non-empty IDs")
    event = RoleEvent(event_id, actor, tick, "STATE_CHANGED", detail or state)
    return replace(role_record, state=state, source_refs=tuple(dict.fromkeys(role_record.source_refs + refs)),
                   events=role_record.events + (event,))


def add_source(role_record, *, source_ref, actor, tick, event_id, detail=""):
    _actor(actor)
    if not isinstance(source_ref, str) or not source_ref.strip() or source_ref in role_record.source_refs:
        raise SuspectError("source must be new and non-empty")
    _tick(tick, role_record.events[-1].tick + 1)
    _event_id(event_id, role_record.events)
    event = RoleEvent(event_id, actor, tick, "SOURCE_ADDED", detail or source_ref)
    return replace(role_record, source_refs=role_record.source_refs + (source_ref,), events=role_record.events + (event,))


def add_alternative(role_record, *, explanation, actor, tick, event_id, source_ref=None):
    """Append an exculpatory, contradictory or uncertain explanation; never overwrites basis."""
    _actor(actor)
    if not isinstance(explanation, str) or not explanation.strip():
        raise SuspectError("alternative explanation is required")
    _tick(tick, role_record.events[-1].tick + 1)
    _event_id(event_id, role_record.events)
    if source_ref is not None and (not isinstance(source_ref, str) or not source_ref.strip()):
        raise SuspectError("source reference must be non-empty")
    refs = role_record.source_refs + ((source_ref,) if source_ref and source_ref not in role_record.source_refs else ())
    event = RoleEvent(event_id, actor, tick, "ALTERNATIVE_RECORDED", explanation)
    return replace(role_record, source_refs=refs, alternatives=role_record.alternatives + (explanation,),
                   events=role_record.events + (event,))


def correct_role(role_record, *, correction, actor, tick, event_id, source_ref):
    """Record a correction as a new event while retaining the original assertion."""
    _actor(actor)
    if not isinstance(correction, str) or not correction.strip() or not isinstance(source_ref, str) or not source_ref.strip():
        raise SuspectError("correction and source reference are required")
    _tick(tick, role_record.events[-1].tick + 1)
    _event_id(event_id, role_record.events)
    event = RoleEvent(event_id, actor, tick, "CORRECTION_RECORDED", correction)
    refs = role_record.source_refs + ((source_ref,) if source_ref not in role_record.source_refs else ())
    return replace(role_record, source_refs=refs, events=role_record.events + (event,))


def authorised_role_view(role_record, *, case_id, principal, include_restricted=False):
    """Return a fixed allow-list view; sealed/restricted records fail closed."""
    if case_id != role_record.case_id:
        raise SuspectError("role is not in the requested case")
    if role_record.sensitivity != "STANDARD":
        if not include_restricted or principal not in role_record.restricted_to:
            raise SuspectError("role access denied")
    return {
        "role_id": role_record.role_id, "person_ref": role_record.person_ref,
        "bp03_person_id": role_record.bp03_person_id,
        "case_id": role_record.case_id, "role": role_record.role,
        "state": role_record.state, "basis": role_record.basis,
        "source_refs": role_record.source_refs, "identity_kind": role_record.identity_kind,
        "confidence": role_record.confidence, "limitations": role_record.limitations,
        "scope": role_record.scope, "alternatives": role_record.alternatives,
        "history": role_record.events,
    }




def bind_bp03_identity(role_record, *, canonical_person, actor, tick, event_id):
    """Resolve an unresolved BP18 identity against an existing BP03 person row.

    canonical_person is the row returned by the BP03 person repository query and
    must contain person_id and source_ref. BP18 never calls create_person and
    never materialises or merges identities.
    """
    _actor(actor)
    if role_record.identity_kind != "UNRESOLVED" or role_record.bp03_person_id is not None:
        raise SuspectError("only an unresolved BP18 identity can be bound once")
    person_id = canonical_person.get("person_id") if isinstance(canonical_person, dict) else None
    source_ref = canonical_person.get("source_ref") if isinstance(canonical_person, dict) else None
    if isinstance(person_id, bool) or not isinstance(person_id, int) or person_id <= 0:
        raise SuspectError("BP03 canonical person row must contain a positive person_id")
    if not isinstance(source_ref, str) or source_ref != role_record.person_ref:
        raise SuspectError("BP03 source_ref must exactly match the BP18 person reference")
    _tick(tick, role_record.events[-1].tick + 1)
    _event_id(event_id, role_record.events)
    event = RoleEvent(event_id, actor, tick, "BP03_IDENTITY_BOUND", f"BP03 person_id={person_id}")
    return replace(role_record, identity_kind="BP03_PERSON", bp03_person_id=person_id,
                   events=role_record.events + (event,))



def bind_bp03_identity_from_postgres(
    role_record, *, connect, actor, tick, event_id
):
    """Bind only to a pre-existing BP03 person found by exact source_ref.

    The injected connection is read-only at the application boundary: this
    adapter issues SELECT only and never calls sw_people.create_person.
    """
    if not callable(connect):
        raise SuspectError("an injected BP03 person repository connection is required")
    if role_record.identity_kind != "UNRESOLVED" or role_record.bp03_person_id is not None:
        raise SuspectError("only an unresolved BP18 identity can be bound once")
    conn = connect()
    try:
        with conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT person_id,source_ref FROM sw_people.person WHERE source_ref=%s",
                    (role_record.person_ref,),
                )
                row = cur.fetchone()
    finally:
        conn.close()
    if row is None:
        raise SuspectError("no existing BP03 canonical person matches this exact source_ref")
    return bind_bp03_identity(
        role_record,
        canonical_person={"person_id": row[0], "source_ref": row[1]},
        actor=actor, tick=tick, event_id=event_id,
    )


def authorised_role_view_bp42(role_record, *, actor, policy, purpose="active_play"):
    """Project BP18 fields only after BP42 authorises the case and each field."""
    from runtime.bp42_game_access import GameAccessError, GameActor
    if not isinstance(actor, GameActor):
        raise SuspectError("a canonical BP42 game actor is required")
    resource = f"case/{role_record.case_id}/suspect-role/{role_record.role_id}"
    fields = ("role_id", "person_ref", "case_id", "role", "state", "basis",
              "source_refs", "identity_kind", "confidence", "limitations",
              "scope", "alternatives", "history", "legal_process_refs", "charge_refs",
              "court_proceeding_refs", "bp03_person_id")
    try:
        policy.require_fields(actor, fields, action="suspect.read",
                              resource=resource, purpose=purpose)
    except GameAccessError as exc:
        raise SuspectError("BP42 denied BP18 role disclosure") from exc
    return {
        "role_id": role_record.role_id, "person_ref": role_record.person_ref,
        "bp03_person_id": role_record.bp03_person_id,
        "case_id": role_record.case_id, "role": role_record.role,
        "state": role_record.state, "basis": role_record.basis,
        "source_refs": role_record.source_refs, "identity_kind": role_record.identity_kind,
        "confidence": role_record.confidence, "limitations": role_record.limitations,
        "scope": role_record.scope, "alternatives": role_record.alternatives,
        "history": role_record.events, "legal_process_refs": role_record.legal_process_refs,
        "charge_refs": role_record.charge_refs,
        "court_proceeding_refs": role_record.court_proceeding_refs,
    }


def link_bp27_legal_process(role_record, *, legal_process, actor, tick, event_id):
    """Link a BP27 charge-authorised process without creating or deciding a charge."""
    _actor(actor)
    if (getattr(legal_process, "case_ref", None) != role_record.case_id
            or getattr(legal_process, "person_ref", None) != role_record.person_ref):
        raise SuspectError("BP27 legal process must match this exact person and case")
    if (getattr(legal_process, "status", None) not in {"CHARGE_AUTHORISED", "FILED"}
            or not getattr(legal_process, "charge_ref", None)):
        raise SuspectError("BP18 can link only a BP27-authorised charge")
    referral = getattr(legal_process, "referral_id", None)
    if not isinstance(referral, str) or not referral.strip():
        raise SuspectError("BP27 referral identity is required")
    if referral in role_record.legal_process_refs:
        raise SuspectError("BP27 legal process is already linked")
    _tick(tick, role_record.events[-1].tick + 1)
    _event_id(event_id, role_record.events)
    charge_ref = getattr(legal_process, "charge_ref", None)
    if charge_ref in role_record.charge_refs:
        raise SuspectError("BP27 charge is already linked")
    event = RoleEvent(event_id, actor, tick, "BP27_CHARGE_LINKED", referral)
    return replace(
        role_record,
        legal_process_refs=role_record.legal_process_refs + (referral,),
        charge_refs=role_record.charge_refs + (charge_ref,),
        events=role_record.events + (event,),
    )


def link_bp28_court_outcome(
    role_record, *, proceeding, actor, tick, event_id
):
    """Link an actual final BP28 verdict without deciding or rewriting the verdict."""
    from runtime.bp28_courts_outcomes import CourtProceeding
    _actor(actor)
    if not isinstance(proceeding, CourtProceeding):
        raise SuspectError("an authoritative BP28 court proceeding is required")
    if (proceeding.case_ref != role_record.case_id
            or proceeding.person_ref != role_record.person_ref
            or proceeding.charge_ref not in role_record.charge_refs):
        raise SuspectError("BP28 proceeding must match this exact BP18 case, person and BP27 charge")
    if (proceeding.status not in {"DECIDED", "SENTENCED"}
            or proceeding.verdict not in {"GUILTY", "NOT_GUILTY", "DISMISSED", "UNRESOLVED"}
            or not any(event.kind == f"VERDICT_{proceeding.verdict}" for event in proceeding.events)):
        raise SuspectError("BP18 can link only an actual final BP28 verdict")
    if proceeding.proceeding_id in role_record.court_proceeding_refs:
        raise SuspectError("BP28 court proceeding is already linked")
    _tick(tick, role_record.events[-1].tick + 1)
    _event_id(event_id, role_record.events)
    event = RoleEvent(
        event_id, actor, tick, "BP28_VERDICT_LINKED",
        f"{proceeding.proceeding_id}:{proceeding.verdict}",
    )
    return replace(
        role_record,
        court_proceeding_refs=role_record.court_proceeding_refs + (proceeding.proceeding_id,),
        events=role_record.events + (event,),
    )


def _bp18_role_payload(role_record):
    from dataclasses import asdict
    return {
        "role_id": role_record.role_id, "person_ref": role_record.person_ref,
        "bp03_person_id": role_record.bp03_person_id,
        "case_id": role_record.case_id, "role": role_record.role,
        "state": role_record.state, "basis": role_record.basis,
        "source_refs": list(role_record.source_refs), "identity_kind": role_record.identity_kind,
        "confidence": role_record.confidence, "limitations": list(role_record.limitations),
        "scope": role_record.scope, "sensitivity": role_record.sensitivity,
        "restricted_to": list(role_record.restricted_to),
        "alternatives": list(role_record.alternatives),
        "legal_process_refs": list(role_record.legal_process_refs),
        "charge_refs": list(role_record.charge_refs),
        "court_proceeding_refs": list(role_record.court_proceeding_refs),
        "events": [asdict(event) for event in role_record.events],
    }


def persist_role_bp38(role_record, *, store, actor_ref, tick, idempotency_key,
                       authorization_actor_ref=None):
    """Create a BP18 snapshot through BP38's injected record-store adapter."""
    payload = _bp18_role_payload(role_record)
    return store.create_record(
        owner_domain="investigations", record_type="suspect.role",
        schema_version=1, payload=payload,
        references=(f"case:{role_record.case_id}", f"person:{role_record.person_ref}"),
        source_ref=f"source:{role_record.source_refs[0]}",
        actor_ref=actor_ref, authorization_actor_ref=authorization_actor_ref or actor_ref,
        recorded_tick=tick, idempotency_key=idempotency_key,
    )


def persist_role_correction_bp38(
    role_record, *, record_id, store, actor_ref, tick, source_ref, reason, idempotency_key,
    authorization_actor_ref=None,
):
    """Append a corrected BP18 role version without mutating its prior BP38 record."""
    _actor(actor_ref)
    if not callable(getattr(store, "correct_record", None)):
        raise SuspectError("BP38 record store must support append-only correction")
    if (not role_record.events or role_record.events[-1].actor != actor_ref
            or role_record.events[-1].tick != tick):
        raise SuspectError("BP18 correction actor and tick must match its latest role event")
    if not isinstance(source_ref, str) or not source_ref.strip():
        raise SuspectError("BP18 correction requires a new source reference")
    if not isinstance(reason, str) or not reason.strip():
        raise SuspectError("BP18 correction requires a reason")
    return store.correct_record(
        record_id,
        payload=_bp18_role_payload(role_record),
        references=(f"case:{role_record.case_id}", f"person:{role_record.person_ref}"),
        source_ref=source_ref,
        actor_ref=actor_ref,
        authorization_actor_ref=authorization_actor_ref or actor_ref,
        recorded_tick=tick,
        reason=reason,
        idempotency_key=idempotency_key,
    )


def validate_bp18_checkpoint_records(connect, checkpoint_report: dict) -> dict:
    """Read-only BP18 owner check against the BP38 digest captured by BP39."""
    if not callable(connect) or not isinstance(checkpoint_report, dict):
        raise SuspectError("BP18 checkpoint validation requires a connector and BP39 report")
    checkpoint_id = checkpoint_report.get("checkpoint_id")
    if not isinstance(checkpoint_id, str) or not checkpoint_id.strip():
        raise SuspectError("BP39 checkpoint identity is missing")
    conn = connect()
    try:
        with conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT record_count,content_digest "
                    "FROM sw_runtime.checkpoint_domain_record_manifest "
                    "WHERE checkpoint_id=%s AND owner_domain='investigations' "
                    "AND record_type='suspect.role'",
                    (checkpoint_id,),
                )
                captured = cur.fetchone()
                expected_count = int(captured[0]) if captured is not None else 0
                expected_digest = captured[1] if captured is not None else "d41d8cd98f00b204e9800998ecf8427e"
                cur.execute(
                    """
                    SELECT count(*)::bigint,
                           md5(COALESCE(string_agg(
                             r.record_id::text || ':' || r.content_digest || ':' ||
                             r.version::text || ':' || r.recorded_tick::text || ':' ||
                             COALESCE(r.supersedes_record_id::text,''),
                             '|' ORDER BY r.record_id
                           ),'')),
                           count(*) FILTER (WHERE NOT EXISTS (
                             SELECT 1 FROM sw_core.canonical_record_event e
                             WHERE e.record_id=r.record_id
                               AND e.event_type=CASE WHEN r.supersedes_record_id IS NULL
                                                     THEN 'RECORD_CREATED' ELSE 'RECORD_CORRECTED' END
                               AND e.idempotency_key=r.idempotency_key
                               AND e.actor_ref=r.actor_ref
                               AND e.recorded_tick=r.recorded_tick
                           )),
                           count(*) FILTER (WHERE
                             (SELECT count(*) FROM sw_core.canonical_record_event e
                              WHERE e.record_id=r.record_id)<>1
                           ),
                           count(*) FILTER (WHERE
                             (r.version=1 AND r.supersedes_record_id IS NOT NULL)
                             OR (r.version>1 AND (
                               r.supersedes_record_id IS NULL OR NOT EXISTS (
                                 SELECT 1 FROM sw_core.canonical_record parent
                                 WHERE parent.record_id=r.supersedes_record_id
                                   AND parent.owner_domain=r.owner_domain
                                   AND parent.record_type=r.record_type
                                   AND parent.version=r.version-1
                                   AND parent.recorded_tick<r.recorded_tick
                               )
                             ))
                           )
                    FROM sw_core.canonical_record r
                    WHERE r.owner_domain='investigations' AND r.record_type='suspect.role'
                    """,
                )
                current = cur.fetchone()
                actual_count, actual_digest, missing_event, duplicate_events, broken_chain = current
        passed = (
            actual_count == expected_count and actual_digest == expected_digest
            and missing_event == 0 and duplicate_events == 0 and broken_chain == 0
        )
        return {
            "status": "pass" if passed else "fail",
            "checkpoint_record_count": expected_count,
            "current_record_count": actual_count,
            "checkpoint_digest_matches": actual_digest == expected_digest,
            "records_without_matching_event": missing_event,
            "records_with_non_single_event_history": duplicate_events,
            "broken_version_links": broken_chain,
        }
    finally:
        conn.close()

