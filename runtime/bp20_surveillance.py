"""BP20 compact, text-first surveillance records for fictional Saltwater.

This is a record-keeping game mechanic, not real-world surveillance guidance.
It links existing BP15 cases and BP16 investigations; it does not reveal
BP14 hidden truth, identify people automatically, or store audio/video.
Durable persistence belongs to BP38/BP39.
"""
from __future__ import annotations
from dataclasses import dataclass, replace

METHODS = frozenset({"PHYSICAL", "FIXED_SOURCE", "MOBILE_SOURCE"})
STATES = frozenset({"PLANNED", "AUTHORIZED", "ACTIVE", "PAUSED", "COMPLETED", "CANCELLED"})
SOURCE_STATES = frozenset({"AVAILABLE", "DEGRADED", "UNAVAILABLE", "RETIRED"})


class SurveillanceError(ValueError):
    """Invalid fictional surveillance record or action."""


def _required(value: str, field: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise SurveillanceError(f"{field} is required")
    return value.strip()


def _actor(value: str) -> str:
    value = _required(value, "actor_ref")
    if value == "player" or (value.startswith("npc-director:") and value[13:].strip()):
        return value
    raise PermissionError("actor must be the player or an NPC Director actor")


def _tick(value: int, minimum: int = 0) -> int:
    if type(value) is not int or value < minimum:
        raise SurveillanceError("tick must be a valid non-negative, monotonic integer")
    return value


@dataclass(frozen=True, slots=True)
class SurveillanceSource:
    source_id: str
    source_type: str
    description: str
    location_ref: str
    limitations: str
    owner_ref: str
    effective_from_tick: int
    effective_to_tick: int | None = None
    status: str = "AVAILABLE"


@dataclass(frozen=True, slots=True)
class Observation:
    observation_id: str
    source_id: str
    observer_ref: str
    tick: int
    description: str
    certainty: str
    limitation: str
    context: str
    method: str


@dataclass(frozen=True, slots=True)
class SurveillanceDerivative:
    derivative_id: str
    content: str
    source_observation_ids: tuple[str, ...]
    actor_ref: str
    tick: int


@dataclass(frozen=True, slots=True)
class SurveillanceEvent:
    event_id: str
    kind: str
    actor_ref: str
    tick: int
    reason: str


@dataclass(frozen=True, slots=True)
class SurveillanceOperation:
    operation_id: str
    case_id: str
    investigation_id: str
    purpose: str
    authority_ref: str
    scope: str
    start_tick: int
    end_tick: int | None
    status: str
    sources: tuple[SurveillanceSource, ...]
    observations: tuple[Observation, ...]
    events: tuple[SurveillanceEvent, ...]
    external_source_refs: tuple[str, ...] = ()
    derivatives: tuple[SurveillanceDerivative, ...] = ()


def _event(op: SurveillanceOperation, *, event_id: str, kind: str,
           actor_ref: str, tick: int, reason: str) -> tuple[SurveillanceEvent, ...]:
    event_id = _required(event_id, "event_id")
    _tick(tick, op.start_tick)
    if op.events and tick < op.events[-1].tick:
        raise SurveillanceError("event ticks must be monotonic")
    if any(e.event_id == event_id for e in op.events):
        raise SurveillanceError("event IDs must be unique")
    return op.events + (SurveillanceEvent(event_id, kind, _actor(actor_ref),
                                          tick, _required(reason, "reason")),)


def create_operation(*, operation_id: str, case_id: str, investigation_id: str,
                     purpose: str, authority_ref: str, scope: str,
                     actor_ref: str, tick: int, event_id: str) -> SurveillanceOperation:
    """Create a planned operation with an explicit fictional authority reference."""
    tick = _tick(tick)
    actor = _actor(actor_ref)
    op = SurveillanceOperation(
        _required(operation_id, "operation_id"),
        _required(case_id, "case_id"),
        _required(investigation_id, "investigation_id"),
        _required(purpose, "purpose"),
        _required(authority_ref, "authority_ref"),
        _required(scope, "scope"),
        tick, None, "PLANNED", (), (), (),
    )
    return replace(op, events=_event(op, event_id=event_id,
        kind="OPERATION_CREATED", actor_ref=actor, tick=tick, reason="Planned"))


def register_source(op: SurveillanceOperation, *, source_id: str, source_type: str,
                    description: str, location_ref: str, limitations: str,
                    actor_ref: str, tick: int, event_id: str,
                    owner_ref: str | None = None,
                    effective_from_tick: int | None = None,
                    effective_to_tick: int | None = None) -> SurveillanceOperation:
    if op.status not in {"PLANNED", "ACTIVE", "PAUSED"}:
        raise SurveillanceError("sources can only be registered on an open operation")
    if source_type not in METHODS:
        raise SurveillanceError("unknown source type")
    source_id = _required(source_id, "source_id")
    if any(s.source_id == source_id for s in op.sources):
        raise SurveillanceError("source IDs must be unique within an operation")
    owner = _required(owner_ref or actor_ref, "owner_ref")
    effective_from = _tick(tick if effective_from_tick is None else effective_from_tick)
    if effective_to_tick is not None:
        effective_to = _tick(effective_to_tick)
        if effective_to < effective_from:
            raise SurveillanceError("source effective period is invalid")
    else:
        effective_to = None
    source = SurveillanceSource(source_id, source_type,
        _required(description, "description"), _required(location_ref, "location_ref"),
        _required(limitations, "limitations"), owner, effective_from, effective_to)
    events = _event(op, event_id=event_id, kind="SOURCE_REGISTERED",
                    actor_ref=actor_ref, tick=tick, reason=f"Registered {source_id}")
    return replace(op, sources=op.sources + (source,), events=events)


def set_source_status(op: SurveillanceOperation, *, source_id: str, status: str,
                      actor_ref: str, tick: int, event_id: str,
                      reason: str) -> SurveillanceOperation:
    if status not in SOURCE_STATES:
        raise SurveillanceError("unknown source status")
    if not any(s.source_id == source_id for s in op.sources):
        raise SurveillanceError("source not registered")
    events = _event(op, event_id=event_id, kind="SOURCE_" + status,
                    actor_ref=actor_ref, tick=tick, reason=reason)
    sources = tuple(replace(s, status=status) if s.source_id == source_id else s
                    for s in op.sources)
    return replace(op, sources=sources, events=events)


def set_operation_state(op: SurveillanceOperation, *, state: str, actor_ref: str,
                        tick: int, event_id: str, reason: str) -> SurveillanceOperation:
    allowed = {
        "PLANNED": {"AUTHORIZED", "ACTIVE", "CANCELLED"},
        "AUTHORIZED": {"ACTIVE", "CANCELLED"},
        "ACTIVE": {"PAUSED", "COMPLETED", "CANCELLED"},
        "PAUSED": {"ACTIVE", "COMPLETED", "CANCELLED"},
        "COMPLETED": set(), "CANCELLED": set(),
    }
    if state not in allowed.get(op.status, set()):
        raise SurveillanceError(f"invalid operation transition: {op.status} -> {state}")
    events = _event(op, event_id=event_id, kind="OPERATION_" + state,
                    actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(op, status=state,
                   end_tick=tick if state in {"COMPLETED", "CANCELLED"} else None,
                   events=events)


def record_observation(op: SurveillanceOperation, *, observation_id: str,
                       source_id: str, observer_ref: str, tick: int,
                       description: str, certainty: str, limitation: str,
                       event_id: str, context: str | None = None,
                       method: str | None = None) -> SurveillanceOperation:
    if op.status != "ACTIVE":
        raise SurveillanceError("observations require an active operation")
    source = next((s for s in op.sources if s.source_id == source_id), None)
    if source is None or source.status != "AVAILABLE":
        raise SurveillanceError("an available registered source is required")
    oid = _required(observation_id, "observation_id")
    if any(o.observation_id == oid for o in op.observations):
        raise SurveillanceError("observation IDs must be unique")
    tick = _tick(tick, op.start_tick)
    if op.events and tick < op.events[-1].tick:
        raise SurveillanceError("observation tick must be monotonic")
    if tick < source.effective_from_tick or (
        source.effective_to_tick is not None and tick > source.effective_to_tick
    ):
        raise SurveillanceError("source is outside its effective period")
    observation = Observation(oid, source_id, _actor(observer_ref), tick,
        _required(description, "description"), _required(certainty, "certainty"),
        _required(limitation, "limitation"),
        _required(context or source.location_ref, "context"),
        _required(method or source.source_type, "method"))
    events = _event(op, event_id=event_id, kind="OBSERVATION_RECORDED",
                    actor_ref=observer_ref, tick=tick, reason=f"Observation {oid}")
    return replace(op, observations=op.observations + (observation,), events=events)


def link_source_record(op: SurveillanceOperation, *, source_ref: str,
                       actor_ref: str, tick: int, event_id: str,
                       reason: str) -> SurveillanceOperation:
    """Append a reference to an external source record without copying its content."""
    source_ref = _required(source_ref, "source_ref")
    if source_ref in op.external_source_refs:
        raise SurveillanceError("external source reference already linked")
    events = _event(op, event_id=event_id, kind="EXTERNAL_SOURCE_LINKED",
                    actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(op, external_source_refs=op.external_source_refs + (source_ref,),
                   events=events)


def record_derivative(op: SurveillanceOperation, *, derivative_id: str,
                      content: str, source_observation_ids: tuple[str, ...],
                      actor_ref: str, tick: int, event_id: str,
                      reason: str) -> SurveillanceOperation:
    """Append a short summary linked to existing observations; originals stay unchanged."""
    if op.status not in {"ACTIVE", "PAUSED", "COMPLETED"}:
        raise SurveillanceError("derivatives require an existing operation record")
    derivative_id = _required(derivative_id, "derivative_id")
    if any(item.derivative_id == derivative_id for item in op.derivatives):
        raise SurveillanceError("derivative IDs must be unique")
    source_ids = tuple(source_observation_ids)
    known = {item.observation_id for item in op.observations}
    if not source_ids or len(set(source_ids)) != len(source_ids) or any(
        source_id not in known for source_id in source_ids
    ):
        raise SurveillanceError("derivative must link existing unique observations")
    item = SurveillanceDerivative(
        derivative_id, _required(content, "content"), source_ids,
        _actor(actor_ref), _tick(tick, op.start_tick)
    )
    events = _event(op, event_id=event_id, kind="DERIVATIVE_RECORDED",
                    actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(op, derivatives=op.derivatives + (item,), events=events)


@dataclass(frozen=True, slots=True)
class CoverageAssessment:
    """Bounded coverage statement; never infers that an event/person was absent."""
    operation_id: str
    coverage_state: str
    available_source_ids: tuple[str, ...]
    observation_count: int
    limitations: tuple[str, ...]
    conclusion: str


def assess_coverage(op: SurveillanceOperation) -> CoverageAssessment:
    if not isinstance(op, SurveillanceOperation):
        raise SurveillanceError("a BP20 surveillance operation is required")
    available = tuple(source.source_id for source in op.sources
                      if source.status == "AVAILABLE")
    limitations = tuple(source.limitations for source in op.sources)
    if not available:
        state = "NO_AVAILABLE_COVERAGE"
        conclusion = "No usable coverage was available; no conclusion about absence is supported."
    elif not op.observations:
        state = "COVERAGE_WITH_NO_RECORDED_OBSERVATIONS"
        conclusion = "No observation was recorded; this is not evidence that the event or person was absent."
    else:
        state = "OBSERVATIONS_WITHIN_LIMITED_COVERAGE"
        conclusion = "Only the recorded observations within the stated source limits are supported."
    return CoverageAssessment(op.operation_id, state, available,
                              len(op.observations), limitations, conclusion)
