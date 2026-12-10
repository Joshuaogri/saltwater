"""Compact, text-first BP19 interview records for fictional Saltwater.
References existing BP03 people, BP15 cases and BP17/BP18 roles. It does not
create identities, decide guilt, read hidden truth, or store audio/video.
"""
from dataclasses import dataclass, replace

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


def _actor(value):
    if value != "player" and not (isinstance(value, str) and value.startswith("npc-director:") and value.split(":", 1)[1].strip()):
        raise InterviewError("actor must be player or NPC Director")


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
    if isinstance(tick, bool) or not isinstance(tick, int) or tick <= max(record.events[-1].tick, record.turns[-1].tick if record.turns else -1):
        raise InterviewError("event tick must increase beyond the latest interview event or turn")
    if not isinstance(event_id, str) or not event_id.strip() or event_id in {e.event_id for e in record.events}:
        raise InterviewError("event ID must be new and non-empty")
    event = InterviewEvent(event_id, actor, tick, "STATE_CHANGED", detail or state)
    return replace(record, state=state, events=record.events + (event,))


def add_turn(record, *, turn_id, speaker_ref, kind, content, tick, source_ref=None):
    if record.state != "ACTIVE":
        raise InterviewError("turns can only be added to an active interview")
    if not all(isinstance(v, str) and v.strip() for v in (turn_id, speaker_ref, content)):
        raise InterviewError("turn, speaker and content are required")
    if speaker_ref not in record.participants:
        raise InterviewError("speaker must be a registered participant")
    if kind not in TURN_KINDS:
        raise InterviewError("unknown turn kind")
    latest_tick = max(
        [event.tick for event in record.events]
        + [turn.tick for turn in record.turns]
    )
    if isinstance(tick, bool) or not isinstance(tick, int) or tick <= latest_tick:
        raise InterviewError("turn tick must increase beyond the latest interview event or turn")
    if turn_id in {t.turn_id for t in record.turns}:
        raise InterviewError("turn ID must be unique")
    if source_ref is not None and (not isinstance(source_ref, str) or not source_ref.strip()):
        raise InterviewError("source reference must be non-empty")
    turn = InterviewTurn(turn_id, speaker_ref, kind, content, tick, source_ref)
    return replace(record, turns=record.turns + (turn,))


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
    latest_tick = max([event.tick for event in record.events] + [turn.tick for turn in record.turns])
    if isinstance(tick, bool) or not isinstance(tick, int) or tick <= latest_tick:
        raise InterviewError("notice tick must increase beyond the latest interview event or turn")
    detail = f"{status}|{notice}|recipient={recipient_ref}|authority={authority_ref}"
    event = InterviewEvent(event_id, actor, tick, "NOTICE_" + status, detail)
    return replace(record, events=record.events + (event,))


def assign_participant_role(record, *, person_ref, role, actor, tick, event_id):
    """Record a simple episode-specific role for an existing participant."""
    _actor(actor)
    allowed = {"INTERVIEWEE", "INTERVIEWER", "RECORDER", "INTERPRETER",
               "REPRESENTATIVE", "SUPPORT", "OBSERVER"}
    if person_ref not in record.participants:
        raise InterviewError("role assignment requires a registered participant")
    if role not in allowed:
        raise InterviewError("unknown interview participant role")
    if not isinstance(event_id, str) or not event_id.strip() or event_id in {e.event_id for e in record.events}:
        raise InterviewError("event ID must be new and non-empty")
    latest_tick = max([event.tick for event in record.events] + [turn.tick for turn in record.turns])
    if isinstance(tick, bool) or not isinstance(tick, int) or tick <= latest_tick:
        raise InterviewError("role tick must increase beyond the latest interview event or turn")
    roles = dict(record.participant_roles)
    roles[person_ref] = role
    event = InterviewEvent(event_id, actor, tick, "PARTICIPANT_ROLE_ASSIGNED",
                          f"participant={person_ref}|role={role}")
    return replace(record, participant_roles=tuple(sorted(roles.items())),
                   events=record.events + (event,))