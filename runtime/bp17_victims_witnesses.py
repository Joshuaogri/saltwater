"""BP17 compact victim/witness participation records for fictional Saltwater.

Person and case identity remain BP03/BP15-owned. This module stores case-role
episodes and participant-facing preferences as references and immutable events.
It never creates people, converts accounts into evidence, or infers guilt.
"""
from dataclasses import dataclass, replace

ROLES = frozenset({"ALLEGED_VICTIM", "AFFECTED_PERSON", "WITNESS",
                   "POTENTIAL_WITNESS", "REPORTING_PERSON", "CALLER",
                   "INDIRECTLY_AFFECTED", "EXPERT_WITNESS",
                   "REPRESENTATIVE", "SUPPORT_PERSON", "CONFIDENTIAL_PARTICIPANT"})
ROLE_STATES = frozenset({"PROPOSED", "ACTIVE", "DISPUTED", "WITHDRAWN",
                         "ENDED", "MISTAKEN", "REOPENED"})
CONTACT_OUTCOMES = frozenset({"ATTEMPTED", "CONNECTED", "REFUSED",
                              "INTERRUPTED", "UNSAFE", "UNSUCCESSFUL", "DEFERRED"})


class ParticipantError(ValueError):
    """Invalid participant record or action."""


def _required(value, name):
    if not isinstance(value, str) or not value.strip():
        raise ParticipantError(f"{name} is required")
    return value.strip()


def _actor(value):
    value = _required(value, "actor_ref")
    if value == "player" or (value.startswith("npc-director:") and value[13:].strip()):
        return value
    raise PermissionError("actor must be player or NPC Director")


@dataclass(frozen=True, slots=True)
class ParticipantEvent:
    event_id: str
    kind: str
    actor_ref: str
    tick: int
    reason: str
    participant_id: str
    purpose: str | None = None
    channel: str | None = None
    authority_ref: str | None = None
    source_ref: str | None = None
    source_version: int | None = None


@dataclass(frozen=True, slots=True)
class ParticipantRole:
    participant_id: str
    person_ref: str
    case_id: str
    role: str
    status: str
    source_ref: str
    created_tick: int
    effective_periods: tuple[tuple[int, int | None], ...] = ()


@dataclass(frozen=True, slots=True)
class ParticipantNeed:
    category: str
    detail: str
    source_ref: str
    attributed_to: str
    recorded_tick: int
    source_version: int = 1


@dataclass(frozen=True, slots=True)
class SafeguardingConcern:
    concern_id: str
    basis: str
    uncertainty: str
    source_ref: str
    authority_ref: str
    status: str
    recorded_tick: int
    source_version: int = 1


@dataclass(frozen=True, slots=True)
class SupportReferral:
    referral_id: str
    provider_ref: str
    purpose: str
    consent_state: str
    authority_ref: str
    disclosure_refs: tuple[str, ...]
    status: str
    recorded_tick: int
    outcome: str | None = None


@dataclass(frozen=True, slots=True)
class ParticipantRecord:
    roles: tuple[ParticipantRole, ...]
    safe_contact_ref: str | None
    allowed_contact_methods: tuple[str, ...]
    needs_state: str
    source_refs: tuple[str, ...]
    events: tuple[ParticipantEvent, ...]
    source_versions: tuple[tuple[str, int], ...] = ()
    needs_details: tuple[ParticipantNeed, ...] = ()
    safeguarding: tuple[SafeguardingConcern, ...] = ()
    referrals: tuple[SupportReferral, ...] = ()
    contact_verification: str = "UNVERIFIED"
    contact_expires_tick: int | None = None
    confidentiality_state: str = "OPEN"


def create_participant(*, participant_id, person_ref, case_id, role,
                       source_ref, actor_ref, tick, source_version=1):
    pid, person, case, source = (_required(participant_id, "participant_id"),
        _required(person_ref, "person_ref"), _required(case_id, "case_id"),
        _required(source_ref, "source_ref"))
    if role not in ROLES:
        raise ParticipantError("unsupported participant role")
    actor = _actor(actor_ref)
    if type(tick) is not int or tick < 0:
        raise ParticipantError("tick must be a non-negative integer")
    if type(source_version) is not int or source_version < 1:
        raise ParticipantError("source version must be a positive integer")
    item = ParticipantRole(pid, person, case, role, "PROPOSED", source, tick)
    event = ParticipantEvent(f"{pid}:E001", "ROLE_PROPOSED", actor, tick,
                              "Participant role recorded as provisional", pid,
                              source_ref=source, source_version=source_version)
    return ParticipantRecord((item,), None, (), "NOT_ASSESSED", (source,), (event,),
                             source_versions=((source, source_version),))


def _append(record, *, event_id, kind, actor_ref, tick, reason, participant_id,
            purpose=None, channel=None, authority_ref=None, source_ref=None,
            source_version=None):
    event_id = _required(event_id, "event_id")
    if type(tick) is not int or tick < 0 or (record.events and tick < record.events[-1].tick):
        raise ParticipantError("event tick must be a non-negative monotonic integer")
    if any(e.event_id == event_id for e in record.events):
        raise ParticipantError("event IDs must be unique")
    return record.events + (ParticipantEvent(event_id, kind, _actor(actor_ref),
        tick, _required(reason, "reason"), participant_id,
        purpose, channel, authority_ref, source_ref, source_version),)


def change_role_status(record, *, participant_id, new_status, actor_ref,
                       tick, reason, event_id):
    if new_status not in ROLE_STATES:
        raise ParticipantError("unknown role status")
    role = next((r for r in record.roles if r.participant_id == participant_id), None)
    if role is None:
        raise ParticipantError("participant role not found")
    allowed = {
        "PROPOSED": {"ACTIVE", "DISPUTED", "WITHDRAWN", "MISTAKEN"},
        "ACTIVE": {"DISPUTED", "WITHDRAWN", "ENDED", "MISTAKEN"},
        "DISPUTED": {"ACTIVE", "WITHDRAWN", "ENDED", "MISTAKEN"},
        "WITHDRAWN": {"REOPENED"}, "ENDED": {"REOPENED"},
        "MISTAKEN": set(), "REOPENED": {"ACTIVE", "DISPUTED", "WITHDRAWN"},
    }
    if new_status not in allowed[role.status]:
        raise ParticipantError(f"invalid role transition: {role.status} -> {new_status}")
    events = _append(record, event_id=event_id, kind="ROLE_" + new_status,
        actor_ref=actor_ref, tick=tick, reason=reason, participant_id=participant_id)
    periods = role.effective_periods
    if new_status in {"ACTIVE", "REOPENED"}:
        if not periods or periods[-1][1] is not None:
            periods = periods + ((tick, None),)
    elif new_status in {"WITHDRAWN", "ENDED", "MISTAKEN"}:
        if periods and periods[-1][1] is None:
            periods = periods[:-1] + ((periods[-1][0], tick),)
    roles = tuple(
        replace(r, status=new_status, effective_periods=periods)
        if r.participant_id == participant_id else r
        for r in record.roles
    )
    return replace(record, roles=roles, events=events)


def add_role(record, *, participant_id, person_ref, case_id, role, source_ref,
             actor_ref, tick, reason, event_id, source_version=1):
    if role not in ROLES:
        raise ParticipantError("unsupported participant role")
    if type(source_version) is not int or source_version < 1:
        raise ParticipantError("source version must be a positive integer")
    pid = _required(participant_id, "participant_id")
    if any(r.participant_id == pid for r in record.roles):
        raise ParticipantError("participant IDs must be unique")
    if any(r.person_ref == person_ref and r.case_id == case_id and r.role == role
           and r.status in {"PROPOSED", "ACTIVE", "DISPUTED", "REOPENED"}
           for r in record.roles):
        raise ParticipantError("equivalent active role already exists")
    item = ParticipantRole(pid, _required(person_ref, "person_ref"),
        _required(case_id, "case_id"), role, "PROPOSED",
        _required(source_ref, "source_ref"), tick)
    events = _append(record, event_id=event_id, kind="ROLE_PROPOSED",
        actor_ref=actor_ref, tick=tick, reason=reason, participant_id=pid,
        source_ref=item.source_ref, source_version=source_version)
    return replace(record, roles=record.roles + (item,),
                   source_refs=record.source_refs + (item.source_ref,),
                   source_versions=record.source_versions + ((item.source_ref, source_version),),
                   events=events)


def set_contact_preferences(record, *, safe_contact_ref, allowed_methods,
                             actor_ref, tick, reason, event_id,
                             verification_state="UNVERIFIED", expires_tick=None):
    """Store a restricted reference, never raw phone/email/address values."""
    safe_ref = _required(safe_contact_ref, "safe_contact_ref") if safe_contact_ref else None
    methods = tuple(dict.fromkeys(_required(x, "contact_method") for x in allowed_methods))
    if verification_state not in {"UNVERIFIED", "VERIFIED"}:
        raise ParticipantError("contact verification must be UNVERIFIED or VERIFIED")
    if verification_state == "VERIFIED" and safe_ref is None:
        raise ParticipantError("a verified contact requires a restricted contact reference")
    if expires_tick is not None and (type(expires_tick) is not int or expires_tick <= tick):
        raise ParticipantError("contact expiry must be later than the current simulation tick")
    events = _append(record, event_id=event_id, kind="CONTACT_PREFERENCE_CHANGED",
        actor_ref=actor_ref, tick=tick, reason=reason,
        participant_id=record.roles[0].participant_id)
    return replace(record, safe_contact_ref=safe_ref,
                   allowed_contact_methods=methods, events=events,
                   contact_verification=verification_state,
                   contact_expires_tick=expires_tick)


def record_contact_outcome(record, *, outcome, actor_ref, tick, reason, event_id,
                           purpose, channel, authority_ref, source_ref=None,
                           source_version=1):
    if outcome not in CONTACT_OUTCOMES:
        raise ParticipantError("unknown contact outcome")
    if type(source_version) is not int or source_version < 1:
        raise ParticipantError("contact source version must be positive")
    source = _required(source_ref, "contact source") if source_ref else None
    events = _append(record, event_id=event_id, kind="CONTACT_" + outcome,
        actor_ref=actor_ref, tick=tick, reason=reason,
        participant_id=record.roles[0].participant_id,
        purpose=_required(purpose, "contact purpose"),
        channel=_required(channel, "contact channel"),
        authority_ref=_required(authority_ref, "contact authority"),
        source_ref=source, source_version=source_version if source else None)
    versions = record.source_versions + (() if not source or (source, source_version) in record.source_versions
                                         else ((source, source_version),))
    refs = record.source_refs + (() if not source or source in record.source_refs else (source,))
    return replace(record, events=events, source_refs=refs, source_versions=versions)


def set_needs_state(record, *, state, actor_ref, tick, reason, event_id):
    if state not in {"NOT_ASSESSED", "ASSESSED_NONE", "NEEDS_RECORDED", "DECLINED"}:
        raise ParticipantError("unknown needs state")
    events = _append(record, event_id=event_id, kind="NEEDS_" + state,
        actor_ref=actor_ref, tick=tick, reason=reason,
        participant_id=record.roles[0].participant_id)
    return replace(record, needs_state=state, events=events)


def record_need(record, *, category, detail, source_ref, attributed_to,
                actor_ref, tick, reason, event_id, source_version=1):
    category = _required(category, "need category")
    detail = _required(detail, "need detail")
    source = _required(source_ref, "need source")
    attribution = _required(attributed_to, "need attribution")
    if type(source_version) is not int or source_version < 1:
        raise ParticipantError("need source version must be positive")
    need = ParticipantNeed(category, detail, source, attribution, tick, source_version)
    events = _append(record, event_id=event_id, kind="NEED_DETAIL_RECORDED",
        actor_ref=actor_ref, tick=tick, reason=reason,
        participant_id=record.roles[0].participant_id, source_ref=source,
        source_version=source_version)
    return replace(record, needs_state="NEEDS_RECORDED",
                   needs_details=record.needs_details + (need,),
                   source_refs=record.source_refs + (() if source in record.source_refs else (source,)),
                   source_versions=record.source_versions + (() if (source, source_version) in record.source_versions else ((source, source_version),)),
                   events=events)


def record_safeguarding_concern(record, *, concern_id, basis, uncertainty,
                                source_ref, authority_ref, actor_ref, tick,
                                reason, event_id, source_version=1):
    cid = _required(concern_id, "concern_id")
    if any(item.concern_id == cid for item in record.safeguarding):
        raise ParticipantError("safeguarding concern ID must be unique")
    uncertainty = _required(uncertainty, "uncertainty")
    if type(source_version) is not int or source_version < 1:
        raise ParticipantError("safeguarding source version must be positive")
    item = SafeguardingConcern(cid, _required(basis, "safeguarding basis"),
        uncertainty, _required(source_ref, "safeguarding source"),
        _required(authority_ref, "safeguarding authority"), "OPEN", tick, source_version)
    events = _append(record, event_id=event_id, kind="SAFEGUARDING_CONCERN_RECORDED",
        actor_ref=actor_ref, tick=tick, reason=reason,
        participant_id=record.roles[0].participant_id, authority_ref=authority_ref,
        source_ref=item.source_ref, source_version=source_version)
    return replace(record, safeguarding=record.safeguarding + (item,),
                   source_refs=record.source_refs + (() if item.source_ref in record.source_refs else (item.source_ref,)),
                   source_versions=record.source_versions + (() if (item.source_ref, source_version) in record.source_versions else ((item.source_ref, source_version),)),
                   events=events)


def update_safeguarding_status(record, *, concern_id, status, actor_ref,
                               tick, reason, event_id, authority_ref):
    allowed = {"OPEN": {"REVIEWED", "MITIGATED", "REFERRED", "CLOSED"},
               "REVIEWED": {"MITIGATED", "REFERRED", "CLOSED"},
               "MITIGATED": {"REVIEWED", "CLOSED"},
               "REFERRED": {"REVIEWED", "MITIGATED", "CLOSED"},
               "CLOSED": {"REVIEWED"}}
    if status not in {"OPEN", "REVIEWED", "MITIGATED", "REFERRED", "CLOSED"}:
        raise ParticipantError("unknown safeguarding status")
    concern = next((x for x in record.safeguarding if x.concern_id == concern_id), None)
    if concern is None or status not in allowed[concern.status]:
        raise ParticipantError("invalid safeguarding concern transition")
    _required(authority_ref, "safeguarding authority")
    events = _append(record, event_id=event_id, kind="SAFEGUARDING_" + status,
        actor_ref=actor_ref, tick=tick, reason=reason,
        participant_id=record.roles[0].participant_id, authority_ref=authority_ref)
    changed = replace(concern, status=status)
    return replace(record, safeguarding=tuple(changed if x.concern_id == concern_id else x
                                               for x in record.safeguarding),
                   events=events)


def create_support_referral(record, *, referral_id, provider_ref, purpose,
                            consent_state, authority_ref, disclosure_refs,
                            actor_ref, tick, reason, event_id):
    rid = _required(referral_id, "referral_id")
    if any(x.referral_id == rid for x in record.referrals):
        raise ParticipantError("referral ID must be unique")
    if consent_state not in {"GIVEN", "NOT_REQUIRED", "PENDING", "DECLINED"}:
        raise ParticipantError("unknown referral consent state")
    disclosures = tuple(dict.fromkeys(_required(x, "disclosure reference") for x in disclosure_refs))
    if consent_state == "DECLINED":
        raise ParticipantError("a declined referral cannot be sent")
    referral = SupportReferral(rid, _required(provider_ref, "provider_ref"),
        _required(purpose, "referral purpose"), consent_state,
        _required(authority_ref, "referral authority"), disclosures,
        "PROPOSED", tick)
    events = _append(record, event_id=event_id, kind="SUPPORT_REFERRAL_PROPOSED",
        actor_ref=actor_ref, tick=tick, reason=reason,
        participant_id=record.roles[0].participant_id, authority_ref=authority_ref,
        purpose=purpose, source_ref=disclosures[0] if disclosures else None)
    return replace(record, referrals=record.referrals + (referral,), events=events)


def update_referral_consent(record, *, referral_id, consent_state, actor_ref,
                           tick, reason, event_id):
    if consent_state not in {"GIVEN", "NOT_REQUIRED", "DECLINED"}:
        raise ParticipantError("consent update must be GIVEN, NOT_REQUIRED or DECLINED")
    referral = next((x for x in record.referrals if x.referral_id == referral_id), None)
    if referral is None or referral.consent_state != "PENDING" or referral.status != "PROPOSED":
        raise ParticipantError("only a proposed referral with pending consent can be updated")
    status = "DECLINED" if consent_state == "DECLINED" else referral.status
    changed = replace(referral, consent_state=consent_state, status=status)
    events = _append(record, event_id=event_id, kind="SUPPORT_REFERRAL_CONSENT_" + consent_state,
        actor_ref=actor_ref, tick=tick, reason=reason,
        participant_id=record.roles[0].participant_id,
        authority_ref=referral.authority_ref, purpose=referral.purpose)
    return replace(record, referrals=tuple(changed if x.referral_id == referral_id else x
                                            for x in record.referrals),
                   events=events)


def progress_support_referral(record, *, referral_id, status, actor_ref,
                              tick, reason, event_id, outcome=None):
    allowed = {"PROPOSED": {"SENT", "CANCELLED"},
               "SENT": {"DELIVERED", "DECLINED", "CANCELLED"},
               "DELIVERED": {"ACKNOWLEDGED", "ACCEPTED", "DECLINED", "CANCELLED"},
               "ACKNOWLEDGED": {"ACCEPTED", "DECLINED", "CANCELLED"},
               "ACCEPTED": {"COMPLETED", "CANCELLED"},
               "DECLINED": set(), "COMPLETED": set(), "CANCELLED": set()}
    referral = next((x for x in record.referrals if x.referral_id == referral_id), None)
    if referral is None or status not in allowed.get(referral.status, set()):
        raise ParticipantError("invalid support referral transition")
    if status == "SENT" and referral.consent_state not in {"GIVEN", "NOT_REQUIRED"}:
        raise ParticipantError("referral cannot be sent without consent or recorded authority")
    changed = replace(referral, status=status,
                      outcome=_required(outcome, "referral outcome") if outcome else referral.outcome)
    events = _append(record, event_id=event_id, kind="SUPPORT_REFERRAL_" + status,
        actor_ref=actor_ref, tick=tick, reason=reason,
        participant_id=record.roles[0].participant_id, authority_ref=referral.authority_ref,
        purpose=referral.purpose)
    return replace(record, referrals=tuple(changed if x.referral_id == referral_id else x
                                            for x in record.referrals),
                   events=events)


def set_confidentiality(record, *, state, authority_ref, actor_ref, tick,
                        reason, event_id):
    if state not in {"OPEN", "RESTRICTED", "SEALED"}:
        raise ParticipantError("unknown confidentiality state")
    _required(authority_ref, "confidentiality authority")
    events = _append(record, event_id=event_id, kind="CONFIDENTIALITY_" + state,
        actor_ref=actor_ref, tick=tick, reason=reason,
        participant_id=record.roles[0].participant_id, authority_ref=authority_ref)
    return replace(record, confidentiality_state=state, events=events)


def link_source(record, *, source_ref, actor_ref, tick, reason, event_id,
                source_version=1):
    source = _required(source_ref, "source_ref")
    if type(source_version) is not int or source_version < 1:
        raise ParticipantError("source version must be a positive integer")
    if source in record.source_refs:
        raise ParticipantError("source already linked")
    event = ParticipantEvent(event_id, "SOURCE_LINKED", _actor(actor_ref), tick,
        _required(reason, "reason"), record.roles[0].participant_id,
        source_ref=source, source_version=source_version)
    if type(tick) is not int or (record.events and tick < record.events[-1].tick):
        raise ParticipantError("event tick must be monotonic")
    if any(e.event_id == event_id for e in record.events):
        raise ParticipantError("event IDs must be unique")
    return replace(record, source_refs=record.source_refs + (source,),
                   source_versions=record.source_versions + ((source, source_version),),
                   events=record.events + (event,))



class BP17AccessError(PermissionError):
    """Participant information disclosure was denied."""


def authorised_participant_view_bp42(record: ParticipantRecord, *,
                                     participant_id: str, actor,
                                     policy, purpose: str = "participant_record_access",
                                     fields: tuple[str, ...] = (
                                         "roles", "needs_state", "source_refs",
                                         "events", "contact_verification",
                                         "confidentiality_state",
                                     )) -> dict:
    """Return a recipient-specific BP42 projection of a participant record."""
    from dataclasses import asdict
    from runtime.bp42_game_access import (
        GameAccessError, GameAccessPolicy, GameActor,
    )
    if not isinstance(record, ParticipantRecord):
        raise BP17AccessError("a canonical BP17 participant record is required")
    if not isinstance(actor, GameActor) or not isinstance(policy, GameAccessPolicy):
        raise BP17AccessError("canonical BP42 actor and policy are required")
    pid = _required(participant_id, "participant_id")
    role = next((item for item in record.roles if item.participant_id == pid), None)
    if role is None:
        raise BP17AccessError("participant role is not part of this record")
    if not isinstance(purpose, str) or not purpose.strip():
        raise BP17AccessError("a declared participant access purpose is required")
    if not isinstance(fields, tuple) or not fields or len(set(fields)) != len(fields):
        raise BP17AccessError("an explicit unique field projection is required")
    resource = f"case/{role.case_id}/participant/{pid}"
    try:
        policy.require(actor, action="participant.read",
                       resource=resource, purpose=purpose)
        sources = tuple(dict.fromkeys(
            tuple(record.source_refs) + (role.case_id, role.person_ref)
            + tuple(item.source_ref for item in record.roles)
            + tuple(item.source_ref for item in record.needs_details)
            + tuple(item.source_ref for item in record.safeguarding)
            + tuple(ref for item in record.safeguarding for ref in (item.authority_ref,))
            + tuple(ref for item in record.referrals
                    for ref in (item.provider_ref, item.authority_ref) + tuple(item.disclosure_refs))
            + tuple(ref for event in record.events
                    for ref in (getattr(event, "source_ref", None),) if ref)
            + ((record.safe_contact_ref,) if record.safe_contact_ref else ())
        ))
        policy.require_sources(
            actor, sources, action="read", purpose=f"{purpose}:source",
        )
        payload = asdict(record)
        if any(name not in payload for name in fields):
            raise BP17AccessError("requested participant field is not part of the record")
        return policy.filter_fields(
            actor, {name: payload[name] for name in fields},
            action="participant.read_field", resource=resource,
            purpose=purpose,
        )
    except GameAccessError as exc:
        raise BP17AccessError("BP42 denied participant disclosure") from exc
