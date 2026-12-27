"""BP22 compact fictional crime-scene records for Saltwater.

Text-first game mechanics only. BP22 owns scene status, access log, search-area
progress and scene notes. BP15/BP16/BP20/BP23 remain the owners of their records.
No media files, forensic conclusions or hidden truth. The domain rules remain
database-free; the BP22 store adapter persists complete scene snapshots through BP38.
"""
from __future__ import annotations
from dataclasses import asdict, dataclass, replace
import hashlib
import json
from typing import Callable

SCENE_STATES = frozenset({"PROPOSED", "DESIGNATED", "ASSESSED", "CONTROLLED",
                          "EXAMINATION", "SUSPENDED", "RELEASED", "REOPENED", "CLOSED", "CANCELLED"})
AREA_STATES = frozenset({"PLANNED", "IN_PROGRESS", "COMPLETED", "PARTIAL", "INACCESSIBLE", "DEFERRED"})


class SceneError(ValueError):
    """Invalid scene record or action."""


def _required(value: str, field: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise SceneError(f"{field} is required")
    return value.strip()


def _actor(value: str) -> str:
    value = _required(value, "actor_ref")
    if value == "player" or (value.startswith("npc-director:") and value[13:].strip()):
        return value
    raise PermissionError("actor must be the player or an NPC Director actor")


def _tick(value: int, minimum: int = 0) -> int:
    if type(value) is not int or value < minimum:
        raise SceneError("tick must be a non-negative monotonic integer")
    return value


@dataclass(frozen=True, slots=True)
class SceneEvent:
    event_id: str
    kind: str
    actor_ref: str
    tick: int
    detail: str


@dataclass(frozen=True, slots=True)
class SceneAccess:
    access_id: str
    person_ref: str
    role: str
    action: str
    purpose: str
    zone_ref: str
    tick: int
    uncertainty: str


@dataclass(frozen=True, slots=True)
class SearchArea:
    area_id: str
    description: str
    status: str
    limitations: str


@dataclass(frozen=True, slots=True)
class SceneNote:
    note_id: str
    description: str
    source_ref: str | None
    certainty: str
    limitation: str
    tick: int
    actor_ref: str


@dataclass(frozen=True, slots=True)
class SceneBoundary:
    boundary_id: str
    description: str
    access_point_refs: tuple[str, ...]
    confidence: str
    limitation: str
    status: str


@dataclass(frozen=True, slots=True)
class SceneHazard:
    hazard_id: str
    category: str
    description: str
    severity: str
    status: str
    controls: str
    escalation_ref: str | None
    limitations: str
    tick: int
    actor_ref: str


@dataclass(frozen=True, slots=True)
class SearchActivity:
    activity_id: str
    area_id: str
    method: str
    person_refs: tuple[str, ...]
    observations: str
    limitations: str
    tick: int
    actor_ref: str


@dataclass(frozen=True, slots=True)
class SceneRecoveryLink:
    recovery_ref: str
    source_ref: str | None
    collector_ref: str | None
    context: str
    limitations: str
    tick: int
    actor_ref: str


@dataclass(frozen=True, slots=True)
class Scene:
    scene_id: str
    scene_type: str
    location_ref: str
    case_refs: tuple[str, ...]
    incident_refs: tuple[str, ...]
    authority_ref: str
    purpose: str
    status: str
    created_tick: int
    access_log: tuple[SceneAccess, ...]
    search_areas: tuple[SearchArea, ...]
    notes: tuple[SceneNote, ...]
    boundaries: tuple[SceneBoundary, ...]
    hazards: tuple[SceneHazard, ...]
    search_activities: tuple[SearchActivity, ...]
    recovery_links: tuple[SceneRecoveryLink, ...]
    recovery_refs: tuple[str, ...]
    events: tuple[SceneEvent, ...]



def source_version_for_ref(source_ref: str, *,
                           scene_lookup: Callable[[str], Scene | None]) -> str | None:
    """Return a deterministic content version for a BP22 scene reference.

    BP22 remains the sole owner of scene records. The lookup is supplied by
    the owning application; this adapter neither copies nor persists scenes.
    """
    ref = _required(source_ref, "source_ref")
    prefix = "BP22:SCENE-"
    if not ref.startswith(prefix):
        return None
    scene_id = ref[len(prefix):]
    if not scene_id:
        return None
    scene = scene_lookup(scene_id)
    if scene is None or scene.scene_id != scene_id:
        return None
    payload = json.dumps(asdict(scene), sort_keys=True,
                         separators=(",", ":"), ensure_ascii=False)
    digest = hashlib.sha256(payload.encode("utf-8")).hexdigest()
    return f"BP22-SHA256:{digest}"


def make_source_version_reader(
    scene_lookup: Callable[[str], Scene | None],
) -> Callable[[str], str | None]:
    """Adapt the BP22 scene owner lookup to BP16's source-version reader."""
    if not callable(scene_lookup):
        raise SceneError("scene_lookup must be callable")
    return lambda source_ref: source_version_for_ref(
        source_ref, scene_lookup=scene_lookup)


def _event(scene: Scene, *, event_id: str, kind: str, actor_ref: str,
           tick: int, detail: str) -> tuple[SceneEvent, ...]:
    event_id = _required(event_id, "event_id")
    tick = _tick(tick, scene.created_tick)
    if scene.events and tick < scene.events[-1].tick:
        raise SceneError("scene event ticks must be monotonic")
    if any(e.event_id == event_id for e in scene.events):
        raise SceneError("event IDs must be unique")
    return scene.events + (SceneEvent(event_id, kind, _actor(actor_ref), tick,
                                      _required(detail, "detail")),)


def create_scene(*, scene_id: str, scene_type: str, location_ref: str,
                 authority_ref: str, purpose: str, actor_ref: str, tick: int,
                 event_id: str, case_refs: tuple[str, ...] = (),
                 incident_refs: tuple[str, ...] = ()) -> Scene:
    actor = _actor(actor_ref)
    tick = _tick(tick)
    cases = tuple(_required(x, "case_ref") for x in case_refs)
    incidents = tuple(_required(x, "incident_ref") for x in incident_refs)
    if len(set(cases)) != len(cases) or len(set(incidents)) != len(incidents):
        raise SceneError("case and incident references must be unique")
    scene = Scene(
        scene_id=_required(scene_id, "scene_id"),
        scene_type=_required(scene_type, "scene_type"),
        location_ref=_required(location_ref, "location_ref"),
        case_refs=cases, incident_refs=incidents,
        authority_ref=_required(authority_ref, "authority_ref"),
        purpose=_required(purpose, "purpose"), status="PROPOSED",
        created_tick=tick, access_log=(), search_areas=(), notes=(),
        boundaries=(), hazards=(), search_activities=(), recovery_links=(),
        recovery_refs=(), events=(),
    )
    return replace(scene, events=_event(scene, event_id=event_id,
        kind="SCENE_CREATED", actor_ref=actor, tick=tick, detail="Scene proposed"))


def set_scene_state(scene: Scene, *, state: str, actor_ref: str,
                    tick: int, event_id: str, reason: str) -> Scene:
    allowed = {
        "PROPOSED": {"DESIGNATED", "CANCELLED"},
        "DESIGNATED": {"ASSESSED", "CANCELLED"},
        "ASSESSED": {"CONTROLLED", "SUSPENDED", "CANCELLED"},
        "CONTROLLED": {"EXAMINATION", "SUSPENDED", "RELEASED"},
        "EXAMINATION": {"SUSPENDED", "RELEASED"},
        "SUSPENDED": {"CONTROLLED", "EXAMINATION", "RELEASED"},
        "RELEASED": {"REOPENED", "CLOSED"},
        "REOPENED": {"ASSESSED", "CONTROLLED", "EXAMINATION", "RELEASED"},
        "CLOSED": set(), "CANCELLED": set(),
    }
    if state not in allowed.get(scene.status, set()):
        raise SceneError(f"invalid scene transition: {scene.status} -> {state}")
    events = _event(scene, event_id=event_id, kind="SCENE_" + state,
                    actor_ref=actor_ref, tick=tick, detail=reason)
    return replace(scene, status=state, events=events)


def record_access(scene: Scene, *, access_id: str, person_ref: str,
                  role: str, action: str, purpose: str, zone_ref: str,
                  actor_ref: str, tick: int, event_id: str,
                  uncertainty: str = "NONE_REPORTED") -> Scene:
    if scene.status not in {"CONTROLLED", "EXAMINATION", "SUSPENDED", "REOPENED"}:
        raise SceneError("scene access log is closed")
    if action not in {"ENTER", "EXIT", "DISCOVERED_LATER"}:
        raise SceneError("unknown access action")
    aid = _required(access_id, "access_id")
    if any(a.access_id == aid for a in scene.access_log):
        raise SceneError("access IDs must be unique")
    access = SceneAccess(aid, _required(person_ref, "person_ref"),
        _required(role, "role"), action, _required(purpose, "purpose"),
        _required(zone_ref, "zone_ref"), _tick(tick, scene.created_tick),
        _required(uncertainty, "uncertainty"))
    events = _event(scene, event_id=event_id, kind="ACCESS_" + action,
                    actor_ref=actor_ref, tick=tick, detail=aid)
    return replace(scene, access_log=scene.access_log + (access,), events=events)


def add_search_area(scene: Scene, *, area_id: str, description: str,
                    actor_ref: str, tick: int, event_id: str,
                    limitations: str = "Not yet assessed") -> Scene:
    if scene.status not in {"CONTROLLED", "EXAMINATION", "REOPENED"}:
        raise SceneError("scene must be controlled before areas are planned")
    aid = _required(area_id, "area_id")
    if any(a.area_id == aid for a in scene.search_areas):
        raise SceneError("search area IDs must be unique")
    area = SearchArea(aid, _required(description, "description"), "PLANNED",
                      _required(limitations, "limitations"))
    events = _event(scene, event_id=event_id, kind="SEARCH_AREA_ADDED",
                    actor_ref=actor_ref, tick=tick, detail=aid)
    return replace(scene, search_areas=scene.search_areas + (area,), events=events)


def update_search_area(scene: Scene, *, area_id: str, state: str,
                       limitations: str, actor_ref: str, tick: int,
                       event_id: str, reason: str) -> Scene:
    if state not in AREA_STATES - {"PLANNED"}:
        raise SceneError("invalid search area state")
    found = next((a for a in scene.search_areas if a.area_id == area_id), None)
    if found is None:
        raise SceneError("search area not found")
    allowed = {"PLANNED": AREA_STATES - {"PLANNED"},
               "IN_PROGRESS": {"COMPLETED", "PARTIAL", "INACCESSIBLE", "DEFERRED"},
               "DEFERRED": {"PLANNED", "IN_PROGRESS"},
               "PARTIAL": {"IN_PROGRESS", "COMPLETED", "DEFERRED"},
               "INACCESSIBLE": {"PLANNED", "DEFERRED"},
               "COMPLETED": set()}
    if state not in allowed[found.status]:
        raise SceneError("invalid search-area transition")
    changed = replace(found, status=state, limitations=_required(limitations, "limitations"))
    events = _event(scene, event_id=event_id, kind="SEARCH_AREA_" + state,
                    actor_ref=actor_ref, tick=tick, detail=reason)
    areas = tuple(changed if a.area_id == area_id else a for a in scene.search_areas)
    return replace(scene, search_areas=areas, events=events)


def add_scene_note(scene: Scene, *, note_id: str, description: str,
                   actor_ref: str, tick: int, event_id: str,
                   certainty: str, limitation: str,
                   source_ref: str | None = None) -> Scene:
    if scene.status in {"CLOSED", "CANCELLED"}:
        raise SceneError("closed scene cannot receive new notes")
    nid = _required(note_id, "note_id")
    if any(n.note_id == nid for n in scene.notes):
        raise SceneError("note IDs must be unique")
    actor = _actor(actor_ref)
    note = SceneNote(nid, _required(description, "description"),
        _required(source_ref, "source_ref") if source_ref is not None else None,
        _required(certainty, "certainty"), _required(limitation, "limitation"),
        _tick(tick, scene.created_tick), actor)
    events = _event(scene, event_id=event_id, kind="SCENE_NOTE_ADDED",
                    actor_ref=actor, tick=tick, detail=nid)
    return replace(scene, notes=scene.notes + (note,), events=events)


def add_scene_boundary(
    scene: Scene, *, boundary_id: str, description: str,
    access_point_refs: tuple[str, ...], confidence: str, limitation: str,
    actor_ref: str, tick: int, event_id: str,
) -> Scene:
    if scene.status not in {"DESIGNATED", "ASSESSED", "CONTROLLED", "EXAMINATION", "REOPENED"}:
        raise SceneError("scene must be designated before boundaries are recorded")
    bid = _required(boundary_id, "boundary_id")
    if any(item.boundary_id == bid for item in scene.boundaries):
        raise SceneError("boundary IDs must be unique")
    refs = tuple(_required(ref, "access_point_ref") for ref in access_point_refs)
    if len(refs) != len(set(refs)):
        raise SceneError("boundary access-point references must be unique")
    if confidence not in {"CONFIRMED", "ESTIMATED", "UNCERTAIN", "UNKNOWN"}:
        raise SceneError("boundary confidence is invalid")
    boundary = SceneBoundary(
        bid, _required(description, "description"), refs, confidence,
        _required(limitation, "limitation"), "ACTIVE",
    )
    events = _event(scene, event_id=event_id, kind="SCENE_BOUNDARY_ADDED",
                    actor_ref=actor_ref, tick=tick, detail=bid)
    return replace(scene, boundaries=scene.boundaries + (boundary,), events=events)


def update_scene_boundary(
    scene: Scene, *, boundary_id: str, status: str, confidence: str,
    limitation: str, actor_ref: str, tick: int, event_id: str, reason: str,
) -> Scene:
    if status not in {"REVISED", "RELEASED"}:
        raise SceneError("boundary status must be REVISED or RELEASED")
    found = next((item for item in scene.boundaries if item.boundary_id == boundary_id), None)
    if found is None or found.status == "RELEASED":
        raise SceneError("active scene boundary not found")
    if confidence not in {"CONFIRMED", "ESTIMATED", "UNCERTAIN", "UNKNOWN"}:
        raise SceneError("boundary confidence is invalid")
    changed = replace(found, status=status, confidence=confidence,
                      limitation=_required(limitation, "limitation"))
    events = _event(scene, event_id=event_id, kind="SCENE_BOUNDARY_" + status,
                    actor_ref=actor_ref, tick=tick, detail=reason)
    return replace(
        scene,
        boundaries=tuple(changed if item.boundary_id == boundary_id else item
                          for item in scene.boundaries),
        events=events,
    )


def record_scene_hazard(
    scene: Scene, *, hazard_id: str, category: str, description: str,
    severity: str, controls: str, escalation_ref: str | None,
    limitations: str, actor_ref: str, tick: int, event_id: str,
) -> Scene:
    if scene.status in {"CLOSED", "CANCELLED"}:
        raise SceneError("closed scene cannot receive new hazards")
    hid = _required(hazard_id, "hazard_id")
    if any(item.hazard_id == hid for item in scene.hazards):
        raise SceneError("hazard IDs must be unique")
    if severity not in {"LOW", "MODERATE", "HIGH", "CRITICAL", "UNKNOWN"}:
        raise SceneError("hazard severity is invalid")
    actor = _actor(actor_ref)
    hazard = SceneHazard(
        hid, _required(category, "category"), _required(description, "description"),
        severity, "OPEN", _required(controls, "controls"),
        _required(escalation_ref, "escalation_ref") if escalation_ref else None,
        _required(limitations, "limitations"), _tick(tick, scene.created_tick), actor,
    )
    events = _event(scene, event_id=event_id, kind="SCENE_HAZARD_RECORDED",
                    actor_ref=actor, tick=tick, detail=hid)
    return replace(scene, hazards=scene.hazards + (hazard,), events=events)


def update_scene_hazard(
    scene: Scene, *, hazard_id: str, status: str, controls: str,
    limitations: str, actor_ref: str, tick: int, event_id: str, reason: str,
) -> Scene:
    if status not in {"CONTROLLED", "ESCALATED", "CLOSED"}:
        raise SceneError("hazard status is invalid")
    found = next((item for item in scene.hazards if item.hazard_id == hazard_id), None)
    if found is None or found.status == "CLOSED":
        raise SceneError("open scene hazard not found")
    changed = replace(found, status=status,
                      controls=_required(controls, "controls"),
                      limitations=_required(limitations, "limitations"))
    events = _event(scene, event_id=event_id, kind="SCENE_HAZARD_" + status,
                    actor_ref=actor_ref, tick=tick, detail=reason)
    return replace(
        scene,
        hazards=tuple(changed if item.hazard_id == hazard_id else item
                      for item in scene.hazards),
        events=events,
    )


def record_search_activity(
    scene: Scene, *, activity_id: str, area_id: str, method: str,
    person_refs: tuple[str, ...], observations: str, limitations: str,
    actor_ref: str, tick: int, event_id: str,
) -> Scene:
    if scene.status not in {"CONTROLLED", "EXAMINATION", "REOPENED"}:
        raise SceneError("scene must be controlled before search activity is recorded")
    area = next((item for item in scene.search_areas if item.area_id == area_id), None)
    if area is None or area.status in {"COMPLETED", "INACCESSIBLE"}:
        raise SceneError("search activity requires an available search area")
    refs = tuple(_required(ref, "person_ref") for ref in person_refs)
    if not refs or len(refs) != len(set(refs)):
        raise SceneError("search activity requires unique participating person references")
    actor = _actor(actor_ref)
    activity = SearchActivity(
        _required(activity_id, "activity_id"), area_id,
        _required(method, "method"), refs,
        _required(observations, "observations"),
        _required(limitations, "limitations"),
        _tick(tick, scene.created_tick), actor,
    )
    if any(item.activity_id == activity.activity_id for item in scene.search_activities):
        raise SceneError("search activity IDs must be unique")
    events = _event(scene, event_id=event_id, kind="SCENE_SEARCH_ACTIVITY_RECORDED",
                    actor_ref=actor, tick=tick, detail=activity.activity_id)
    return replace(
        scene, search_activities=scene.search_activities + (activity,), events=events,
    )


def record_scene_handover(
    scene: Scene, *, to_actor_ref: str, scope: str, reason: str,
    actor_ref: str, tick: int, event_id: str,
) -> Scene:
    recipient = _actor(to_actor_ref)
    actor = _actor(actor_ref)
    if recipient == actor:
        raise SceneError("scene handover must identify a different receiving actor")
    detail = f"to={recipient}; scope={_required(scope, 'scope')}; reason={_required(reason, 'reason')}"
    events = _event(scene, event_id=event_id, kind="SCENE_HANDED_OVER",
                    actor_ref=actor, tick=tick, detail=detail)
    return replace(scene, events=events)


def link_recovery_request(scene: Scene, *, recovery_ref: str, actor_ref: str,
                          tick: int, event_id: str, reason: str,
                          source_ref: str | None = None,
                          collector_ref: str | None = None,
                          context: str | None = None,
                          limitations: str = "Recovery context not provided") -> Scene:
    """Link BP23 recovery with available source, collector and handover context."""
    ref = _required(recovery_ref, "recovery_ref")
    if ref in scene.recovery_refs:
        raise SceneError("recovery reference already linked")
    actor = _actor(actor_ref)
    link = SceneRecoveryLink(
        recovery_ref=ref,
        source_ref=_required(source_ref, "source_ref") if source_ref is not None else None,
        collector_ref=_required(collector_ref, "collector_ref") if collector_ref is not None else None,
        context=_required(context, "context") if context is not None else _required(reason, "reason"),
        limitations=_required(limitations, "limitations"),
        tick=_tick(tick, scene.created_tick), actor_ref=actor,
    )
    events = _event(scene, event_id=event_id, kind="RECOVERY_REQUEST_LINKED",
                    actor_ref=actor, tick=tick, detail=f"{ref}: {reason}")
    return replace(
        scene, recovery_refs=scene.recovery_refs + (ref,),
        recovery_links=scene.recovery_links + (link,), events=events,
    )



class BP22AccessError(PermissionError):
    """Scene disclosure was denied or could not be safely represented."""


def prepare_scene_output(policy, *, actor_ref: str, scene: Scene,
                         action: str, purpose: str,
                         fields: tuple[str, ...]) -> dict:
    """Return an explicitly authorised scene projection through BP42."""
    from dataclasses import asdict
    from runtime.bp42_game_access import (
        GameAccessError, GameAccessPolicy, GameActor, GameActorKind,
    )
    if not isinstance(policy, GameAccessPolicy):
        raise BP22AccessError("an authoritative BP42 policy is required")
    if not isinstance(scene, Scene):
        raise BP22AccessError("a canonical scene record is required")
    if action not in {"read", "export"}:
        raise BP22AccessError("unsupported scene output action")
    if not isinstance(purpose, str) or not purpose.strip():
        raise BP22AccessError("a declared scene access purpose is required")
    if not isinstance(fields, tuple) or not fields or len(set(fields)) != len(fields):
        raise BP22AccessError("an explicit unique field projection is required")
    if actor_ref == "player":
        actor = GameActor("player:primary", GameActorKind.PLAYER)
    elif isinstance(actor_ref, str) and actor_ref.startswith("npc-director:"):
        actor = GameActor(actor_ref, GameActorKind.NPC_DIRECTOR)
    else:
        raise BP22AccessError("actor must be the player or NPC Director")
    try:
        policy.require(actor, action=action,
                       resource=f"scene:{scene.scene_id}", purpose=purpose)
        sources = ((scene.location_ref, scene.authority_ref)
                   + tuple(scene.case_refs) + tuple(scene.incident_refs)
                   + tuple(scene.recovery_refs))
        if sources:
            policy.require_sources(
                actor, sources, action="read", purpose=f"{purpose}:source",
            )
        record = asdict(scene)
        if any(name not in record for name in fields):
            raise BP22AccessError("requested scene field is not part of the scene")
        return policy.filter_fields(
            actor, {name: record[name] for name in fields},
            action="read_field", resource=f"scene:{scene.scene_id}",
            purpose=purpose,
        )
    except GameAccessError as exc:
        raise BP22AccessError("BP42 denied scene disclosure") from exc
