"""BP16 player-directed investigative work for Saltwater.

BP16 owns investigative work objects and their chronology. BP15 owns cases;
BP17-BP27 own their specialist source records; BP14 hidden occurrence truth is
never read. All state is immutable and advances only on explicit in-world ticks.
"""
from __future__ import annotations

from dataclasses import dataclass, replace
import json
from typing import Any, Callable, Mapping
from uuid import UUID

ACTORS = ("player", "npc-director:")
INVESTIGATION_STATES = frozenset({"OPEN", "ACTIVE", "PAUSED", "BLOCKED", "DORMANT", "CLOSED"})
TASK_STATES = frozenset({"OPEN", "ASSIGNED", "IN_PROGRESS", "COMPLETED", "BLOCKED", "CANCELLED"})
ITEM_KINDS = frozenset({
    "WORKSTREAM", "OBJECTIVE", "LEAD", "HYPOTHESIS", "DECISION",
    "SPECIALIST_REQUEST", "REVIEW", "HANDOVER", "DEPENDENCY", "TEAM_MEMBER",
    "CHRONOLOGY_NOTE", "TASK_RESULT", "SPECIALIST_PROGRESS", "SCENE", "PERSON_PROMOTION",
})
LEAD_DISPOSITIONS = frozenset({
    "UNASSESSED", "ACCEPTED", "ASSIGNED", "ACTIVE", "AWAITING_RESPONSE",
    "BLOCKED", "DEFERRED", "EXHAUSTED", "UNSUPPORTED", "CONTRADICTED",
    "DUPLICATE", "OUT_OF_SCOPE", "COMPLETED", "REOPENED", "RETAINED",
})
REQUEST_OUTCOMES = frozenset({
    "FULFILLED", "PARTIAL", "DECLINED", "UNAVAILABLE", "NO_HIT",
    "INCONCLUSIVE", "DELAYED", "WITHDRAWN", "INVALID", "CLARIFICATION",
})
PROTECTED_KEYS = frozenset({
    "hidden_truth", "perpetrator", "culprit", "accomplice", "generator_truth",
    "secret_solution", "bp14_truth",
})



def _validate_scene_attributes(values: Mapping[str, Any]) -> None:
    """Require a stable scene owner and BP02 or explicitly off-map context."""
    if not isinstance(values, Mapping):
        raise InvestigationError("scene attributes must be a mapping")
    location_ref = values.get("location_ref")
    owner_ref = values.get("scene_owner_ref")
    if not isinstance(owner_ref, str) or not owner_ref.strip() or len(owner_ref) > 200:
        raise InvestigationError("scene requires a stable scene_owner_ref")
    if not isinstance(location_ref, str) or not location_ref.strip() or len(location_ref) > 200:
        raise InvestigationError("scene requires a canonical BP02 or explicit off-map location_ref")
    if location_ref.startswith("bp02:"):
        parts = location_ref.split(":", 2)
        if len(parts) != 3 or parts[1] not in {
            "bp02_district", "bp02_neighbourhood", "bp02_landmark",
            "bp02_route", "bp02_geo_zone", "bp02_road",
        } or not parts[2].strip():
            raise InvestigationError("scene BP02 location_ref is malformed or unsupported")
    elif location_ref.startswith("offmap:"):
        parts = location_ref.split(":", 2)
        if len(parts) != 3 or not parts[1].strip() or not parts[2].strip():
            raise InvestigationError("off-map scene context needs a jurisdiction and description")
    else:
        raise InvestigationError("scene location must be bp02:... or explicitly offmap:...")
    if values.get("time_basis", "SIMULATION_TICK") not in {
        "SIMULATION_TICK", "SOURCE_REPORTED", "UNKNOWN"
    }:
        raise InvestigationError("scene time_basis must be SIMULATION_TICK, SOURCE_REPORTED or UNKNOWN")


class InvestigationError(ValueError):
    """Invalid investigative action, record or transition."""


def _required(value: str, name: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise InvestigationError(f"{name} is required")
    return value.strip()


def _source_ref(value: str) -> str:
    ref = _required(value, "source_ref")
    if ref.upper().startswith("BP14:"):
        raise InvestigationError("BP14 hidden occurrence truth is never a BP16 investigative source")
    return ref


def _actor(value: str) -> str:
    value = _required(value, "actor_ref")
    if value == "player" or (value.startswith("npc-director:") and value[len("npc-director:"):].strip()):
        return value
    raise PermissionError("actor must be the player or an NPC Director actor")


def _tick(value: int, minimum: int = 0) -> int:
    if type(value) is not int or value < minimum:
        raise InvestigationError("tick must be a non-negative monotonic integer")
    return value


def _contains_protected_key(value: Any) -> bool:
    if isinstance(value, Mapping):
        return any(str(k).strip().lower() in PROTECTED_KEYS or _contains_protected_key(v) for k, v in value.items())
    if isinstance(value, (list, tuple)):
        return any(_contains_protected_key(v) for v in value)
    return False


def _attributes(values: Mapping[str, Any]) -> tuple[tuple[str, Any], ...]:
    if not isinstance(values, Mapping):
        raise InvestigationError("record attributes must be a mapping")
    if _contains_protected_key(values):
        raise PermissionError("protected occurrence truth is not an investigative input")
    try:
        encoded = json.dumps(dict(values), sort_keys=True, separators=(",", ":"), allow_nan=False)
        if len(encoded.encode("utf-8")) > 32768:
            raise InvestigationError("investigative record exceeds 32 KiB")
    except (TypeError, ValueError) as exc:
        if isinstance(exc, InvestigationError):
            raise
        raise InvestigationError("record attributes must be finite JSON-compatible values") from exc
    return tuple(sorted(((str(k), _freeze(v)) for k, v in values.items()), key=lambda p: p[0]))


def _freeze(value: Any) -> Any:
    if isinstance(value, dict):
        return tuple(sorted((str(k), _freeze(v)) for k, v in value.items()))
    if isinstance(value, list):
        return tuple(_freeze(v) for v in value)
    if isinstance(value, tuple):
        return tuple(_freeze(v) for v in value)
    return value


@dataclass(frozen=True, slots=True)
class InvestigationEvent:
    event_id: str
    kind: str
    actor_ref: str
    tick: int
    reason: str
    subject_ref: str | None = None
    source_refs: tuple[str, ...] = ()
    authority_ref: str | None = None
    causation_event_id: str | None = None
    correlation_id: str | None = None


@dataclass(frozen=True, slots=True)
class InvestigationTask:
    task_id: str
    description: str
    status: str
    owner_ref: str | None
    created_tick: int
    required_capabilities: tuple[str, ...] = ()
    required_authorities: tuple[str, ...] = ()
    knowledge_refs: tuple[str, ...] = ()
    dependencies: tuple[str, ...] = ()
    result_category: str | None = None
    result_summary: str | None = None
    priority: str = "NORMAL"
    due_tick: int | None = None
    attempt_of: str | None = None
    idempotency_key: str | None = None
    assignment_history: tuple[tuple[str, str, int, str], ...] = ()
    priority_history: tuple[tuple[str, str, int, str, str], ...] = ()
    required_asset_refs: tuple[str, ...] = ()
    asset_reservation_refs: tuple[tuple[str, str], ...] = ()
    asset_reservation_changes: tuple[tuple[str, str, str, str, str, str, str, str], ...] = ()


@dataclass(frozen=True, slots=True)
class InvestigationItem:
    record_id: str
    kind: str
    status: str
    created_by: str
    created_tick: int
    attributes: tuple[tuple[str, Any], ...]


@dataclass(frozen=True, slots=True)
class Investigation:
    investigation_id: str
    case_id: str
    title: str
    status: str
    created_by: str
    created_tick: int
    tasks: tuple[InvestigationTask, ...]
    source_refs: tuple[str, ...]
    events: tuple[InvestigationEvent, ...]
    items: tuple[InvestigationItem, ...] = ()
    version: int = 1


@dataclass(frozen=True, slots=True)
class InvestigationPortfolio:
    """A case may have multiple separately identified investigations."""
    case_id: str
    investigations: tuple[Investigation, ...] = ()


def _append(inv: Investigation, *, event_id: str, kind: str, actor_ref: str,
            tick: int, reason: str, subject_ref: str | None = None,
            source_refs: tuple[str, ...] = (),
            causation_event_id: str | None = None,
            correlation_id: str | None = None) -> tuple[InvestigationEvent, ...]:
    event_id = _required(event_id, "event_id")
    _tick(tick, inv.created_tick)
    if inv.events and tick < inv.events[-1].tick:
        raise InvestigationError("event tick must be monotonic")
    if any(e.event_id == event_id for e in inv.events):
        raise InvestigationError("event IDs must be unique")
    refs = tuple(_source_ref(x) for x in source_refs)
    if len(refs) != len(set(refs)):
        raise InvestigationError("source references must be unique")
    cause = None
    if causation_event_id is not None:
        cause = _required(causation_event_id, "causation_event_id")
        prior = next((item for item in inv.events if item.event_id == cause), None)
        if prior is None or prior.tick > tick:
            raise InvestigationError("causation must reference an earlier event in this investigation")
    correlation = None
    if correlation_id is not None:
        try:
            correlation = str(UUID(_required(correlation_id, "correlation_id")))
        except (ValueError, AttributeError) as exc:
            raise InvestigationError("correlation_id must be a UUID") from exc
    event = InvestigationEvent(
        event_id, _required(kind, "kind"), _actor(actor_ref), tick,
        _required(reason, "reason"), subject_ref, refs, None, cause, correlation,
    )
    return inv.events + (event,)


def create_investigation(*, investigation_id: str, case_id: str, title: str,
                          actor_ref: str, tick: int) -> Investigation:
    iid, cid, title = (_required(investigation_id, "investigation_id"),
                       _required(case_id, "case_id"), _required(title, "title"))
    actor, tick = _actor(actor_ref), _tick(tick)
    inv = Investigation(iid, cid, title, "OPEN", actor, tick, (), (), ())
    return replace(inv, events=_append(inv, event_id=f"{iid}:E001",
        kind="INVESTIGATION_OPENED", actor_ref=actor, tick=tick, reason="Investigation opened"))


def add_investigation(portfolio: InvestigationPortfolio, investigation: Investigation) -> InvestigationPortfolio:
    if not isinstance(portfolio, InvestigationPortfolio) or not isinstance(investigation, Investigation):
        raise InvestigationError("portfolio and investigation are required")
    if portfolio.case_id != investigation.case_id:
        raise InvestigationError("investigation must belong to the portfolio case")
    if any(x.investigation_id == investigation.investigation_id for x in portfolio.investigations):
        raise InvestigationError("investigation IDs must be unique within a case")
    return replace(portfolio, investigations=portfolio.investigations + (investigation,))


def add_task(inv: Investigation, *, task_id: str, description: str,
             actor_ref: str, tick: int, reason: str,
             required_capabilities: tuple[str, ...] = (),
             required_authorities: tuple[str, ...] = (),
             knowledge_refs: tuple[str, ...] = (),
             dependencies: tuple[str, ...] = (),
             priority: str = "NORMAL", due_tick: int | None = None,
             attempt_of: str | None = None,
             idempotency_key: str | None = None,
             required_asset_refs: tuple[str, ...] = ()) -> Investigation:
    if not isinstance(inv, Investigation) or inv.status == "CLOSED":
        raise InvestigationError("an open investigation is required")
    task_id, description = _required(task_id, "task_id"), _required(description, "description")
    deps = tuple(_required(x, "dependency") for x in dependencies)
    raw_asset_refs = tuple(required_asset_refs)
    asset_refs = tuple(sorted({_required(x, "required_asset_ref") for x in raw_asset_refs}))
    if len(asset_refs) != len(raw_asset_refs):
        raise InvestigationError("required asset references must be unique")
    if idempotency_key is not None:
        idempotency_key = _required(idempotency_key, "idempotency_key")
        prior = next((t for t in inv.tasks if t.idempotency_key == idempotency_key), None)
        if prior is not None:
            same_request = (
                prior.task_id == task_id and prior.description == description
                and prior.required_capabilities == tuple(sorted(set(required_capabilities)))
                and prior.required_authorities == tuple(sorted(set(required_authorities)))
                and prior.knowledge_refs == tuple(sorted(set(knowledge_refs)))
                and prior.dependencies == deps and prior.required_asset_refs == asset_refs
                and prior.priority == priority
                and prior.due_tick == due_tick and prior.attempt_of == attempt_of
            )
            if same_request:
                return inv
            raise InvestigationError("task idempotency key was already used for a different request")
    if any(t.task_id == task_id for t in inv.tasks):
        raise InvestigationError("task IDs must be unique within an investigation")
    known_ids = {t.task_id for t in inv.tasks}
    if len(deps) != len(set(deps)) or task_id in deps or any(x not in known_ids for x in deps):
        raise InvestigationError("task dependencies must be unique existing task IDs")
    if any(_required(x, "capability") == "" for x in required_capabilities):
        raise InvestigationError("invalid capability")
    if priority not in {"LOW", "NORMAL", "HIGH", "URGENT"}:
        raise InvestigationError("task priority must be LOW, NORMAL, HIGH or URGENT")
    if due_tick is not None and (type(due_tick) is not int or due_tick < tick):
        raise InvestigationError("task due tick must be at or after its creation tick")
    if attempt_of is not None:
        prior = next((x for x in inv.tasks if x.task_id == attempt_of), None)
        if prior is None or not (prior.status == "BLOCKED" or
            (prior.status == "COMPLETED" and prior.result_category in
             {"FAILED", "NO_HIT", "UNAVAILABLE", "INCONCLUSIVE", "PARTIAL"})):
            raise InvestigationError("retry must link to a blocked or unsuccessful prior task")
    events = _append(inv, event_id=f"{task_id}:CREATED", kind="TASK_CREATED",
        actor_ref=actor_ref, tick=tick, reason=reason, subject_ref=task_id,
        source_refs=tuple(knowledge_refs))
    task = InvestigationTask(task_id, description, "OPEN", None, tick,
        tuple(sorted(set(required_capabilities))), tuple(sorted(set(required_authorities))),
        tuple(sorted(set(knowledge_refs))), deps, priority=priority,
        due_tick=due_tick, attempt_of=attempt_of, idempotency_key=idempotency_key,
        required_asset_refs=asset_refs)
    return replace(inv, status="ACTIVE", tasks=inv.tasks + (task,), events=events, version=inv.version + 1)


def update_task(inv: Investigation, *, task_id: str, new_status: str,
                actor_ref: str, tick: int, reason: str,
                owner_ref: str | None = None, event_id: str,
                result_category: str | None = None,
                result_summary: str | None = None) -> Investigation:
    if not isinstance(inv, Investigation) or inv.status == "CLOSED":
        raise InvestigationError("an open investigation is required")
    if new_status not in TASK_STATES:
        raise InvestigationError("unknown task status")
    found = next((t for t in inv.tasks if t.task_id == task_id), None)
    if found is None:
        raise InvestigationError("task not found")
    allowed = {"OPEN": {"ASSIGNED", "CANCELLED"}, "ASSIGNED": {"ASSIGNED", "IN_PROGRESS", "BLOCKED", "CANCELLED"},
        "IN_PROGRESS": {"COMPLETED", "BLOCKED", "CANCELLED"}, "BLOCKED": {"ASSIGNED", "IN_PROGRESS", "CANCELLED"},
        "COMPLETED": set(), "CANCELLED": set()}
    if new_status not in allowed[found.status]:
        raise InvestigationError(f"invalid task transition: {found.status} -> {new_status}")
    owner = _actor(owner_ref) if owner_ref is not None else found.owner_ref
    if new_status == "ASSIGNED" and owner is None:
        raise InvestigationError("an assigned task requires an owner")
    if new_status == "IN_PROGRESS":
        for dep in found.dependencies:
            prior = next(t for t in inv.tasks if t.task_id == dep)
            if prior.status != "COMPLETED":
                raise InvestigationError("task cannot start while a dependency is unresolved")
    if new_status == "COMPLETED" and not _required(result_category or "", "result_category"):
        raise InvestigationError("completion requires an actual outcome category")
    if new_status == "COMPLETED":
        result_summary = _required(result_summary or "", "result_summary")
        for dep in found.dependencies:
            prior = next(t for t in inv.tasks if t.task_id == dep)
            if prior.status != "COMPLETED":
                raise InvestigationError("task cannot complete while a dependency is unresolved")
    events = _append(inv, event_id=event_id, kind="TASK_" + new_status,
        actor_ref=actor_ref, tick=tick, reason=reason, subject_ref=task_id,
        source_refs=found.knowledge_refs)
    history = found.assignment_history
    if new_status == "ASSIGNED" and owner != found.owner_ref:
        history = history + ((owner or "", _actor(actor_ref), tick, reason),)
    changed = replace(found, status=new_status, owner_ref=owner,
        result_category=result_category if new_status == "COMPLETED" else found.result_category,
        result_summary=result_summary if new_status == "COMPLETED" else found.result_summary,
        assignment_history=history)
    tasks = tuple(changed if t.task_id == task_id else t for t in inv.tasks)
    return replace(inv, status="ACTIVE", tasks=tasks, events=events, version=inv.version + 1)


def set_task_priority(inv: Investigation, *, task_id: str, priority: str,
                      actor_ref: str, tick: int, reason: str, event_id: str,
                      access_policy: Any) -> Investigation:
    """Change task priority only with BP42 authority and an auditable rationale."""
    from runtime.bp16_access import require_investigation_access
    actor = _actor(actor_ref)
    rationale = _required(reason, "reason")
    if priority not in {"LOW", "NORMAL", "HIGH", "URGENT"}:
        raise InvestigationError("task priority must be LOW, NORMAL, HIGH or URGENT")
    try:
        require_investigation_access(access_policy, actor_ref=actor,
            action="write", investigation_id=inv.investigation_id,
            purpose="set_task_priority")
    except PermissionError as exc:
        raise PermissionError("BP42 denied task priority change") from exc
    task = next((x for x in inv.tasks if x.task_id == task_id), None)
    if task is None:
        raise InvestigationError("task not found")
    if task.priority == priority:
        return inv
    events = _append(inv, event_id=event_id, kind="TASK_PRIORITY_CHANGED",
        actor_ref=actor, tick=tick, reason=rationale, subject_ref=task_id,
        source_refs=task.knowledge_refs)
    history = task.priority_history + ((task.priority, priority, tick, actor, rationale),)
    changed = replace(task, priority=priority, priority_history=history)
    tasks = tuple(changed if x.task_id == task_id else x for x in inv.tasks)
    return replace(inv, tasks=tasks, events=events, version=inv.version + 1)


def link_source(inv: Investigation, *, source_ref: str, actor_ref: str,
                tick: int, reason: str, event_id: str,
                source_version: str | None = None) -> Investigation:
    source_ref = _source_ref(source_ref)
    if source_ref in inv.source_refs:
        raise InvestigationError("source reference already linked")
    attrs = (("source_version", source_version),) if source_version is not None else ()
    events = _append(inv, event_id=event_id, kind="SOURCE_LINKED", actor_ref=actor_ref,
        tick=tick, reason=reason, subject_ref=source_ref, source_refs=(source_ref,))
    item = InvestigationItem(f"SRC:{source_ref}", "SOURCE_REFERENCE", "LINKED",
        _actor(actor_ref), tick, attrs)
    return replace(inv, source_refs=inv.source_refs + (source_ref,), events=events,
        items=inv.items + (item,), version=inv.version + 1)


def record_action(inv: Investigation, *, action: str, actor_ref: str,
                  tick: int, reason: str, event_id: str,
                  source_refs: tuple[str, ...] = (),
                  causation_event_id: str | None = None,
                  correlation_id: str | None = None) -> Investigation:
    action = _required(action, "action")
    events = _append(inv, event_id=event_id, kind="INVESTIGATIVE_ACTION",
        actor_ref=actor_ref, tick=tick, reason=f"{_required(reason, 'reason')}: {action}",
        source_refs=source_refs, causation_event_id=causation_event_id,
        correlation_id=correlation_id)
    return replace(inv, events=events, version=inv.version + 1)


def set_investigation_status(inv: Investigation, *, new_status: str,
                             actor_ref: str, tick: int, reason: str,
                             event_id: str, approval_ref: str | None = None,
                             supervisor_ref: str | None = None) -> Investigation:
    allowed = {"OPEN": {"ACTIVE", "PAUSED", "BLOCKED", "DORMANT", "CLOSED"},
        "ACTIVE": {"PAUSED", "BLOCKED", "DORMANT", "CLOSED"},
        "PAUSED": {"ACTIVE", "BLOCKED", "DORMANT", "CLOSED"},
        "BLOCKED": {"ACTIVE", "PAUSED", "DORMANT", "CLOSED"},
        "DORMANT": {"ACTIVE", "CLOSED"}, "CLOSED": {"ACTIVE"}}
    if new_status not in allowed.get(inv.status, set()):
        raise InvestigationError(f"invalid investigation transition: {inv.status} -> {new_status}")
    if new_status == "CLOSED" or inv.status == "CLOSED":
        if not approval_ref or not supervisor_ref or supervisor_ref != actor_ref:
            raise PermissionError("closure and reopening require an attributed supervisory approval reference")
        required_scope = "CLOSURE" if new_status == "CLOSED" else "REOPENING"
        required_outcome = "APPROVE_CLOSURE" if new_status == "CLOSED" else "APPROVE_REOPEN"
        approved = any(x.kind == "REVIEW" and x.status == "RECORDED"
            and dict(x.attributes).get("scope") == required_scope
            and dict(x.attributes).get("outcome") == required_outcome
            and dict(x.attributes).get("reviewer_ref") == supervisor_ref
            for x in inv.items)
        if not approved:
            raise InvestigationError(f"{required_scope.lower()} requires a matching recorded supervisory review")
    event_kind = "INVESTIGATION_REOPENED" if inv.status == "CLOSED" else "INVESTIGATION_" + new_status
    events = _append(inv, event_id=event_id, kind=event_kind,
        actor_ref=actor_ref, tick=tick, reason=f"{reason}; prior_status={inv.status}; new_status={new_status}; approval={approval_ref or 'none'}")
    return replace(inv, status=new_status, events=events, version=inv.version + 1)


def add_work_item(inv: Investigation, *, record_id: str, kind: str,
                  actor_ref: str, tick: int, reason: str,
                  attributes: Mapping[str, Any], status: str = "OPEN",
                  source_refs: tuple[str, ...] = (), event_id: str | None = None,
                  authority_register: Any | None = None,
                  bp21_anonymous_item: Any | None = None,
                  source_limitations: tuple[str, ...] = ()) -> Investigation:
    """Create a workstream, objective, lead, hypothesis, decision, request, review or handover."""
    if inv.status == "CLOSED" and not (kind == "REVIEW" and isinstance(attributes, Mapping) and attributes.get("scope") == "REOPENING"):
        raise InvestigationError("closed investigation accepts only a reopening review")
    if kind not in ITEM_KINDS:
        raise InvestigationError("unsupported investigative work item kind")
    if kind == "DECISION" and _actor(actor_ref).startswith("npc-director:"):
        if authority_register is None:
            raise PermissionError("NPC decisions require an effective BP30 authority grant")
        from runtime.bp30_authority_gate import require_action_authority
        require_action_authority(authority_register,
            authority_ref=_required(attributes.get("authority_ref", ""), "authority_ref"),
            actor_ref=actor_ref, action="investigative_decision",
            investigation=inv, tick=tick)
    anonymous_bp21_refs = tuple(ref for ref in source_refs
        if isinstance(ref, str) and ref.upper().startswith(("BP21:ANON-", "BP21:ANON:")))
    if kind == "LEAD" and (anonymous_bp21_refs or bp21_anonymous_item is not None):
        from runtime.bp21_intelligence import IntelligenceItem
        if not isinstance(bp21_anonymous_item, IntelligenceItem):
            raise InvestigationError("anonymous BP21 leads require the actual BP21 owner record")
        if (bp21_anonymous_item.source_type.strip().upper() != "ANONYMOUS"
            or bp21_anonymous_item.source_ref not in source_refs
            or bp21_anonymous_item.handling not in {"INTERNAL", "RESTRICTED", "COMPARTMENTED"}):
            raise InvestigationError("BP21 anonymous owner record does not match the lead source")
        limits = tuple(_required(x, "source limitation") for x in source_limitations)
        if not limits:
            raise InvestigationError("anonymous BP21 leads require explicit source limitations")
        values = dict(attributes)
        if (values.get("source_owner") != "BP21"
            or values.get("bp21_item_ref") != bp21_anonymous_item.item_id
            or values.get("source_type") != "ANONYMOUS"
            or values.get("anonymous_source") is not True
            or values.get("handling") != bp21_anonymous_item.handling
            or tuple(values.get("source_limitations", ())) != limits):
            raise InvestigationError("anonymous BP21 owner metadata must be preserved on the lead")
    record_id = _required(record_id, "record_id")
    if any(x.record_id == record_id for x in inv.items) or any(x.task_id == record_id for x in inv.tasks):
        raise InvestigationError("record IDs must be unique within an investigation")
    attrs = _attributes({**dict(attributes), "version_no": 1})
    if kind == "SCENE":
        _validate_scene_attributes(dict(attrs))
    if kind == "LEAD" and status == "OPEN":
        status = "UNASSESSED"
    if kind == "LEAD" and status not in LEAD_DISPOSITIONS:
        raise InvestigationError("invalid lead disposition")
    if kind == "LEAD" and source_refs:
        versions = dict(attrs).get("source_versions")
        if not isinstance(versions, tuple) or {k for k, _ in versions} != set(source_refs):
            raise InvestigationError("every sourced lead must pin the exact source version available at creation")
        if any(not isinstance(v, str) or not v.strip() for _, v in versions):
            raise InvestigationError("lead source versions must be non-empty")
    if kind == "SPECIALIST_REQUEST" and status not in {"DRAFT", "SUBMITTED", "FULFILLED", "PARTIAL", "DECLINED", "UNAVAILABLE", "NO_HIT", "INCONCLUSIVE", "DELAYED", "WITHDRAWN", "INVALID", "CLARIFICATION"}:
        raise InvestigationError("invalid specialist request state")
    if kind == "HYPOTHESIS":
        values = dict(attrs)
        if "supporting_refs" not in values or "contrary_refs" not in values:
            raise InvestigationError("hypotheses must preserve supporting and contrary references")
        confidence = values.get("subjective_confidence")
        if confidence not in {None, "UNASSESSED"} and not values.get("confidence_rationale"):
            raise InvestigationError("assessed hypothesis confidence requires a subjective rationale")
    if kind == "DECISION":
        values = dict(attrs)
        for field in ("question", "rationale", "decision", "authority_ref"):
            if not isinstance(values.get(field), str) or not values[field].strip():
                raise InvestigationError(f"material decision requires {field}")
    events = _append(inv, event_id=event_id or f"{record_id}:CREATED", kind=kind + "_CREATED",
        actor_ref=actor_ref, tick=tick, reason=reason, subject_ref=record_id, source_refs=source_refs)
    item = InvestigationItem(record_id, kind, status, _actor(actor_ref), tick, attrs)
    return replace(inv, status=inv.status if inv.status == "CLOSED" else "ACTIVE", items=inv.items + (item,), events=events, version=inv.version + 1)


def update_work_item(inv: Investigation, *, record_id: str, status: str,
                     actor_ref: str, tick: int, reason: str, event_id: str,
                     attributes: Mapping[str, Any] | None = None,
                     source_refs: tuple[str, ...] = (),
                     expected_version: int | None = None,
                     access_policy: Any = None,
                     authority_register: Any | None = None) -> Investigation:
    item = next((x for x in inv.items if x.record_id == record_id), None)
    if item is None:
        raise InvestigationError("investigative work item not found")
    if item.kind == "DECISION":
        current_attributes = dict(item.attributes)
        proposed_attributes = dict(current_attributes if attributes is None else attributes)
        if proposed_attributes.get("authority_ref") != current_attributes.get("authority_ref"):
            raise InvestigationError("a recorded decision's authority reference is immutable")
        if _actor(actor_ref).startswith("npc-director:"):
            if authority_register is None:
                raise PermissionError("NPC decision changes require an effective BP30 authority grant")
            from runtime.bp30_authority_gate import require_action_authority
            require_action_authority(authority_register,
                authority_ref=current_attributes["authority_ref"],
                actor_ref=actor_ref, action="investigative_decision",
                investigation=inv, tick=tick)
    current_version = dict(item.attributes).get("version_no", 1)
    if expected_version is not None and expected_version != current_version:
        return record_work_item_conflict(inv, record_id=record_id,
            base_version=expected_version, proposed_status=status,
            proposed_attributes=attributes, actor_ref=actor_ref, tick=tick,
            reason=reason, event_id=event_id, source_refs=source_refs,
            access_policy=access_policy)
    if item.kind == "LEAD" and status not in LEAD_DISPOSITIONS:
        raise InvestigationError("invalid lead disposition")
    if item.kind == "LEAD" and attributes is not None:
        priority = dict(_attributes(attributes)).get("priority", "NORMAL")
        if priority not in {"LOW", "NORMAL", "HIGH", "URGENT"}:
            raise InvestigationError("lead priority must be LOW, NORMAL, HIGH or URGENT")
    if item.kind == "SPECIALIST_REQUEST" and status not in REQUEST_OUTCOMES | {"DRAFT", "SUBMITTED"}:
        raise InvestigationError("invalid specialist request outcome")
    attrs_dict = dict(item.attributes if attributes is None else _attributes(attributes))
    attrs_dict["version_no"] = current_version + 1
    if item.kind == "SCENE":
        _validate_scene_attributes(attrs_dict)
    if item.kind == "SPECIALIST_REQUEST" and status in {"FULFILLED", "PARTIAL", "DECLINED", "UNAVAILABLE", "NO_HIT", "INCONCLUSIVE", "DELAYED", "CLARIFICATION"}:
        if not attrs_dict.get("response_ref") or not attrs_dict.get("source_version"):
            raise InvestigationError("a specialist outcome requires the owner's response reference and exact source version")
    prior_history = list(attrs_dict.get("status_history", ()))
    prior_history.append({"status": item.status, "tick": tick,
                          "actor_ref": _actor(actor_ref), "reason": _required(reason, "reason")})
    attrs_dict["status_history"] = prior_history
    attrs = _attributes(attrs_dict)
    events = _append(inv, event_id=event_id, kind=item.kind + "_UPDATED",
        actor_ref=actor_ref, tick=tick, reason=reason, subject_ref=record_id, source_refs=source_refs)
    changed = replace(item, status=_required(status, "status"), attributes=attrs)
    return replace(inv, items=tuple(changed if x.record_id == record_id else x for x in inv.items),
        events=events, version=inv.version + 1)


def record_work_item_conflict(inv: Investigation, *, record_id: str,
                              base_version: int, proposed_status: str,
                              proposed_attributes: Mapping[str, Any] | None,
                              actor_ref: str, tick: int, reason: str,
                              event_id: str, access_policy: Any,
                              source_refs: tuple[str, ...] = ()) -> Investigation:
    """Preserve stale proposed edits and the current version without overwriting either."""
    from runtime.bp16_access import require_investigation_access
    require_investigation_access(access_policy, actor_ref=actor_ref,
        action="write", investigation_id=inv.investigation_id,
        purpose="record_work_item_conflict")
    current = next((x for x in inv.items if x.record_id == record_id), None)
    if current is None:
        raise InvestigationError("conflicted work item not found")
    current_attrs = dict(current.attributes)
    current_version = current_attrs.get("version_no", 1)
    if type(base_version) is not int or base_version < 1 or base_version >= current_version:
        raise InvestigationError("conflict requires a stale positive base version")
    proposed = dict(current_attrs if proposed_attributes is None else _attributes(proposed_attributes))
    proposed.pop("version_no", None)
    conflict_id = f"CONFLICT:{record_id}:{event_id}"
    return add_work_item(inv, record_id=conflict_id, kind="CHRONOLOGY_NOTE",
        actor_ref=actor_ref, tick=tick, reason=reason, event_id=event_id,
        source_refs=source_refs,
        attributes={"record_type":"WORK_ITEM_CONFLICT", "target_ref":record_id,
            "base_version":base_version, "current_version":current_version,
            "current_status":current.status, "current_attributes":current_attrs,
            "proposed_status":_required(proposed_status,"proposed_status"),
            "proposed_attributes":proposed, "conflict_state":"OPEN",
            "recorded_by":_actor(actor_ref)})


def reconcile_work_item_conflict(inv: Investigation, *, conflict_id: str,
                                 resolution: str, actor_ref: str, tick: int,
                                 reason: str, event_id: str,
                                 access_policy: Any,
                                 authority_register: Any | None = None) -> Investigation:
    """Authorised reconciliation explicitly chooses the current or proposed version."""
    from runtime.bp16_access import require_investigation_access
    require_investigation_access(access_policy, actor_ref=actor_ref,
        action="write", investigation_id=inv.investigation_id,
        purpose="reconcile_work_item_conflict")
    conflict = next((x for x in inv.items if x.record_id == conflict_id
        and x.kind == "CHRONOLOGY_NOTE"
        and dict(x.attributes).get("record_type") == "WORK_ITEM_CONFLICT"), None)
    if conflict is None or dict(conflict.attributes).get("conflict_state") != "OPEN":
        raise InvestigationError("open work-item conflict not found")
    if resolution not in {"KEEP_CURRENT", "ACCEPT_PROPOSED"}:
        raise InvestigationError("resolution must explicitly choose KEEP_CURRENT or ACCEPT_PROPOSED")
    attrs = dict(conflict.attributes)
    current = next((x for x in inv.items if x.record_id == attrs["target_ref"]), None)
    if current is None or dict(current.attributes).get("version_no",1) != attrs["current_version"]:
        raise InvestigationError("current work-item version changed; a new conflict must be recorded")
    changed = inv
    if resolution == "ACCEPT_PROPOSED":
        changed = update_work_item(inv, record_id=current.record_id,
            status=attrs["proposed_status"], actor_ref=actor_ref, tick=tick,
            reason=reason, event_id=f"{event_id}:APPLY",
            attributes=dict(attrs["proposed_attributes"]),
            expected_version=attrs["current_version"],
            authority_register=authority_register)
    attrs.update({"conflict_state":"RESOLVED", "resolution":resolution,
                  "resolved_by":_actor(actor_ref), "resolved_tick":tick})
    return update_work_item(changed, record_id=conflict_id, status="RESOLVED",
        actor_ref=actor_ref, tick=tick, reason=reason,
        event_id=f"{event_id}:CLOSE", attributes=attrs)


def assign_team_member(inv: Investigation, *, member_ref: str, role: str,
                       actor_ref: str, tick: int, reason: str, event_id: str,
                       capability_refs: tuple[str, ...] = (),
                       authority_refs: tuple[str, ...] = ()) -> Investigation:
    """Create an effective-dated membership record without overwriting prior terms."""
    member_ref = _required(member_ref, "member_ref")
    if any(x.kind == "TEAM_MEMBER" and dict(x.attributes).get("member_ref") == member_ref
           and x.status == "ACTIVE" for x in inv.items):
        raise InvestigationError("team member already has an active membership")
    if type(tick) is not int or tick < inv.events[-1].tick:
        raise InvestigationError("membership start must follow investigation chronology")
    return add_work_item(inv, record_id=f"TEAM:{member_ref}:{tick}",
        kind="TEAM_MEMBER", actor_ref=actor_ref, tick=tick, reason=reason,
        attributes={"member_ref": member_ref, "role": _required(role, "role"),
                    "capabilities": capability_refs, "authorities": authority_refs,
                    "effective_from_tick": tick, "effective_to_tick": None},
        status="ACTIVE", event_id=event_id)


def end_team_membership(inv: Investigation, *, member_ref: str, actor_ref: str,
                        tick: int, reason: str, event_id: str) -> Investigation:
    """Close the current membership term; retain its immutable effective dates."""
    member_ref = _required(member_ref, "member_ref")
    item = next((x for x in reversed(inv.items) if x.kind == "TEAM_MEMBER"
                 and dict(x.attributes).get("member_ref") == member_ref
                 and x.status == "ACTIVE"), None)
    if item is None:
        raise InvestigationError("active team membership not found")
    if type(tick) is not int or tick < dict(item.attributes).get("effective_from_tick", item.created_tick):
        raise InvestigationError("membership end must not precede its effective start")
    attrs = dict(item.attributes)
    attrs["effective_to_tick"] = tick
    return update_work_item(inv, record_id=item.record_id, status="ENDED",
        actor_ref=actor_ref, tick=tick, reason=reason, event_id=event_id,
        attributes=attrs)


def acknowledge_handover(inv: Investigation, *, handover_id: str,
                         receiving_actor_ref: str, tick: int, reason: str,
                         event_id: str) -> Investigation:
    item = next((x for x in inv.items if x.record_id == handover_id and x.kind == "HANDOVER"), None)
    if item is None or item.status != "PENDING":
        raise InvestigationError("pending handover not found")
    attrs = dict(item.attributes)
    if attrs.get("to_ref") != receiving_actor_ref:
        raise PermissionError("only the named receiving actor may acknowledge handover")
    attrs["acknowledged_by"] = receiving_actor_ref
    return update_work_item(inv, record_id=handover_id, status="ACKNOWLEDGED",
        actor_ref=receiving_actor_ref, tick=tick, reason=reason, event_id=event_id, attributes=attrs)



def record_specialist_dispatch(inv: Investigation, *, request_id: str,
                               dispatch_ref: str, actor_ref: str, tick: int,
                               reason: str, event_id: str) -> Investigation:
    """Record that the specialist owner created its own source-domain record."""
    item = next((x for x in inv.items if x.record_id == request_id
                 and x.kind == "SPECIALIST_REQUEST"), None)
    if item is None or item.status != "SUBMITTED":
        raise InvestigationError("specialist request is not awaiting dispatch")
    attrs = dict(item.attributes)
    prior = attrs.get("dispatch_ref")
    if prior is not None and prior != dispatch_ref:
        raise InvestigationError("specialist request already has a different dispatch reference")
    attrs.update({"dispatch_ref": _required(dispatch_ref, "dispatch_ref"),
                  "dispatch_tick": _tick(tick), "dispatch_actor": _actor(actor_ref)})
    return update_work_item(inv, record_id=request_id, status="SUBMITTED",
        actor_ref=actor_ref, tick=tick, reason=reason, event_id=event_id,
        attributes=attrs, source_refs=(dispatch_ref,))


def record_specialist_response(inv: Investigation, *, request_id: str, outcome: str,
                               actor_ref: str, tick: int, reason: str, event_id: str,
                               response_ref: str | None = None,
                               source_version: str | None = None) -> Investigation:
    if outcome not in REQUEST_OUTCOMES:
        raise InvestigationError("invalid specialist response outcome")
    if outcome not in {"WITHDRAWN", "INVALID"} and not response_ref:
        raise InvestigationError("specialist response requires an owner response reference")
    if response_ref and not source_version:
        raise InvestigationError("specialist response reference requires an exact source version")
    item = next((x for x in inv.items if x.record_id == request_id and x.kind == "SPECIALIST_REQUEST"), None)
    if item is None or item.status not in {"SUBMITTED", "DELAYED", "CLARIFICATION"}:
        raise InvestigationError("request is not awaiting a response")
    attrs = dict(item.attributes)
    attrs.update({"response_ref": response_ref, "source_version": source_version, "outcome": outcome})
    return update_work_item(inv, record_id=request_id, status=outcome, actor_ref=actor_ref,
        tick=tick, reason=reason, event_id=event_id, attributes=attrs,
        source_refs=(response_ref,) if response_ref else ())



def record_investigative_conclusion(inv: Investigation, *, conclusion_id: str,
                                   assessment: str, rationale: str,
                                   supporting_refs: tuple[str, ...],
                                   contrary_refs: tuple[str, ...],
                                   limitations: tuple[str, ...],
                                   author_ref: str, review_ref: str,
                                   actor_ref: str, tick: int,
                                   reason: str, event_id: str) -> Investigation:
    """Record a reviewed investigative assessment, never an adjudicated finding."""
    author = _actor(author_ref)
    if author != _actor(actor_ref):
        raise PermissionError("conclusion must be attributed to its author")
    review = next((x for x in inv.items if x.record_id == review_ref
        and x.kind == "REVIEW" and x.status == "RECORDED"), None)
    if review is None:
        raise InvestigationError("a recorded independent conclusion review is required")
    review_attrs = dict(review.attributes)
    if (review_attrs.get("scope") != "INVESTIGATIVE_CONCLUSION"
        or review_attrs.get("outcome") != "APPROVE_ASSESSMENT"
        or review_attrs.get("independent") is not True
        or review_attrs.get("reviewer_ref") == author):
        raise InvestigationError("conclusion requires an independent approval of assessment only")
    if not limitations:
        raise InvestigationError("investigative assessment requires explicit limitations")
    refs = tuple(dict.fromkeys((*supporting_refs, *contrary_refs, review_ref)))
    return add_work_item(inv, record_id=conclusion_id, kind="CHRONOLOGY_NOTE",
        actor_ref=actor_ref, tick=tick, reason=reason, event_id=event_id,
        source_refs=refs, status="ASSESSMENT_ONLY",
        attributes={"record_type":"INVESTIGATIVE_CONCLUSION",
            "classification":"INVESTIGATIVE_ASSESSMENT",
            "assessment":_required(assessment,"assessment"),
            "rationale":_required(rationale,"rationale"),
            "supporting_refs":supporting_refs,"contrary_refs":contrary_refs,
            "limitations":limitations,"author_ref":author,
            "review_ref":review_ref,"adjudicated_fact":False,
            "court_finding":False})

def record_review(inv: Investigation, *, review_id: str, reviewer_ref: str,
                  scope: str, outcome: str, actor_ref: str, tick: int,
                  reason: str, event_id: str, source_refs: tuple[str, ...] = (),
                  independent: bool = False) -> Investigation:
    if _actor(reviewer_ref) != _actor(actor_ref):
        raise PermissionError("review record must be made by its named reviewer")
    if independent and reviewer_ref == inv.created_by:
        raise PermissionError("independent review requires a different reviewer")
    return add_work_item(inv, record_id=review_id, kind="REVIEW", actor_ref=actor_ref,
        tick=tick, reason=reason, source_refs=source_refs,
        attributes={"reviewer_ref": _required(reviewer_ref, "reviewer_ref"),
                    "scope": _required(scope, "scope"), "outcome": _required(outcome, "outcome"),
                    "independent": bool(independent)}, status="RECORDED", event_id=event_id)



def retry_task(inv: Investigation, *, prior_task_id: str, new_task_id: str,
               actor_ref: str, tick: int, reason: str,
               owner_ref: str | None = None) -> Investigation:
    """Create a new linked attempt; never reset or overwrite the prior task."""
    prior = next((x for x in inv.tasks if x.task_id == prior_task_id), None)
    if prior is None:
        raise InvestigationError("prior task not found")
    retried = add_task(inv, task_id=new_task_id, description=prior.description,
        actor_ref=actor_ref, tick=tick, reason=reason,
        required_capabilities=prior.required_capabilities,
        required_authorities=prior.required_authorities,
        knowledge_refs=prior.knowledge_refs, dependencies=prior.dependencies,
        priority=prior.priority, due_tick=None, attempt_of=prior_task_id)
    if owner_ref is not None:
        retried = update_task(retried, task_id=new_task_id, new_status="ASSIGNED",
            owner_ref=owner_ref, actor_ref=actor_ref, tick=tick,
            reason="Assign linked retry attempt", event_id=f"{new_task_id}:ASSIGNED")
    return retried


def link_duplicate_leads(inv: Investigation, *, primary_lead_id: str,
                         duplicate_lead_id: str, actor_ref: str, tick: int,
                         reason: str, event_id: str) -> Investigation:
    primary = next((x for x in inv.items if x.record_id == primary_lead_id and x.kind == "LEAD"), None)
    duplicate = next((x for x in inv.items if x.record_id == duplicate_lead_id and x.kind == "LEAD"), None)
    if primary is None or duplicate is None or primary_lead_id == duplicate_lead_id:
        raise InvestigationError("two distinct existing leads are required")
    p_attrs = dict(primary.attributes)
    linked = list(p_attrs.get("linked_duplicate_ids", ()))
    if duplicate_lead_id not in linked:
        linked.append(duplicate_lead_id)
    inv = update_work_item(inv, record_id=primary_lead_id, status=primary.status,
        actor_ref=actor_ref, tick=tick, reason=reason, event_id=f"{event_id}:PRIMARY",
        attributes={**p_attrs, "linked_duplicate_ids": linked})
    d_attrs = dict(duplicate.attributes)
    inv = update_work_item(inv, record_id=duplicate_lead_id, status="DUPLICATE",
        actor_ref=actor_ref, tick=tick, reason=reason, event_id=f"{event_id}:DUPLICATE",
        attributes={**d_attrs, "duplicate_of": primary_lead_id})
    return inv


def record_source_supersession(inv: Investigation, *, old_source_ref: str,
                                new_source_ref: str, old_version: str,
                                new_version: str, actor_ref: str, tick: int,
                                reason: str, event_id: str,
                                affected_lead_ids: tuple[str, ...] = ()) -> Investigation:
    """Record an immutable source-version correction and annotate every affected lead."""
    old_ref = _required(old_source_ref, "old_source_ref")
    new_ref = _required(new_source_ref, "new_source_ref")
    old_ver = _required(old_version, "old_version")
    new_ver = _required(new_version, "new_version")
    if old_ref not in inv.source_refs:
        raise InvestigationError("the superseded source must already be linked")
    original_source = next((item for item in inv.items
        if item.record_id == f"SRC:{old_ref}" and item.kind == "SOURCE_REFERENCE"), None)
    if original_source is None or dict(original_source.attributes).get("source_version") != old_ver:
        raise InvestigationError("the superseded source version must match the immutable linked version")
    explicit_ids = tuple(_required(value, "affected_lead_id") for value in affected_lead_ids)
    if len(explicit_ids) != len(set(explicit_ids)):
        raise InvestigationError("affected lead IDs must be unique")
    derived_ids = tuple(
        item.record_id for item in inv.items
        if item.kind == "LEAD"
        and old_ref in tuple(dict(item.attributes).get("source_refs", ()))
    )
    affected_ids = tuple(sorted(set(explicit_ids) | set(derived_ids)))
    for lead_id in explicit_ids:
        lead = next((item for item in inv.items if item.record_id == lead_id), None)
        if lead is None or lead.kind != "LEAD" or old_ref not in tuple(
            dict(lead.attributes).get("source_refs", ())
        ):
            raise InvestigationError("every explicitly affected lead must reference the superseded source")
    replacement_source = next((item for item in inv.items
        if item.record_id == f"SRC:{new_ref}" and item.kind == "SOURCE_REFERENCE"), None)
    if new_ref in inv.source_refs:
        if replacement_source is None or dict(replacement_source.attributes).get("source_version") != new_ver:
            raise InvestigationError("the replacement source must match its immutable linked version")
        updated = inv
    else:
        if replacement_source is not None:
            raise InvestigationError("replacement source item and source index are inconsistent")
        updated = link_source(inv, source_ref=new_ref, source_version=new_ver,
            actor_ref=actor_ref, tick=tick, reason=f"Replacement for {old_ref}: {reason}",
            event_id=f"{event_id}:SOURCE-LINK")
    updated = add_work_item(updated, record_id=f"SOURCE-SUPERSESSION:{event_id}",
        kind="CHRONOLOGY_NOTE", actor_ref=actor_ref, tick=tick, reason=reason,
        source_refs=(old_ref, new_ref), event_id=event_id,
        attributes={"record_type": "SOURCE_SUPERSESSION",
            "old_source_ref": old_ref, "old_source_version": old_ver,
            "new_source_ref": new_ref, "new_source_version": new_ver,
            "affected_lead_ids": affected_ids,
            "prior_decisions_unchanged": True, "notification_required": True})
    for lead_id in affected_ids:
        lead = next(item for item in updated.items if item.record_id == lead_id)
        attrs = dict(lead.attributes)
        versions = dict(attrs.get("source_versions", ()))
        if versions.get(old_ref) != old_ver:
            raise InvestigationError("affected lead source version does not match the superseded version")
        corrections = tuple(attrs.get("source_corrections", ())) + (
            (old_ref, old_ver, new_ref, new_ver, event_id),
        )
        updated = update_work_item(updated, record_id=lead_id, status=lead.status,
            attributes={**attrs, "source_corrections": corrections},
            actor_ref=actor_ref, tick=tick,
            reason=f"Source {old_ref} superseded by {new_ref}: {reason}",
            event_id=f"{event_id}:LEAD:{lead_id}")
    return updated

def record_person_detail_promotion(inv: Investigation, *, person_id: int,
                                   source_ref: str, source_version: str,
                                   promotion_id: int, authority_ref: str,
                                   actor_ref: str, tick: int, reason: str,
                                   event_id: str) -> Investigation:
    """Link a BP03 monotonic FULL-detail promotion to its investigative source."""
    if type(person_id) is not int or person_id <= 0:
        raise InvestigationError("canonical BP03 person_id must be a positive integer")
    if type(promotion_id) is not int or promotion_id <= 0:
        raise InvestigationError("BP03 promotion_id must be a positive integer")
    source = _required(source_ref, "source_ref")
    version = _required(source_version, "source_version")
    authority = _required(authority_ref, "authority_ref")
    if not isinstance(actor_ref, str) or not actor_ref.startswith("npc-director:"):
        raise InvestigationError("person detail promotion must be processed by NPC Director")
    if source not in inv.source_refs:
        raise InvestigationError("person detail promotion requires an already linked source")
    source_item = next((item for item in inv.items
        if item.record_id == f"SRC:{source}" and item.kind == "SOURCE_REFERENCE"), None)
    if source_item is None or dict(source_item.attributes).get("source_version") != version:
        raise InvestigationError("person detail promotion source version is not the linked owner version")
    return add_work_item(
        inv, record_id=f"PERSON-PROMOTION:{_required(event_id, 'event_id')}",
        kind="PERSON_PROMOTION", actor_ref=actor_ref, tick=tick,
        reason=reason, event_id=event_id, source_refs=(source,),
        attributes={
            "person_id": person_id,
            "source_ref": source,
            "source_version": version,
            "promotion_id": promotion_id,
            "detail_level": "FULL",
            "authority_ref": authority,
            "monotonic": True,
        },
    )


def record_source_withdrawal(inv: Investigation, *, source_ref: str,
                              source_version: str, disposition: str,
                              policy_ref: str, source_owner_ref: str,
                              authority_ref: str, actor_ref: str, tick: int,
                              reason: str, event_id: str) -> Investigation:
    """Append a BP16 audit notice when an owner withdraws or restricts a linked source."""
    source = _required(source_ref, "source_ref")
    version = _required(source_version, "source_version")
    policy = _required(policy_ref, "policy_ref")
    source_owner = _required(source_owner_ref, "source_owner_ref")
    authority = _required(authority_ref, "authority_ref")
    if disposition not in {"WITHDRAWN", "RESTRICTED"}:
        raise InvestigationError("source disposition must be WITHDRAWN or RESTRICTED")
    if source not in inv.source_refs:
        raise InvestigationError("withdrawn or restricted source must remain linked to the investigation")
    original = next((item for item in inv.items
        if item.record_id == f"SRC:{source}" and item.kind == "SOURCE_REFERENCE"), None)
    if original is None or dict(original.attributes).get("source_version") != version:
        raise InvestigationError("source withdrawal must identify the exact immutable linked version")
    return add_work_item(
        inv, record_id=f"SOURCE-WITHDRAWAL:{_required(event_id, 'event_id')}",
        kind="CHRONOLOGY_NOTE", actor_ref=actor_ref, tick=tick,
        reason=reason, event_id=event_id, source_refs=(source,),
        attributes={
            "record_type": "SOURCE_WITHDRAWAL",
            "source_ref": source,
            "source_version": version,
            "disposition": disposition,
            "policy_ref": policy,
            "source_owner_ref": source_owner,
            "authority_ref": authority,
            "withdrawal_reason": _required(reason, "reason"),
            "notification_required": True,
            "content_copied": False,
        },
    )


def record_time_conflict(inv: Investigation, *, conflict_id: str,
                         observations: tuple[Mapping[str, Any], ...],
                         actor_ref: str, tick: int, reason: str,
                         event_id: str) -> Investigation:
    """Preserve contradictory source times without selecting an unsupported winner."""
    conflict_ref = _required(conflict_id, "conflict_id")
    if not isinstance(observations, tuple) or len(observations) < 2:
        raise InvestigationError("a time conflict requires at least two source observations")
    normalized = []
    observation_ids = set()
    source_refs = set()
    for observation in observations:
        if not isinstance(observation, Mapping):
            raise InvestigationError("each time observation must be a mapping")
        observation_id = _required(observation.get("observation_id"), "observation_id")
        source_ref = _required(observation.get("source_ref"), "source_ref")
        reported_time = _required(observation.get("reported_time"), "reported_time")
        time_basis = _required(observation.get("time_basis"), "time_basis")
        uncertainty = _required(observation.get("uncertainty"), "uncertainty")
        if observation_id in observation_ids:
            raise InvestigationError("time observation IDs must be unique")
        if source_ref not in inv.source_refs:
            raise InvestigationError("each conflicting time must cite an already linked source")
        observation_ids.add(observation_id)
        source_refs.add(source_ref)
        normalized.append({
            "observation_id": observation_id,
            "source_ref": source_ref,
            "reported_time": reported_time,
            "time_basis": time_basis,
            "uncertainty": uncertainty,
        })
    if len(source_refs) < 2:
        raise InvestigationError("a time conflict must preserve at least two distinct sources")
    return add_work_item(
        inv, record_id=conflict_ref, kind="CHRONOLOGY_NOTE",
        actor_ref=actor_ref, tick=tick, reason=reason, event_id=event_id,
        source_refs=tuple(sorted(source_refs)),
        attributes={
            "record_type": "TIME_CONFLICT",
            "observations": tuple(normalized),
            "resolution_state": "UNRESOLVED",
            "winner_selected": False,
        },
    )


def link_source_representation(inv: Investigation, *, representation_id: str,
                               source_ref: str, source_version: str,
                               representation_kind: str,
                               derived_from_ref: str | None,
                               actor_ref: str, tick: int,
                               reason: str, event_id: str) -> Investigation:
    """Keep original and summary source representations explicitly distinct."""
    if representation_kind not in {"ORIGINAL", "SUMMARY"}:
        raise InvestigationError("source representation must be ORIGINAL or SUMMARY")
    if source_ref not in inv.source_refs:
        raise InvestigationError("source representation must reference a linked source")
    if representation_kind == "ORIGINAL" and derived_from_ref is not None:
        raise InvestigationError("an original source cannot be labelled as derived")
    if representation_kind == "SUMMARY" and (
        not derived_from_ref or derived_from_ref not in inv.source_refs
    ):
        raise InvestigationError("a summary must identify its linked original source")
    return add_work_item(inv, record_id=representation_id, kind="CHRONOLOGY_NOTE",
        actor_ref=actor_ref, tick=tick, reason=reason, event_id=event_id,
        source_refs=tuple(x for x in (source_ref, derived_from_ref) if x),
        attributes={"record_type":"SOURCE_REPRESENTATION",
            "representation_kind":representation_kind,
            "source_ref":source_ref,"source_version":_required(source_version,"source_version"),
            "derived_from_ref":derived_from_ref,"content_copied":False})



def record_examiner_interpretation(inv: Investigation, *, interpretation_id: str,
                                   report_ref: str, source_version: str,
                                   finding_refs: tuple[str, ...], discipline: str,
                                   limitations: tuple[str, ...],
                                   examiner_ref: str, actor_ref: str,
                                   tick: int, reason: str, event_id: str) -> Investigation:
    """Reference BP24's interpretation without copying its report into BP16."""
    if _actor(examiner_ref) != _actor(actor_ref):
        raise PermissionError("examiner interpretation must be attributed to its author")
    if not finding_refs or not limitations:
        raise InvestigationError("examiner interpretation requires finding refs and limitations")
    return add_work_item(inv, record_id=interpretation_id, kind="CHRONOLOGY_NOTE",
        actor_ref=actor_ref, tick=tick, reason=reason, event_id=event_id,
        source_refs=tuple(dict.fromkeys((report_ref, *finding_refs))),
        attributes={"record_type":"EXAMINER_INTERPRETATION",
            "report_ref":_required(report_ref,"report_ref"),
            "source_version":_required(source_version,"source_version"),
            "finding_refs":finding_refs,"discipline":_required(discipline,"discipline"),
            "limitations":limitations,"examiner_ref":examiner_ref,
            "copied_report_text":False})


def record_investigator_inference(inv: Investigation, *, inference_id: str,
                                  examiner_interpretation_ref: str,
                                  proposition: str, rationale: str,
                                  supporting_refs: tuple[str, ...],
                                  contrary_refs: tuple[str, ...],
                                  actor_ref: str, tick: int,
                                  reason: str, event_id: str) -> Investigation:
    """Keep the investigator's inference separate and explicitly linked to BP24."""
    interpretation = next((x for x in inv.items if x.record_id == examiner_interpretation_ref
        and x.kind == "CHRONOLOGY_NOTE"
        and dict(x.attributes).get("record_type") == "EXAMINER_INTERPRETATION"), None)
    if interpretation is None:
        raise InvestigationError("a BP24 examiner interpretation reference is required")
    return add_work_item(inv, record_id=inference_id, kind="HYPOTHESIS",
        actor_ref=actor_ref, tick=tick, reason=reason, event_id=event_id,
        source_refs=tuple(dict.fromkeys((*supporting_refs, *contrary_refs,
                                         examiner_interpretation_ref))),
        attributes={"proposition":_required(proposition,"proposition"),
            "rationale":_required(rationale,"rationale"),
            "supporting_refs":supporting_refs,"contrary_refs":contrary_refs,
            "basis_type":"INVESTIGATOR_INFERENCE",
            "examiner_interpretation_ref":examiner_interpretation_ref,
            "subjective_confidence":"UNASSESSED"})



def record_cross_case_source_link(inv: Investigation, other_inv: Investigation, *,
                                  source_ref: str, source_version: str,
                                  owner_permission_ref: str, owner_ref: str,
                                  actor_ref: str, tick: int, reason: str,
                                  event_id: str, access_policy: Any) -> Investigation:
    """Link a source already owned by another case without copying its content."""
    from runtime.bp16_access import require_investigation_access, require_source_owner_share
    if not isinstance(other_inv, Investigation) or other_inv.case_id == inv.case_id:
        raise InvestigationError("cross-case source must belong to a different BP15 case")
    if source_ref not in other_inv.source_refs:
        raise InvestigationError("source must already be linked in its authoritative case investigation")
    if not all(isinstance(x, str) and x.strip() for x in
               (source_version, owner_permission_ref, owner_ref)):
        raise InvestigationError("source version, owner and permission reference are required")
    try:
        require_investigation_access(access_policy, actor_ref=actor_ref,
            action="share_source", investigation_id=inv.investigation_id,
            purpose="cross_case_source_link")
        require_investigation_access(access_policy, actor_ref=actor_ref,
            action="share_source", investigation_id=other_inv.investigation_id,
            purpose="cross_case_source_link")
        require_source_owner_share(access_policy, actor_ref=actor_ref,
            source_ref=source_ref)
    except PermissionError as exc:
        raise PermissionError("BP42 denied cross-case source linking") from exc
    return add_work_item(inv, record_id=f"XCASE:{event_id}", kind="CHRONOLOGY_NOTE",
        actor_ref=actor_ref, tick=tick, reason=reason, event_id=event_id,
        source_refs=(source_ref,),
        attributes={"record_type":"CROSS_CASE_SOURCE_LINK",
            "other_case_ref":other_inv.case_id,
            "other_investigation_ref":other_inv.investigation_id,
            "source_ref":source_ref,"source_version":source_version,
            "source_owner_ref":owner_ref,"owner_permission_ref":owner_permission_ref,
            "content_copied":False,"access_checked_for_both_cases":True})



def create_plan_version(inv: Investigation, *, plan_id: str, version: int,
                        scope: str, objectives: tuple[str, ...],
                        actor_ref: str, tick: int, reason: str,
                        approval_state: str = "WORKING",
                        supervisor_ref: str | None = None,
                        approval_ref: str | None = None) -> Investigation:
    if type(version) is not int or version < 1 or approval_state not in {"WORKING","APPROVED_FOR_DIRECTION"}:
        raise InvestigationError("invalid plan version or approval state")
    if approval_state == "APPROVED_FOR_DIRECTION" and not all((supervisor_ref, approval_ref)):
        raise InvestigationError("directional plan approval requires supervisor and authority reference")
    return add_work_item(inv, record_id=plan_id, kind="WORKSTREAM",
        actor_ref=actor_ref, tick=tick, reason=reason,
        attributes={"record_type":"INVESTIGATION_PLAN","version":version,
            "scope":_required(scope,"scope"),"objectives":objectives,
            "approval_state":approval_state,"supervisor_ref":supervisor_ref,
            "approval_ref":approval_ref})


def create_investigation_report(inv: Investigation, *, report_id: str,
                                as_of_tick: int, author_ref: str, scope: str,
                                summary: str, source_versions: Mapping[str, str],
                                limitations: tuple[str, ...], classification: str,
                                actor_ref: str, tick: int, reason: str) -> Investigation:
    if as_of_tick < inv.created_tick or as_of_tick > tick:
        raise InvestigationError("report as-of tick must fall within investigation chronology")
    if not source_versions or any(not k or not v for k, v in source_versions.items()):
        raise InvestigationError("report must identify exact source versions")
    return add_work_item(inv, record_id=report_id, kind="CHRONOLOGY_NOTE",
        actor_ref=actor_ref, tick=tick, reason=reason,
        source_refs=tuple(source_versions.keys()),
        attributes={"record_type":"INTERNAL_ASSESSMENT_DRAFT","as_of_tick":as_of_tick,
            "author_ref":_required(author_ref,"author_ref"),"scope":_required(scope,"scope"),
            "summary":_required(summary,"summary"),"source_versions":dict(source_versions),
            "limitations":limitations,"classification":_required(classification,"classification"),
            "adjudicated_fact":False,"disclosure_owner":"BP27"})


def investigation_register_page(inv: Investigation, *, offset: int, limit: int) -> tuple[InvestigationItem, ...]:
    if type(offset) is not int or offset < 0 or type(limit) is not int or not 1 <= limit <= 200:
        raise InvestigationError("register pagination requires offset >= 0 and limit 1..200")
    return inv.items[offset:offset + limit]


def investigation_completion_state(inv: Investigation) -> dict[str, Any]:
    outstanding = tuple(x.record_id for x in inv.items
        if x.kind == "SPECIALIST_REQUEST" and x.status in {"DRAFT","SUBMITTED","DELAYED","CLARIFICATION"})
    open_tasks = tuple(x.task_id for x in inv.tasks if x.status not in {"COMPLETED","CANCELLED"})
    return {"status":inv.status,"outstanding_specialist_requests":outstanding,
            "open_tasks":open_tasks,"administratively_complete":not outstanding and not open_tasks,
            "warning":"Administrative completeness is not a finding of truth or guilt."}



def npc_task_eligibility(task: InvestigationTask, *, npc_ref: str,
                         capabilities: tuple[str, ...], authorities: tuple[str, ...],
                         known_source_refs: tuple[str, ...], available: bool,
                         simulation_paused: bool) -> tuple[bool, str]:
    """Fail-closed eligibility check; it never selects work or advances time."""
    _actor(npc_ref)
    if not npc_ref.startswith("npc-director:"):
        return False, "NPC Director actor required"
    if simulation_paused:
        return False, "simulation is paused"
    if not available:
        return False, "NPC is unavailable"
    if task.status not in {"ASSIGNED", "IN_PROGRESS"} or task.owner_ref != npc_ref:
        return False, "task is not assigned to this NPC"
    if not set(task.required_capabilities).issubset(capabilities):
        return False, "required capability missing"
    if not set(task.required_authorities).issubset(authorities):
        return False, "required authority missing"
    if not set(task.knowledge_refs).issubset(known_source_refs):
        return False, "required source knowledge not held"
    return True, "eligible for explicitly assigned task"


def create_workstream(inv: Investigation, *, workstream_id: str, title: str,
                      scope: str, actor_ref: str, tick: int, reason: str) -> Investigation:
    return add_work_item(inv, record_id=workstream_id, kind="WORKSTREAM",
        actor_ref=actor_ref, tick=tick, reason=reason,
        attributes={"title": _required(title, "title"), "scope": _required(scope, "scope")})


def add_objective(inv: Investigation, *, objective_id: str, statement: str,
                  rationale: str, actor_ref: str, tick: int, reason: str,
                  closure_criteria: str = "") -> Investigation:
    return add_work_item(inv, record_id=objective_id, kind="OBJECTIVE",
        actor_ref=actor_ref, tick=tick, reason=reason,
        attributes={"statement": _required(statement, "statement"),
                    "rationale": _required(rationale, "rationale"),
                    "closure_criteria": closure_criteria})


def add_lead(inv: Investigation, *, lead_id: str, description: str,
             basis: str, actor_ref: str, tick: int, reason: str,
             source_refs: tuple[str, ...] = (),
             source_versions: Mapping[str, str] | None = None,
             disposition: str = "UNASSESSED",
             priority: str = "NORMAL",
             evidential_direction: str = "NEUTRAL",
             bp21_anonymous_item: Any | None = None,
             source_limitations: tuple[str, ...] = ()) -> Investigation:
    if priority not in {"LOW", "NORMAL", "HIGH", "URGENT"}:
        raise InvestigationError("lead priority must be LOW, NORMAL, HIGH or URGENT")
    if evidential_direction not in {"NEUTRAL", "SUPPORTING", "CONTRARY", "EXCULPATORY", "MIXED"}:
        raise InvestigationError("invalid evidential direction")
    versions = dict(source_versions or {})
    if source_refs and set(versions) != set(source_refs):
        raise InvestigationError("source_versions must identify the exact version of every lead source")
    attributes = {"description": _required(description, "description"),
        "basis": _required(basis, "basis"), "priority": priority,
        "evidential_direction": evidential_direction,
        "source_refs": source_refs, "source_versions": versions}
    if bp21_anonymous_item is not None:
        attributes.update({"source_owner":"BP21",
            "bp21_item_ref":bp21_anonymous_item.item_id,
            "source_type":"ANONYMOUS","anonymous_source":True,
            "handling":bp21_anonymous_item.handling,
            "source_limitations":tuple(source_limitations)})
    return add_work_item(inv, record_id=lead_id, kind="LEAD",
        actor_ref=actor_ref, tick=tick, reason=reason, source_refs=source_refs,
        status=disposition, attributes=attributes,
        bp21_anonymous_item=bp21_anonymous_item,
        source_limitations=source_limitations)


def add_bp21_anonymous_lead(inv: Investigation, *, lead_id: str,
                               description: str, basis: str,
                               intelligence_item: Any, source_version: str,
                               source_limitations: tuple[str, ...],
                               actor_ref: str, tick: int, reason: str) -> Investigation:
    """Create a lead from the actual BP21 anonymous item, preserving its controls.

    BP21 remains the owner of the intelligence item. BP16 stores only the
    owner reference, pinned source version, handling label and stated limits.
    """
    from runtime.bp21_intelligence import IntelligenceItem
    if not isinstance(intelligence_item, IntelligenceItem):
        raise InvestigationError("a BP21-owned intelligence item is required")
    if intelligence_item.source_type.strip().upper() != "ANONYMOUS":
        raise InvestigationError("BP21 item must be explicitly classified as ANONYMOUS")
    if intelligence_item.handling not in {"INTERNAL", "RESTRICTED", "COMPARTMENTED"}:
        raise InvestigationError("BP21 item has an invalid handling restriction")
    limits = tuple(_required(x, "source limitation") for x in source_limitations)
    if not limits:
        raise InvestigationError("anonymous intelligence requires explicit source limitations")
    version = _required(source_version, "source_version")
    source_ref = _required(intelligence_item.source_ref, "BP21 source_ref")
    updated = inv
    existing = next((x for x in updated.items
        if x.record_id == f"SRC:{source_ref}" and x.kind == "SOURCE_REFERENCE"), None)
    if existing is None:
        updated = link_source(updated, source_ref=source_ref,
            source_version=version, actor_ref=actor_ref, tick=tick,
            reason=f"BP21 anonymous intelligence source: {reason}",
            event_id=f"{lead_id}:BP21-SOURCE")
    elif dict(existing.attributes).get("source_version") != version:
        raise InvestigationError("BP21 source is already linked at a different immutable version")
    return add_lead(updated, lead_id=lead_id, description=description,
        basis=basis, actor_ref=actor_ref, tick=tick, reason=reason,
        source_refs=(source_ref,), source_versions={source_ref: version},
        bp21_anonymous_item=intelligence_item, source_limitations=limits)


def add_hypothesis(inv: Investigation, *, hypothesis_id: str, proposition: str,
                   supporting_refs: tuple[str, ...], contrary_refs: tuple[str, ...],
                   actor_ref: str, tick: int, reason: str,
                   assumptions: tuple[str, ...] = (),
                   subjective_confidence: str | None = None,
                   confidence_rationale: str = "") -> Investigation:
    if subjective_confidence is not None and subjective_confidence not in {
        "LOW", "MODERATE", "HIGH", "UNASSESSED"
    }:
        raise InvestigationError("hypothesis confidence must be a subjective label")
    return add_work_item(inv, record_id=hypothesis_id, kind="HYPOTHESIS",
        actor_ref=actor_ref, tick=tick, reason=reason,
        source_refs=tuple(dict.fromkeys((*supporting_refs, *contrary_refs))),
        attributes={"proposition": _required(proposition, "proposition"),
                    "supporting_refs": supporting_refs, "contrary_refs": contrary_refs,
                    "assumptions": assumptions,
                    "subjective_confidence": subjective_confidence,
                    "confidence_rationale": confidence_rationale})



def supersede_hypothesis(inv: Investigation, *, prior_hypothesis_id: str,
                         successor_hypothesis_id: str, proposition: str,
                         supporting_refs: tuple[str, ...],
                         contrary_refs: tuple[str, ...],
                         assumptions: tuple[str, ...],
                         actor_ref: str, tick: int, reason: str,
                         event_id: str, access_policy: Any) -> Investigation:
    """Create a linked hypothesis revision while retaining the superseded record."""
    from runtime.bp16_access import require_investigation_access
    try:
        require_investigation_access(access_policy, actor_ref=actor_ref,
            action="write", investigation_id=inv.investigation_id,
            purpose="revise_hypothesis")
    except PermissionError as exc:
        raise PermissionError("BP42 denied hypothesis revision") from exc
    prior = next((x for x in inv.items if x.record_id == prior_hypothesis_id
        and x.kind == "HYPOTHESIS"), None)
    if prior is None:
        raise InvestigationError("prior hypothesis not found")
    if prior.status == "SUPERSEDED":
        raise InvestigationError("hypothesis is already superseded")
    prior_attrs = dict(prior.attributes)
    revision_no = prior_attrs.get("revision_no", 1)
    if type(revision_no) is not int or revision_no < 1:
        raise InvestigationError("prior hypothesis revision metadata is invalid")
    changed = update_work_item(inv, record_id=prior_hypothesis_id,
        status="SUPERSEDED", actor_ref=actor_ref, tick=tick,
        reason=reason, event_id=f"{event_id}:SUPERSEDE",
        attributes={**prior_attrs,"superseded_by":successor_hypothesis_id,
                    "superseded_tick":tick,"supersession_reason":reason})
    successor = add_work_item(changed, record_id=successor_hypothesis_id,
        kind="HYPOTHESIS", actor_ref=actor_ref, tick=tick, reason=reason,
        event_id=f"{event_id}:SUCCESSOR",
        source_refs=tuple(dict.fromkeys((*supporting_refs,*contrary_refs))),
        attributes={"proposition":_required(proposition,"proposition"),
            "supporting_refs":supporting_refs,"contrary_refs":contrary_refs,
            "assumptions":assumptions,"subjective_confidence":"UNASSESSED",
            "confidence_rationale":"","revision_no":revision_no+1,
            "supersedes_ref":prior_hypothesis_id})
    return successor


def get_hypothesis_history(inv: Investigation, *, hypothesis_id: str,
                           actor_ref: str, access_policy: Any) -> tuple[InvestigationItem, ...]:
    """Return a BP42-authorised immutable revision chain for one hypothesis."""
    from runtime.bp16_access import require_investigation_access
    try:
        require_investigation_access(access_policy, actor_ref=actor_ref,
            action="read", investigation_id=inv.investigation_id,
            purpose="hypothesis_history")
    except PermissionError as exc:
        raise PermissionError("BP42 denied hypothesis history retrieval") from exc
    by_id = {x.record_id:x for x in inv.items if x.kind == "HYPOTHESIS"}
    current = by_id.get(hypothesis_id)
    if current is None:
        raise InvestigationError("hypothesis not found")
    reverse_chain = [current]
    seen = {hypothesis_id}
    while dict(reverse_chain[-1].attributes).get("supersedes_ref"):
        prior_id = dict(reverse_chain[-1].attributes)["supersedes_ref"]
        if prior_id in seen or prior_id not in by_id:
            raise InvestigationError("hypothesis revision chain is invalid")
        seen.add(prior_id)
        reverse_chain.append(by_id[prior_id])
    chain = list(reversed(reverse_chain))
    while dict(chain[-1].attributes).get("superseded_by"):
        next_id = dict(chain[-1].attributes)["superseded_by"]
        if next_id in seen or next_id not in by_id:
            raise InvestigationError("hypothesis revision chain is invalid")
        seen.add(next_id)
        chain.append(by_id[next_id])
    return tuple(chain)


def record_decision(inv: Investigation, *, decision_id: str, question: str,
                    rationale: str, decision: str, actor_ref: str, tick: int,
                    reason: str, source_refs: tuple[str, ...] = (),
                    source_versions: Mapping[str, str] | None = None,
                    source_version_reader: Callable[[str], str | None] | None = None,
                    alternatives_considered: tuple[str, ...] = (),
                    uncertainty: str = "", authority_ref: str = "PLAYER-DIRECTION",
                    authority_register: Any | None = None) -> Investigation:
    """Record a player decision, or require BP30 authority for an NPC decision.

    Saltwater has one human player. NPC decisions are made by the NPC Director
    and must carry an effective BP30 grant; a caller-supplied authority label
    alone never authorises an NPC mutation.
    """
    refs = tuple(_required(x, "source_ref") for x in source_refs)
    if len(refs) != len(set(refs)):
        raise InvestigationError("decision source references must be unique")
    versions = dict(source_versions or {})
    if set(versions) != set(refs):
        if refs or versions:
            raise InvestigationError("every decision source reference requires its exact immutable version")
    if any(not isinstance(version, str) or not version.strip()
           for version in versions.values()):
        raise InvestigationError("decision source versions must be non-empty immutable version identifiers")
    if refs:
        if source_version_reader is None or not callable(source_version_reader):
            raise InvestigationError("decision source versions must be checked against their owning source registries")
        for source_ref in refs:
            try:
                current_version = source_version_reader(source_ref)
            except Exception as exc:
                raise InvestigationError("owning source registry could not verify a decision source version") from exc
            if not isinstance(current_version, str) or not current_version.strip():
                raise InvestigationError("decision source is missing from its owning source registry")
            if current_version != versions[source_ref]:
                raise InvestigationError("decision source version does not match the owning source registry")
    return add_work_item(inv, record_id=decision_id, kind="DECISION",
        actor_ref=actor_ref, tick=tick, reason=reason, source_refs=refs,
        attributes={"question": _required(question, "question"),
                    "rationale": _required(rationale, "rationale"),
                    "decision": _required(decision, "decision"),
                    "authority_ref": _required(authority_ref, "authority_ref"),
                    "source_versions": versions,
                    "alternatives_considered": alternatives_considered,
                    "uncertainty": uncertainty}, status="RECORDED",
        authority_register=authority_register)


def submit_specialist_request(inv: Investigation, *, request_id: str,
                              owner_division: str, requested_action: str,
                              scope: str, purpose: str, authority_ref: str,
                              actor_ref: str, tick: int, reason: str,
                              source_refs: tuple[str, ...] = ()) -> Investigation:
    division = _required(owner_division, "owner_division").upper()
    if division not in {f"BP{x}" for x in range(17, 28)}:
        raise InvestigationError("specialist request owner must be BP17-BP27")
    return add_work_item(inv, record_id=request_id, kind="SPECIALIST_REQUEST",
        actor_ref=actor_ref, tick=tick, reason=reason, source_refs=source_refs,
        status="SUBMITTED", attributes={"owner_division": division,
            "requested_action": _required(requested_action, "requested_action"),
            "scope": _required(scope, "scope"), "purpose": _required(purpose, "purpose"),
            "authority_ref": _required(authority_ref, "authority_ref")})


def create_handover(inv: Investigation, *, handover_id: str,
                    from_ref: str, to_ref: str, open_task_refs: tuple[str, ...],
                    knowledge_refs: tuple[str, ...], restrictions: tuple[str, ...] = (),
                    unresolved_lead_refs: tuple[str, ...] = (),
                    actor_ref: str, tick: int, reason: str) -> Investigation:
    if not to_ref.startswith("npc-director:") and to_ref != "player":
        raise InvestigationError("handover recipient must be a player or NPC Director actor")
    tasks = {t.task_id: t for t in inv.tasks}
    if len(open_task_refs) != len(set(open_task_refs)) or any(
        ref not in tasks or tasks[ref].status in {"COMPLETED", "CANCELLED"}
        for ref in open_task_refs
    ):
        raise InvestigationError("handover must reference unique existing open tasks")
    leads = {x.record_id: x for x in inv.items if x.kind == "LEAD"}
    resolved = {"COMPLETED", "EXHAUSTED", "UNSUPPORTED", "CONTRADICTED",
                "DUPLICATE", "OUT_OF_SCOPE"}
    if len(unresolved_lead_refs) != len(set(unresolved_lead_refs)) or any(
        ref not in leads or leads[ref].status in resolved
        for ref in unresolved_lead_refs
    ):
        raise InvestigationError("handover must reference unique unresolved leads")
    if any(not isinstance(ref, str) or not ref.strip()
           for ref in (*knowledge_refs, *restrictions)):
        raise InvestigationError("handover knowledge and restrictions must be non-empty text")
    if len(knowledge_refs) != len(set(knowledge_refs)) or len(restrictions) != len(set(restrictions)):
        raise InvestigationError("handover knowledge and restrictions must be unique")
    source_versions = {}
    source_refs = list(knowledge_refs)
    for lead_ref in unresolved_lead_refs:
        lead = leads[lead_ref]
        lead_attributes = dict(lead.attributes)
        lead_source_refs = tuple(lead_attributes.get("source_refs", ()))
        raw_versions = lead_attributes.get("source_versions", ())
        if isinstance(raw_versions, Mapping):
            versions = dict(raw_versions)
        elif isinstance(raw_versions, tuple):
            try:
                versions = dict(raw_versions)
            except (TypeError, ValueError) as exc:
                raise InvestigationError("handover lead source-version pins are invalid") from exc
        else:
            raise InvestigationError("handover lead source-version pins are invalid")
        if set(versions) != set(lead_source_refs):
            if lead_source_refs:
                raise InvestigationError("unresolved handover lead lacks exact source-version pins")
        for source_ref, version in versions.items():
            if not isinstance(version, str) or not version.strip():
                raise InvestigationError("handover source versions must be non-empty version identifiers")
            prior = source_versions.get(source_ref)
            if prior is not None and prior != version:
                raise InvestigationError("handover contains conflicting source-version pins")
            source_versions[source_ref] = version
            source_refs.append(source_ref)
    return add_work_item(inv, record_id=handover_id, kind="HANDOVER",
        actor_ref=actor_ref, tick=tick, reason=reason,
        attributes={"from_ref": _actor(from_ref), "to_ref": _actor(to_ref),
                    "open_task_refs": open_task_refs, "knowledge_refs": knowledge_refs,
                    "unresolved_lead_refs": unresolved_lead_refs,
                    "source_versions": source_versions,
                    "restrictions": restrictions}, status="PENDING",
        source_refs=tuple(dict.fromkeys(source_refs)))



def assign_npc_task(inv: Investigation, *, task_id: str, npc_ref: str,
                    capabilities: tuple[str, ...], authorities: tuple[str, ...],
                    known_source_refs: tuple[str, ...], available: bool,
                    simulation_paused: bool, access_policy: Any,
                    actor_ref: str, tick: int, reason: str,
                    event_id: str) -> Investigation:
    """BP42-authorised, fail-closed assignment; NPC work is never self-selected."""
    from runtime.bp16_access import require_investigation_access
    try:
        require_investigation_access(access_policy, actor_ref=actor_ref,
            action="write", investigation_id=inv.investigation_id,
            purpose="assign_investigative_task")
    except PermissionError as exc:
        raise PermissionError("BP42 denied investigative task assignment") from exc
    task = next((x for x in inv.tasks if x.task_id == task_id), None)
    if task is None:
        raise InvestigationError("task not found")
    if task.status not in {"OPEN", "BLOCKED"}:
        raise InvestigationError("only open or blocked tasks may be assigned")
    candidate = replace(task, status="ASSIGNED", owner_ref=_actor(npc_ref))
    eligible, explanation = npc_task_eligibility(candidate, npc_ref=npc_ref,
        capabilities=capabilities, authorities=authorities,
        known_source_refs=known_source_refs, available=available,
        simulation_paused=simulation_paused)
    if not eligible:
        raise PermissionError(explanation)
    return update_task(inv, task_id=task_id, new_status="ASSIGNED",
        owner_ref=npc_ref, actor_ref=actor_ref, tick=tick, reason=reason,
        event_id=event_id)



def record_npc_task_result(inv: Investigation, *, task_id: str, npc_ref: str,
                           capabilities: tuple[str, ...], authorities: tuple[str, ...],
                           known_source_refs: tuple[str, ...], available: bool,
                           simulation_paused: bool, result_category: str,
                           result_summary: str, result_source_refs: tuple[str, ...],
                           tick: int, reason: str, event_id: str,
                           access_policy: Any) -> Investigation:
    from runtime.bp16_access import require_investigation_access
    try:
        require_investigation_access(access_policy, actor_ref=npc_ref,
            action="write", investigation_id=inv.investigation_id,
            purpose="record_npc_task_result")
    except PermissionError as exc:
        raise PermissionError("BP42 denied NPC investigative task result") from exc
    task = next((x for x in inv.tasks if x.task_id == task_id), None)
    if task is None:
        raise InvestigationError("task not found")
    eligible, explanation = npc_task_eligibility(task, npc_ref=npc_ref,
        capabilities=capabilities, authorities=authorities,
        known_source_refs=known_source_refs, available=available,
        simulation_paused=simulation_paused)
    if not eligible:
        raise PermissionError(explanation)
    if task.status != "IN_PROGRESS":
        raise InvestigationError("NPC task must be in progress before a result is recorded")
    for dependency in task.dependencies:
        prior = next(x for x in inv.tasks if x.task_id == dependency)
        if prior.status != "COMPLETED":
            raise InvestigationError("NPC task dependencies remain unresolved")
    if not set(result_source_refs).issubset(known_source_refs):
        raise PermissionError("NPC cannot cite source material outside its known information")
    events = _append(inv, event_id=event_id, kind="NPC_TASK_RESULT_RECORDED",
        actor_ref=npc_ref, tick=tick, reason=reason, subject_ref=task_id,
        source_refs=result_source_refs)
    changed = replace(task, status="COMPLETED",
        result_category=_required(result_category, "result_category"),
        result_summary=_required(result_summary, "result_summary"))
    tasks = tuple(changed if x.task_id == task_id else x for x in inv.tasks)
    return replace(inv, status="ACTIVE", tasks=tasks, events=events, version=inv.version + 1)


def task_summary(inv: Investigation) -> dict[str, int]:
    """Neutral administrative counts only; no lead scoring or next-step advice."""
    return {state.lower(): sum(t.status == state for t in inv.tasks) for state in sorted(TASK_STATES)} | {
        "leads": sum(x.kind == "LEAD" for x in inv.items),
        "open_requests": sum(x.kind == "SPECIALIST_REQUEST" and x.status in {"SUBMITTED", "DELAYED", "CLARIFICATION"} for x in inv.items),
        "pending_handovers": sum(x.kind == "HANDOVER" and x.status == "PENDING" for x in inv.items),
    }



def task_deadline_status(inv: Investigation, *, current_tick: int,
                         simulation_paused: bool) -> dict[str, str]:
    """Report optional deadlines using simulation ticks only.

    This is a read-only status view: it never mutates or automatically cancels
    tasks. Paused simulations report PAUSED for open deadline-bearing tasks,
    so no deadline advances until the simulation tick advances again.
    """
    if not isinstance(inv, Investigation):
        raise InvestigationError("an investigation is required")
    if type(current_tick) is not int or current_tick < 0:
        raise InvestigationError("current_tick must be a non-negative integer")
    if type(simulation_paused) is not bool:
        raise InvestigationError("simulation_paused must be boolean")
    statuses = {}
    for task in inv.tasks:
        if task.due_tick is None:
            status = "NO_DEADLINE"
        elif task.status in {"COMPLETED", "CANCELLED"}:
            status = "CLOSED"
        elif simulation_paused:
            status = "PAUSED"
        elif current_tick < task.due_tick:
            status = "ON_TRACK"
        elif current_tick == task.due_tick:
            status = "DUE"
        else:
            status = "OVERDUE"
        statuses[task.task_id] = status
    return statuses


def investigation_snapshot(inv: Investigation) -> dict[str, Any]:
    """JSON-safe durable snapshot; excludes no audit events and contains no hidden truth."""
    return {
        "investigation_id": inv.investigation_id, "case_id": inv.case_id, "title": inv.title,
        "status": inv.status, "created_by": inv.created_by, "created_tick": inv.created_tick,
        "version": inv.version, "source_refs": list(inv.source_refs),
        "tasks": [{"task_id": t.task_id, "description": t.description, "status": t.status,
            "owner_ref": t.owner_ref, "created_tick": t.created_tick,
            "required_capabilities": list(t.required_capabilities),
            "required_authorities": list(t.required_authorities), "knowledge_refs": list(t.knowledge_refs),
            "dependencies": list(t.dependencies), "result_category": t.result_category,
            "result_summary": t.result_summary, "priority": t.priority,
            "due_tick": t.due_tick, "attempt_of": t.attempt_of,
            "idempotency_key": t.idempotency_key,
            "assignment_history": [list(x) for x in t.assignment_history],
            "priority_history": [list(x) for x in t.priority_history],
            "required_asset_refs": list(t.required_asset_refs),
            "asset_reservation_refs": [list(x) for x in t.asset_reservation_refs],
            "asset_reservation_changes": [list(x) for x in t.asset_reservation_changes]} for t in inv.tasks],
        "items": [{"record_id": x.record_id, "kind": x.kind, "status": x.status,
            "created_by": x.created_by, "created_tick": x.created_tick,
            "attributes": dict(x.attributes)} for x in inv.items],
        "events": [{"event_id": e.event_id, "kind": e.kind, "actor_ref": e.actor_ref,
            "tick": e.tick, "reason": e.reason, "subject_ref": e.subject_ref,
            "source_refs": list(e.source_refs), "authority_ref": e.authority_ref,
            "causation_event_id": e.causation_event_id,
            "correlation_id": e.correlation_id}
            for e in inv.events],
    }


def restore_investigation(snapshot: Mapping[str, Any]) -> Investigation:
    """Rebuild an immutable in-memory view from a trusted BP38/BP39 snapshot."""
    if not isinstance(snapshot, Mapping):
        raise InvestigationError("snapshot must be a mapping")
    required = {"investigation_id", "case_id", "title", "status", "created_by",
                "created_tick", "version", "source_refs", "tasks", "items", "events"}
    if set(snapshot) != required or snapshot["status"] not in INVESTIGATION_STATES:
        raise InvestigationError("invalid investigation snapshot shape")
    events = tuple(InvestigationEvent(**{**e, "source_refs": tuple(
        _source_ref(ref) for ref in e.get("source_refs", ())
    )}) for e in snapshot["events"])
    source_refs = tuple(_source_ref(ref) for ref in snapshot["source_refs"])
    tasks = tuple(InvestigationTask(**{**t, "required_capabilities": tuple(t.get("required_capabilities", ())),
        "required_authorities": tuple(t.get("required_authorities", ())), "knowledge_refs": tuple(t.get("knowledge_refs", ())),
        "dependencies": tuple(t.get("dependencies", ())),
        "assignment_history": tuple(tuple(x) for x in t.get("assignment_history", ())),
        "priority_history": tuple(tuple(x) for x in t.get("priority_history", ())),
        "required_asset_refs": tuple(t.get("required_asset_refs", ())),
        "asset_reservation_refs": tuple(tuple(x) for x in t.get("asset_reservation_refs", ())),
        "asset_reservation_changes": tuple(tuple(x) for x in t.get("asset_reservation_changes", ()))}) for t in snapshot["tasks"])
    items = tuple(InvestigationItem(x["record_id"], x["kind"], x["status"], x["created_by"],
        x["created_tick"], _attributes(x["attributes"])) for x in snapshot["items"])
    for item in items:
        if item.kind == "SCENE":
            _validate_scene_attributes(dict(item.attributes))
    inv = Investigation(snapshot["investigation_id"], snapshot["case_id"], snapshot["title"],
        snapshot["status"], snapshot["created_by"], _tick(snapshot["created_tick"]),
        tasks, source_refs, events, items, snapshot["version"])
    if not events or events[0].kind != "INVESTIGATION_OPENED":
        raise InvestigationError("snapshot lacks opening event")
    if any(events[i].tick > events[i+1].tick for i in range(len(events)-1)):
        raise InvestigationError("snapshot event chronology is not monotonic")
    if len({e.event_id for e in events}) != len(events):
        raise InvestigationError("snapshot event IDs are not unique")
    return inv
