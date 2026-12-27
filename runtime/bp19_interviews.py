"""Compact, text-first BP19 interview records for fictional Saltwater.
References existing BP03 people, BP15 cases and BP17/BP18 roles. It does not
create identities, decide guilt, read hidden truth, or store audio/video.
"""
from dataclasses import asdict, dataclass, replace
from hashlib import sha256

from runtime.bp42_game_access import is_hidden_truth_resource

STATES = frozenset({"PLANNED", "ACTIVE", "PAUSED", "COMPLETED", "CANCELLED", "TERMINATED"})
_ALLOWED = {
    "PLANNED": {"ACTIVE", "CANCELLED"},
    "ACTIVE": {"PAUSED", "COMPLETED", "CANCELLED", "TERMINATED"},
    "PAUSED": {"ACTIVE", "CANCELLED", "TERMINATED"},
    "COMPLETED": set(), "CANCELLED": set(), "TERMINATED": set(),
}
TURN_KINDS = frozenset({"QUESTION", "ANSWER", "NON_ANSWER", "VOLUNTEERED", "CLARIFICATION", "NOTE", "BREAK", "INTERRUPTION"})


class InterviewError(ValueError):
    """Invalid interview record or event."""


@dataclass(frozen=True)
class InterviewTurn:
    turn_id: str
    speaker_ref: str
    kind: str
    content: str
    tick: int
    source_ref: str | None = None


@dataclass(frozen=True)
class InterviewEvent:
    event_id: str
    actor: str
    tick: int
    action: str
    detail: str = ""


@dataclass(frozen=True)
class Interview:
    interview_id: str
    case_id: str
    participants: tuple[str, ...]
    purpose: str
    state: str
    created_actor: str
    created_tick: int
    turns: tuple[InterviewTurn, ...]
    events: tuple[InterviewEvent, ...]
    participant_roles: tuple[tuple[str, str], ...] = ()
    derivatives: tuple["InterviewDerivative", ...] = ()


@dataclass(frozen=True)
class InterviewDerivative:
    derivative_id: str
    kind: str
    content: str
    source_turn_ids: tuple[str, ...]
    actor: str
    tick: int
    source_language: str | None = None
    target_language: str | None = None


def _actor(value):
    if value != "player" and not (isinstance(value, str) and value.startswith("npc-director:") and value.split(":", 1)[1].strip()):
        raise InterviewError("actor must be player or NPC Director")


def _latest_tick(record):
    return max(
        [event.tick for event in record.events]
        + [turn.tick for turn in record.turns]
        + [item.tick for item in record.derivatives]
    )


def create_interview(*, interview_id, case_id, participants, purpose, actor, tick, event_id):
    _actor(actor)
    vals = (interview_id, case_id, purpose, event_id)
    if any(not isinstance(v, str) or not v.strip() for v in vals):
        raise InterviewError("interview, case, purpose and event IDs are required")
    people = tuple(participants)
    if not people or any(not isinstance(p, str) or not p.strip() for p in people) or len(set(people)) != len(people):
        raise InterviewError("unique participant references are required")
    if isinstance(tick, bool) or not isinstance(tick, int) or tick < 0:
        raise InterviewError("tick must be a non-negative integer")
    event = InterviewEvent(event_id, actor, tick, "CREATED", purpose)
    return Interview(interview_id, case_id, people, purpose, "PLANNED", actor, tick, (), (event,))


def change_state(record, *, state, actor, tick, event_id, detail=""):
    _actor(actor)
    if state not in STATES or state not in _ALLOWED.get(record.state, set()):
        raise InterviewError("invalid interview lifecycle transition")
    if isinstance(tick, bool) or not isinstance(tick, int) or tick <= _latest_tick(record):
        raise InterviewError("event tick must increase beyond the latest interview event or turn")
    if not isinstance(event_id, str) or not event_id.strip() or event_id in {e.event_id for e in record.events}:
        raise InterviewError("event ID must be new and non-empty")
    event = InterviewEvent(event_id, actor, tick, "STATE_CHANGED", detail or state)
    return replace(record, state=state, events=record.events + (event,))


def _append_turn(record, *, turn_id, speaker_ref, kind, content, tick, source_ref=None):
    if record.state != "ACTIVE":
        raise InterviewError("turns can only be added to an active interview")
    if not all(isinstance(v, str) and v.strip() for v in (turn_id, speaker_ref, content)):
        raise InterviewError("turn, speaker and content are required")
    if speaker_ref not in record.participants:
        raise InterviewError("speaker must be a registered participant")
    if kind not in TURN_KINDS:
        raise InterviewError("unknown turn kind")
    latest_tick = _latest_tick(record)
    if isinstance(tick, bool) or not isinstance(tick, int) or tick <= latest_tick:
        raise InterviewError("turn tick must increase beyond the latest interview event or turn")
    if turn_id in {t.turn_id for t in record.turns}:
        raise InterviewError("turn ID must be unique")
    if source_ref is not None and (not isinstance(source_ref, str) or not source_ref.strip()):
        raise InterviewError("source reference must be non-empty")
    turn = InterviewTurn(turn_id, speaker_ref, kind, content, tick, source_ref)
    return replace(record, turns=record.turns + (turn,))


def add_turn(record, *, turn_id, speaker_ref, kind, content, tick, source_ref=None):
    """Append a player/ordinary participant turn; NPCs use add_npc_turn."""
    if isinstance(speaker_ref, str) and speaker_ref.startswith("npc:"):
        raise InterviewError("NPC turns must pass the known-source check")
    return _append_turn(record, turn_id=turn_id, speaker_ref=speaker_ref, kind=kind,
                        content=content, tick=tick, source_ref=source_ref)


def append_correction(record, *, turn_id, speaker_ref, content, tick, source_ref=None):
    original = next((t for t in record.turns if t.turn_id == turn_id), None)
    if original is None:
        raise InterviewError("original turn does not exist")
    return add_turn(record, turn_id=f"{turn_id}:correction:{len(record.turns)}",
                    speaker_ref=speaker_ref, kind="CLARIFICATION", content=content,
                    tick=tick, source_ref=source_ref or original.source_ref)


def record_notice(record, *, notice, recipient_ref, authority_ref, actor, tick, event_id, status="DELIVERED"):
    """Append a fictional procedural-notice event without assuming legal rules."""
    _actor(actor)
    if record.state not in {"PLANNED", "ACTIVE", "PAUSED"}:
        raise InterviewError("notices can only be recorded on an open interview")
    if not all(isinstance(v, str) and v.strip() for v in
               (notice, recipient_ref, authority_ref, event_id)):
        raise InterviewError("notice, recipient, authority and event IDs are required")
    if recipient_ref not in record.participants:
        raise InterviewError("notice recipient must be a registered participant")
    if status not in {"PREPARED", "DELIVERED", "ACKNOWLEDGED", "DISPUTED"}:
        raise InterviewError("unknown notice status")
    if event_id in {event.event_id for event in record.events}:
        raise InterviewError("event ID must be unique")
    latest_tick = _latest_tick(record)
    if isinstance(tick, bool) or not isinstance(tick, int) or tick <= latest_tick:
        raise InterviewError("notice tick must increase beyond the latest interview event or turn")
    detail = f"{status}|{notice}|recipient={recipient_ref}|authority={authority_ref}"
    event = InterviewEvent(event_id, actor, tick, "NOTICE_" + status, detail)
    return replace(record, events=record.events + (event,))


def assign_participant_role(record, *, person_ref, role, actor, tick, event_id):
    """Record a simple episode-specific role for an existing participant."""
    _actor(actor)
    if record.state not in {"PLANNED", "ACTIVE", "PAUSED"}:
        raise InterviewError("participant roles can only change on an open interview")
    allowed = {"INTERVIEWEE", "INTERVIEWER", "RECORDER", "INTERPRETER",
               "REPRESENTATIVE", "SUPPORT", "OBSERVER"}
    if person_ref not in record.participants:
        raise InterviewError("role assignment requires a registered participant")
    if role not in allowed:
        raise InterviewError("unknown interview participant role")
    if not isinstance(event_id, str) or not event_id.strip() or event_id in {e.event_id for e in record.events}:
        raise InterviewError("event ID must be new and non-empty")
    latest_tick = _latest_tick(record)
    if isinstance(tick, bool) or not isinstance(tick, int) or tick <= latest_tick:
        raise InterviewError("role tick must increase beyond the latest interview event or turn")
    roles = dict(record.participant_roles)
    roles[person_ref] = role
    event = InterviewEvent(event_id, actor, tick, "PARTICIPANT_ROLE_ASSIGNED",
                          f"participant={person_ref}|role={role}")
    return replace(record, participant_roles=tuple(sorted(roles.items())),
                   events=record.events + (event,))

def record_derivative(record, *, derivative_id, kind, content, source_turn_ids, actor, tick,
                      source_language=None, target_language=None):
    """Append a clearly labelled transcript, translation, summary or adopted statement."""
    _actor(actor)
    if record.state not in {"PLANNED", "ACTIVE", "PAUSED"}:
        raise InterviewError("derivatives can only be added to an open interview")
    allowed = {"TRANSCRIPT", "TRANSLATION", "SUMMARY", "ADOPTED_STATEMENT"}
    if kind not in allowed:
        raise InterviewError("unknown interview derivative kind")
    derivative_event_id = f"derivative:{derivative_id}"
    if (not isinstance(derivative_id, str) or not derivative_id.strip()
            or derivative_id in {d.derivative_id for d in record.derivatives}
            or derivative_event_id in {event.event_id for event in record.events}):
        raise InterviewError("derivative ID and its event ID must be new and non-empty")
    if not isinstance(content, str) or not content.strip():
        raise InterviewError("derivative content is required")
    sources = tuple(source_turn_ids)
    known = {turn.turn_id for turn in record.turns}
    if not sources or len(set(sources)) != len(sources) or any(source not in known for source in sources):
        raise InterviewError("derivative must reference existing unique source turns")
    for language in (source_language, target_language):
        if language is not None and (not isinstance(language, str) or not language.strip()):
            raise InterviewError("language labels must be non-empty when supplied")
    if kind == "TRANSLATION" and (not source_language or not target_language):
        raise InterviewError("translations require source and target language labels")
    latest_tick = _latest_tick(record)
    if isinstance(tick, bool) or not isinstance(tick, int) or tick <= latest_tick:
        raise InterviewError("derivative tick must increase beyond the latest interview record")
    item = InterviewDerivative(derivative_id, kind, content, sources, actor, tick,
                               source_language, target_language)
    event = InterviewEvent(derivative_event_id, actor, tick, "DERIVATIVE_ADDED",
                           f"kind={kind}|sources={','.join(sources)}")
    return replace(record, derivatives=record.derivatives + (item,),
                   events=record.events + (event,))


def record_dispute(record, *, dispute_id, target_ref, reason, status, actor, tick):
    """Append a correction/adoption/translation dispute without rewriting its source."""
    _actor(actor)
    if record.state not in {"PLANNED", "ACTIVE", "PAUSED"}:
        raise InterviewError("disputes can only be recorded on an open interview")
    if not isinstance(dispute_id, str) or not dispute_id.strip() or dispute_id in {e.event_id for e in record.events}:
        raise InterviewError("dispute ID must be new and non-empty")
    if not isinstance(target_ref, str) or not target_ref.strip() or not isinstance(reason, str) or not reason.strip():
        raise InterviewError("dispute target and reason are required")
    known_targets = {turn.turn_id for turn in record.turns} | {item.derivative_id for item in record.derivatives}
    if target_ref not in known_targets:
        raise InterviewError("dispute must reference an existing original or derivative record")
    if status not in {"OPEN", "RESOLVED", "WITHDRAWN", "REFUSED_TO_ADOPT"}:
        raise InterviewError("unknown dispute status")
    latest_tick = _latest_tick(record)
    if isinstance(tick, bool) or not isinstance(tick, int) or tick <= latest_tick:
        raise InterviewError("dispute tick must increase beyond the latest interview record")
    event = InterviewEvent(dispute_id, actor, tick, "RECORD_DISPUTE",
                           f"target={target_ref}|status={status}|reason={reason}")
    return replace(record, events=record.events + (event,))


def _is_hidden_truth_source(source_ref: str) -> bool:
    value = source_ref.strip()
    while value.casefold().startswith("source:"):
        value = value[len("source:"):]
    return value.casefold().startswith("bp14:") or is_hidden_truth_resource(value)


def add_npc_turn(record, *, turn_id, speaker_ref, kind, content, tick,
                 source_ref=None, known_source_refs=()):
    """Record an NPC answer only from known sources, or a source-free non-answer."""
    if not isinstance(speaker_ref, str) or not speaker_ref.startswith("npc:"):
        raise InterviewError("NPC turn speaker must use an NPC reference")
    if kind == "NON_ANSWER":
        if source_ref is not None or known_source_refs not in ((), [], set(), frozenset()):
            raise InterviewError("a non-answer must not imply a supporting source")
        return _append_turn(
            record, turn_id=turn_id, speaker_ref=speaker_ref, kind=kind,
            content=content, tick=tick, source_ref=None,
        )
    if not isinstance(source_ref, str) or not source_ref.strip():
        raise InterviewError("NPC answer requires a known source reference")
    if not isinstance(known_source_refs, (tuple, list, set, frozenset)):
        raise InterviewError("NPC known sources must be an explicit collection")
    if any(not isinstance(ref, str) or not ref.strip() for ref in known_source_refs):
        raise InterviewError("NPC known sources must contain non-empty source references")
    if source_ref not in known_source_refs:
        raise InterviewError("NPC cannot answer from an undisclosed or unknown source")
    if _is_hidden_truth_source(source_ref) or any(
        _is_hidden_truth_source(ref) for ref in known_source_refs
    ):
        raise InterviewError("NPC interview turns cannot cite hidden occurrence truth")
    return _append_turn(record, turn_id=turn_id, speaker_ref=speaker_ref, kind=kind,
                        content=content, tick=tick, source_ref=source_ref)


class PostgresInterviewStore:
    """Small BP19 adapter over the existing append-only BP38 record store."""

    OWNER_DOMAIN = "investigations"
    RECORD_TYPE = "interview.session"

    def __init__(self, record_store, *, actor_ref: str):
        if not callable(getattr(record_store, "create_record", None)) or not callable(
            getattr(record_store, "correct_record", None)
        ) or not callable(getattr(record_store, "find_by_reference", None)):
            raise InterviewError("BP38 record store does not support interview persistence")
        if (not isinstance(actor_ref, str)
                or not (actor_ref.startswith("player:") or actor_ref.startswith("npc-director:"))):
            raise InterviewError("a canonical BP42 actor reference is required")
        self._records = record_store
        self._actor_ref = actor_ref

    @staticmethod
    def _reference(interview_id):
        digest = sha256(interview_id.encode("utf-8")).hexdigest()[:32]
        return f"bp19:interview:{digest}"

    @staticmethod
    def _decode(payload):
        try:
            return Interview(
                interview_id=payload["interview_id"],
                case_id=payload["case_id"],
                participants=tuple(payload["participants"]),
                purpose=payload["purpose"],
                state=payload["state"],
                created_actor=payload["created_actor"],
                created_tick=payload["created_tick"],
                turns=tuple(InterviewTurn(**item) for item in payload.get("turns", ())),
                events=tuple(InterviewEvent(**item) for item in payload.get("events", ())),
                participant_roles=tuple(tuple(item) for item in payload.get("participant_roles", ())),
                derivatives=tuple(InterviewDerivative(
                    **{**item, "source_turn_ids": tuple(item["source_turn_ids"])}
                ) for item in payload.get("derivatives", ())),
            )
        except (KeyError, TypeError, ValueError) as exc:
            raise InterviewError("stored interview record is invalid") from exc

    def list(self):
        list_records = getattr(self._records, "list_records", None)
        if not callable(list_records):
            raise InterviewError("BP38 record store does not support interview listing")
        return tuple(
            self._decode(item.payload())
            for item in list_records(self.OWNER_DOMAIN, self.RECORD_TYPE, actor_ref=self._actor_ref)
        )

    def get(self, interview_id):
        reference = self._reference(interview_id)
        matches = self._records.find_by_reference(reference, actor_ref=self._actor_ref)
        if not matches:
            return None
        record = self._records.get_record(matches[-1].record_id, actor_ref=self._actor_ref)
        interview = self._decode(record.payload())
        if interview.interview_id != interview_id:
            raise InterviewError("stored interview reference does not match its ID")
        return interview

    def save(self, interview):
        if not isinstance(interview, Interview):
            raise InterviewError("a valid interview record is required")
        reference = self._reference(interview.interview_id)
        payload = asdict(interview)
        actor = "player"
        tick = _latest_tick(interview)
        matches = self._records.find_by_reference(reference, actor_ref=self._actor_ref)
        if not matches:
            self._records.create_record(
                owner_domain=self.OWNER_DOMAIN,
                record_type=self.RECORD_TYPE,
                schema_version=1,
                payload=payload,
                references=(reference,),
                source_ref=reference,
                actor_ref=actor,
                authorization_actor_ref=self._actor_ref,
                recorded_tick=tick,
                idempotency_key=f"bp19:create:{sha256(interview.interview_id.encode()).hexdigest()[:32]}",
            )
            return interview
        latest = self._records.get_record(matches[-1].record_id, actor_ref=self._actor_ref)
        self._records.correct_record(
            latest.record_id,
            payload=payload,
            references=(reference,),
            source_ref=reference,
            actor_ref=actor,
            authorization_actor_ref=self._actor_ref,
            recorded_tick=tick,
            reason=f"BP19 interview update: {interview.state}",
            idempotency_key=(
                f"bp19:save:{sha256(interview.interview_id.encode()).hexdigest()[:24]}:"
                f"{latest.version + 1}"
            ),
        )
        return interview



class BP19AccessError(PermissionError):
    """Interview information disclosure was denied."""


def prepare_interview_output(policy, *, actor, interview: Interview,
                             action: str, purpose: str,
                             fields: tuple[str, ...]) -> dict:
    """Project interview records only after BP42 record, participant and source checks."""
    from dataclasses import asdict
    from runtime.bp42_game_access import (
        GameAccessError, GameAccessPolicy, GameActor,
    )
    if not isinstance(policy, GameAccessPolicy) or not isinstance(actor, GameActor):
        raise BP19AccessError("canonical BP42 policy and actor are required")
    if not isinstance(interview, Interview):
        raise BP19AccessError("a canonical interview record is required")
    if action not in {"read", "export"}:
        raise BP19AccessError("unsupported interview output action")
    if not isinstance(purpose, str) or not purpose.strip():
        raise BP19AccessError("a declared interview access purpose is required")
    if not isinstance(fields, tuple) or not fields or len(set(fields)) != len(fields):
        raise BP19AccessError("an explicit unique field projection is required")
    payload = asdict(interview)
    if any(name not in payload for name in fields):
        raise BP19AccessError("requested interview field is not part of the record")
    sources = tuple(dict.fromkeys(
        (interview.case_id,) + tuple(interview.participants)
        + tuple(turn.source_ref for turn in interview.turns if turn.source_ref)
    ))
    try:
        policy.require(actor, action=action,
                       resource=f"interview:{interview.interview_id}", purpose=purpose)
        if sources:
            policy.require_sources(
                actor, sources, action="read", purpose=f"{purpose}:source",
            )
        return policy.filter_fields(
            actor, {name: payload[name] for name in fields},
            action="interview.read_field",
            resource=f"interview:{interview.interview_id}", purpose=purpose,
        )
    except GameAccessError as exc:
        raise BP19AccessError("BP42 denied interview disclosure") from exc
