"""BP16-to-BP17..BP27 specialist dispatch adapters for Saltwater.

This bridge creates source-owned records by calling the existing domain APIs.
It never copies specialist source content into BP16. The owning BP17..BP27
runtime remains authoritative for each returned object. Dispatch is explicit,
player/NPC-Director attributed, tick-gated and idempotent within the supplied
immutable bridge registry. No hidden truth or real-world external actions.
"""
from __future__ import annotations

from dataclasses import dataclass, replace
import hashlib
import json
from typing import Any, Mapping

from runtime import (
    bp17_victims_witnesses as bp17,
    bp18_suspects_offenders as bp18,
    bp19_interviews as bp19,
    bp20_surveillance as bp20,
    bp21_intelligence as bp21,
    bp22_crime_scenes as bp22,
    bp23_evidence_management as bp23,
    bp24_forensic_examination as bp24,
    bp25_arrests_warrants as bp25,
    bp26_custody_detention as bp26,
    bp27_legal_processes as bp27,
    bp28_courts_outcomes as bp28,
)
from runtime.bp16_investigation import (
    Investigation, InvestigationError, record_specialist_dispatch,
)
from runtime.bp30_governance import AuthorityRegister, require_governance_authority
from runtime.bp42_game_access import GameAccessPolicy
from runtime.bp16_access import require_investigation_access, require_source_read

class SpecialistDispatchError(ValueError):
    """A specialist request cannot be safely routed to its owner."""

@dataclass(frozen=True, slots=True)
class SpecialistDispatch:
    request_id: str
    owner_division: str
    record_ref: str
    payload_digest: str
    dispatched_by: str
    dispatched_tick: int
    source_record: Any

@dataclass(frozen=True, slots=True)
class SpecialistRegistry:
    """Runtime index of source-owned records; never a duplicate source store."""
    dispatches: tuple[SpecialistDispatch, ...] = ()

def _need(payload: Mapping[str, Any], key: str) -> Any:
    value = payload.get(key)
    if value is None or value == "" or value == ():
        raise SpecialistDispatchError(f"specialist payload requires {key}")
    return value

def _text(payload: Mapping[str, Any], key: str) -> str:
    value = _need(payload, key)
    if not isinstance(value, str) or not value.strip():
        raise SpecialistDispatchError(f"{key} must be non-empty text")
    return value.strip()

def _refs(payload: Mapping[str, Any], key: str) -> tuple[str, ...]:
    value = _need(payload, key)
    if not isinstance(value, (tuple, list)) or not value or any(not isinstance(x, str) or not x.strip() for x in value):
        raise SpecialistDispatchError(f"{key} must contain non-empty references")
    return tuple(value)

def _optional_refs(payload: Mapping[str, Any], key: str) -> tuple[str, ...]:
    value = payload.get(key, ())
    if value is None:
        return ()
    if not isinstance(value, (tuple, list)) or any(
        not isinstance(x, str) or not x.strip() for x in value
    ):
        raise SpecialistDispatchError(f"{key} must contain valid references")
    return tuple(value)

def _positive_version(payload: Mapping[str, Any], key: str = "source_version") -> int:
    value = payload.get(key, 1)
    if type(value) is not int or value < 1:
        raise SpecialistDispatchError(f"{key} must be a positive integer")
    return value

def _digest(payload: Mapping[str, Any]) -> str:
    try:
        raw = json.dumps(dict(payload), sort_keys=True, separators=(",", ":"), allow_nan=False)
    except (TypeError, ValueError) as exc:
        raise SpecialistDispatchError("specialist payload must be finite JSON data") from exc
    if len(raw.encode("utf-8")) > 32768:
        raise SpecialistDispatchError("specialist dispatch payload exceeds 32 KiB")
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()

def _record_ref(owner: str, payload: Mapping[str, Any]) -> str:
    keys = {
        "BP17": "participant_id", "BP18": "role_id", "BP19": "interview_id",
        "BP20": "operation_id", "BP21": "item_id", "BP22": "scene_id",
        "BP23": "exhibit_id", "BP24": "examination_id",
        "BP25": {"warrant": "warrant_id", "search": "search_id", "arrest": "arrest_id"},
        "BP26": "custody_id", "BP27": "referral_id",
    }
    key = keys[owner]
    if isinstance(key, dict):
        action = _text(payload, "action").lower()
        if action not in key:
            raise SpecialistDispatchError("BP25 action must be warrant, search or arrest")
        key = key[action]
    return _text(payload, key)

def _create_source_record(owner: str, payload: Mapping[str, Any], *,
                          investigation: Investigation, actor_ref: str,
                          tick: int, event_id: str, authority_ref: str) -> Any:
    common = {"actor_ref": actor_ref, "tick": tick}
    if owner == "BP17":
        return bp17.create_participant(participant_id=_text(payload, "participant_id"),
            person_ref=_text(payload, "person_ref"), case_id=investigation.case_id,
            role=_text(payload, "role"), source_ref=_text(payload, "source_ref"),
            source_version=_positive_version(payload), **common)
    if owner == "BP18":
        return bp18.create_role(role_id=_text(payload, "role_id"),
            person_ref=_text(payload, "person_ref"), case_id=investigation.case_id,
            role=_text(payload, "role"), basis=_text(payload, "basis"),
            source_refs=_refs(payload, "source_refs"), actor=actor_ref, tick=tick, event_id=event_id)
    if owner == "BP19":
        return bp19.create_interview(interview_id=_text(payload, "interview_id"),
            case_id=investigation.case_id, participants=_refs(payload, "participants"),
            purpose=_text(payload, "purpose"), actor=actor_ref, tick=tick, event_id=event_id)
    if owner == "BP20":
        return bp20.create_operation(operation_id=_text(payload, "operation_id"),
            case_id=investigation.case_id, investigation_id=investigation.investigation_id,
            purpose=_text(payload, "purpose"), authority_ref=authority_ref,
            scope=_text(payload, "scope"), actor_ref=actor_ref, tick=tick, event_id=event_id)
    if owner == "BP21":
        return bp21.receive_item(item_id=_text(payload, "item_id"),
            source_ref=_text(payload, "source_ref"), source_type=_text(payload, "source_type"),
            information=_text(payload, "information"), actor_ref=actor_ref, tick=tick,
            event_id=event_id, handling=payload.get("handling", "INTERNAL"),
            origin_ref=payload.get("origin_ref"))
    if owner == "BP22":
        return bp22.create_scene(scene_id=_text(payload, "scene_id"),
            scene_type=_text(payload, "scene_type"), location_ref=_text(payload, "location_ref"),
            authority_ref=authority_ref, purpose=_text(payload, "purpose"),
            actor_ref=actor_ref, tick=tick, event_id=event_id,
            case_refs=(investigation.case_id,))
    if owner == "BP23":
        return bp23.register_exhibit(exhibit_id=_text(payload, "exhibit_id"),
            description=_text(payload, "description"), category=_text(payload, "category"),
            source_refs=_refs(payload, "source_refs"), actor_ref=actor_ref,
            tick=tick, event_id=event_id, scene_refs=tuple(payload.get("scene_refs", ())),
            case_refs=(investigation.case_id,), provisional=bool(payload.get("provisional", False)),
            unresolved_gaps=tuple(payload.get("unresolved_gaps", ())))
    if owner == "BP24":
        return bp24.request_examination(examination_id=_text(payload, "examination_id"),
            case_ref=investigation.case_id, exhibit_refs=_refs(payload, "exhibit_refs"),
            purpose=_text(payload, "purpose"), question=_text(payload, "question"),
            discipline=_text(payload, "discipline"), method_ref=_text(payload, "method_ref"),
            authority_ref=authority_ref, actor_ref=actor_ref, tick=tick, event_id=event_id,
            submission_refs=_optional_refs(payload, "submission_refs"),
            exhibit_version_refs=_optional_refs(payload, "exhibit_version_refs"),
            condition_refs=_optional_refs(payload, "condition_refs"))
    if owner == "BP25":
        action = _text(payload, "action").lower()
        if action == "warrant":
            return bp25.create_warrant(warrant_id=_text(payload, "warrant_id"),
                case_ref=investigation.case_id, target_ref=_text(payload, "target_ref"),
                target_kind=_text(payload, "target_kind"), scope=_refs(payload, "scope"),
                authority_ref=authority_ref, expiry_ref=_text(payload, "expiry_ref"),
                actor_ref=actor_ref, tick=tick, event_id=event_id)
        if action == "search":
            return bp25.create_search(search_id=_text(payload, "search_id"),
                case_ref=investigation.case_id, target_ref=_text(payload, "target_ref"),
                target_kind=_text(payload, "target_kind"), authority_ref=authority_ref,
                scope=_refs(payload, "scope"), actor_ref=actor_ref, tick=tick, event_id=event_id)
        if action == "arrest":
            return bp25.consider_arrest(arrest_id=_text(payload, "arrest_id"),
                case_ref=investigation.case_id, person_ref=_text(payload, "person_ref"),
                grounds_refs=_refs(payload, "grounds_refs"), authority_ref=authority_ref,
                purpose=_text(payload, "purpose"), actor_ref=actor_ref, tick=tick, event_id=event_id)
        raise SpecialistDispatchError("BP25 action must be warrant, search or arrest")
    if owner == "BP26":
        if _text(payload, "arrest_status") != "COMPLETED":
            raise SpecialistDispatchError("BP26 intake requires completed BP25 arrest handover")
        return bp26.receive_handover(custody_id=_text(payload, "custody_id"),
            case_ref=investigation.case_id, arrest_ref=_text(payload, "arrest_ref"),
            person_ref=_text(payload, "person_ref"), facility_ref=_text(payload, "facility_ref"),
            cell_ref=_text(payload, "cell_ref"), receiving_npc_ref=_text(payload, "receiving_npc_ref"),
            arrest_status="COMPLETED", actor_ref=actor_ref, tick=tick, event_id=event_id)
    if owner == "BP27":
        return bp27.create_referral(referral_id=_text(payload, "referral_id"),
            case_ref=investigation.case_id, person_ref=_text(payload, "person_ref"),
            offence_ref=_text(payload, "offence_ref"), source_refs=_refs(payload, "source_refs"),
            actor_ref=actor_ref, tick=tick, event_id=event_id, reason=_text(payload, "reason"))
    raise SpecialistDispatchError("specialist owner must be BP17 through BP27")

def dispatch_specialist_request(investigation: Investigation, registry: SpecialistRegistry, *,
                                request_id: str, payload: Mapping[str, Any],
                                actor_ref: str, tick: int, event_id: str,
                                access_policy: GameAccessPolicy,
                                authority_register: AuthorityRegister | None = None,
                                authority_resolver: Any | None = None
                                ) -> tuple[Investigation, SpecialistRegistry, SpecialistDispatch]:
    """Create a real BP17..BP27 owner record and link its stable ref into BP16."""
    if not isinstance(investigation, Investigation) or not isinstance(registry, SpecialistRegistry):
        raise SpecialistDispatchError("investigation and specialist registry are required")
    if not isinstance(payload, Mapping):
        raise SpecialistDispatchError("payload must be a mapping")
    try:
        require_investigation_access(access_policy, actor_ref=actor_ref,
            action="dispatch_specialist", investigation_id=investigation.investigation_id,
            purpose="specialist_request")
    except PermissionError as exc:
        raise SpecialistDispatchError("BP42 denied specialist dispatch") from exc
    item = next((x for x in investigation.items if x.record_id == request_id
                 and x.kind == "SPECIALIST_REQUEST"), None)
    if item is None:
        raise SpecialistDispatchError("specialist request not found")
    attrs = dict(item.attributes)
    owner = attrs.get("owner_division")
    if owner not in {f"BP{x}" for x in range(17, 28)}:
        raise SpecialistDispatchError("request has no valid specialist owner")
    authority = attrs.get("authority_ref")
    if not isinstance(authority, str) or not authority.strip():
        raise SpecialistDispatchError("request authority reference is required")
    if (authority_register is None) == (authority_resolver is None):
        raise SpecialistDispatchError("exactly one BP30 authority register or durable resolver is required")
    try:
        if authority_resolver is not None:
            checker = getattr(authority_resolver, "require_authority", None)
            if not callable(checker):
                raise SpecialistDispatchError("durable BP30 resolver is invalid")
            checker(authority_ref=authority, actor_ref=actor_ref,
                action="specialist_dispatch",
                scope_ref=f"investigation:{investigation.investigation_id}",
                tick=tick, scope_kind="investigation")
        else:
            require_governance_authority(authority_register,
                authority_ref=authority, holder_ref=actor_ref,
                action="specialist_dispatch",
                scope_ref=f"investigation:{investigation.investigation_id}", tick=tick)
    except (PermissionError, ValueError) as exc:
        raise SpecialistDispatchError("BP30 denied specialist dispatch authority") from exc
    digest = _digest(payload)
    prior = next((x for x in registry.dispatches if x.request_id == request_id), None)
    if prior:
        if prior.payload_digest != digest or prior.owner_division != owner:
            raise SpecialistDispatchError("dispatch idempotency conflict")
        return investigation, registry, prior
    if item.status != "SUBMITTED":
        raise SpecialistDispatchError("request must be submitted and awaiting dispatch")
    if type(tick) is not int or tick < investigation.events[-1].tick:
        raise SpecialistDispatchError("dispatch tick must not precede investigation chronology")
    source_payload = payload
    if owner == "BP26":
        arrest_ref = _text(payload, "arrest_ref")
        arrest_dispatch = next((x for x in registry.dispatches
            if x.owner_division == "BP25" and x.record_ref == arrest_ref
            and getattr(x.source_record, "status", None) == "COMPLETED"), None)
        if arrest_dispatch is None:
            raise SpecialistDispatchError("BP26 intake requires an actual BP25 arrest record with COMPLETED execution outcome")
        source_payload = {**dict(payload), "arrest_status":"COMPLETED"}
    record = _create_source_record(owner, source_payload, investigation=investigation,
        actor_ref=actor_ref, tick=tick, event_id=event_id, authority_ref=authority)
    ref = _record_ref(owner, payload)
    updated = record_specialist_dispatch(investigation, request_id=request_id,
        dispatch_ref=f"{owner}:{ref}", actor_ref=actor_ref, tick=tick,
        reason=f"Dispatched to {owner} owner workflow", event_id=f"{event_id}:BP16")
    result = SpecialistDispatch(request_id, owner, ref, digest, actor_ref, tick, record)
    return updated, SpecialistRegistry(registry.dispatches + (result,)), result


def progress_bp19_interview(investigation: Investigation, registry: SpecialistRegistry, *,
                            request_id: str, actor_ref: str, tick: int,
                            access_policy: GameAccessPolicy, operation: str,
                            state: str | None = None, event_id: str | None = None,
                            detail: str = "", turn_id: str | None = None,
                            speaker_ref: str | None = None, kind: str | None = None,
                            content: str | None = None, source_ref: str | None = None
                            ) -> tuple[SpecialistRegistry, Any]:
    """Advance the actual BP19 owner record through its lifecycle/turn API."""
    if not isinstance(investigation, Investigation) or not isinstance(registry, SpecialistRegistry):
        raise SpecialistDispatchError("investigation and specialist registry are required")
    try:
        require_investigation_access(access_policy, actor_ref=actor_ref,
            action="dispatch_specialist", investigation_id=investigation.investigation_id,
            purpose="specialist_request")
    except PermissionError as exc:
        raise SpecialistDispatchError("BP42 denied specialist progression") from exc
    dispatch = next((x for x in registry.dispatches
        if x.request_id == request_id and x.owner_division == "BP19"), None)
    if dispatch is None or dispatch.source_record.__class__.__name__ != "Interview":
        raise SpecialistDispatchError("a dispatched BP19 interview record is required")
    try:
        if operation == "STATE":
            if not isinstance(state, str) or not isinstance(event_id, str):
                raise SpecialistDispatchError("state progression requires state and event ID")
            changed = bp19.change_state(dispatch.source_record, state=state,
                actor=actor_ref, tick=tick, event_id=event_id, detail=detail)
        elif operation == "TURN":
            if not all(isinstance(x, str) and x.strip()
                       for x in (turn_id, speaker_ref, kind, content)):
                raise SpecialistDispatchError("interview turn requires ID, speaker, kind and content")
            changed = bp19.add_turn(dispatch.source_record, turn_id=turn_id,
                speaker_ref=speaker_ref, kind=kind, content=content,
                tick=tick, source_ref=source_ref)
        else:
            raise SpecialistDispatchError("BP19 operation must be STATE or TURN")
    except SpecialistDispatchError:
        raise
    except Exception as exc:
        raise SpecialistDispatchError("BP19 rejected interview progression") from exc
    updated = replace(dispatch, source_record=changed)
    return SpecialistRegistry(tuple(updated if x.request_id == request_id else x
        for x in registry.dispatches)), changed


def progress_bp20_surveillance(investigation: Investigation, registry: SpecialistRegistry, *,
                                request_id: str, actor_ref: str, tick: int,
                                access_policy: GameAccessPolicy, operation: str,
                                event_id: str, reason: str = "",
                                state: str | None = None,
                                source_id: str | None = None,
                                source_type: str | None = None,
                                description: str | None = None,
                                location_ref: str | None = None,
                                limitations: str | None = None,
                                observation_id: str | None = None,
                                observer_ref: str | None = None,
                                certainty: str | None = None
                                ) -> tuple[SpecialistRegistry, Any]:
    """Progress BP20's source-owned operation without copying observations into BP16."""
    if not isinstance(investigation, Investigation) or not isinstance(registry, SpecialistRegistry):
        raise SpecialistDispatchError("investigation and specialist registry are required")
    try:
        require_investigation_access(access_policy, actor_ref=actor_ref,
            action="dispatch_specialist", investigation_id=investigation.investigation_id,
            purpose="specialist_request")
    except PermissionError as exc:
        raise SpecialistDispatchError("BP42 denied surveillance progression") from exc
    dispatch = next((x for x in registry.dispatches
        if x.request_id == request_id and x.owner_division == "BP20"), None)
    if dispatch is None or dispatch.source_record.__class__.__name__ != "SurveillanceOperation":
        raise SpecialistDispatchError("a dispatched BP20 surveillance operation is required")
    try:
        record = dispatch.source_record
        if operation == "STATE":
            if not isinstance(state, str):
                raise SpecialistDispatchError("surveillance state is required")
            changed = bp20.set_operation_state(record, state=state,
                actor_ref=actor_ref, tick=tick, event_id=event_id, reason=reason or state)
        elif operation == "SOURCE":
            if not all(isinstance(x, str) and x.strip() for x in
                       (source_id, source_type, description, location_ref, limitations)):
                raise SpecialistDispatchError("source registration requires type, description, location and limitations")
            changed = bp20.register_source(record, source_id=source_id,
                source_type=source_type, description=description,
                location_ref=location_ref, limitations=limitations,
                actor_ref=actor_ref, tick=tick, event_id=event_id)
        elif operation == "OBSERVATION":
            if not all(isinstance(x, str) and x.strip() for x in
                       (observation_id, source_id, observer_ref, description, certainty, limitations)):
                raise SpecialistDispatchError("observation requires source, observer, description, certainty and limitation")
            changed = bp20.record_observation(record, observation_id=observation_id,
                source_id=source_id, observer_ref=observer_ref, tick=tick,
                description=description, certainty=certainty,
                limitation=limitations, event_id=event_id)
        else:
            raise SpecialistDispatchError("BP20 operation must be STATE, SOURCE or OBSERVATION")
    except SpecialistDispatchError:
        raise
    except Exception as exc:
        raise SpecialistDispatchError("BP20 rejected surveillance progression") from exc
    updated = replace(dispatch, source_record=changed)
    return SpecialistRegistry(tuple(updated if x.request_id == request_id else x
        for x in registry.dispatches)), changed


def assess_bp20_surveillance_coverage(investigation: Investigation, registry: SpecialistRegistry, *,
                                           request_id: str, actor_ref: str,
                                           access_policy: GameAccessPolicy):
    """Read BP20's bounded coverage statement through BP42; never infer absence."""
    if not isinstance(investigation, Investigation) or not isinstance(registry, SpecialistRegistry):
        raise SpecialistDispatchError("investigation and specialist registry are required")
    try:
        require_investigation_access(access_policy, actor_ref=actor_ref,
            action="read", investigation_id=investigation.investigation_id,
            purpose="view_investigation")
    except PermissionError as exc:
        raise SpecialistDispatchError("BP42 denied surveillance coverage read") from exc
    dispatch = next((x for x in registry.dispatches
        if x.request_id == request_id and x.owner_division == "BP20"), None)
    if dispatch is None or dispatch.source_record.__class__.__name__ != "SurveillanceOperation":
        raise SpecialistDispatchError("a BP20 surveillance operation is required")
    try:
        require_source_read(access_policy, actor_ref=actor_ref,
            source_ref=dispatch.record_ref, purpose="specialist_owner_record_read")
    except PermissionError as exc:
        raise SpecialistDispatchError("BP42 denied surveillance owner-record read") from exc
    return bp20.assess_coverage(dispatch.source_record)


def progress_bp21_intelligence(investigation: Investigation, registry: SpecialistRegistry, *,
                              request_id: str, actor_ref: str, tick: int,
                              access_policy: GameAccessPolicy, operation: str,
                              event_id: str, reason: str = "",
                              evaluation_id: str | None = None,
                              dimension: str | None = None, grade: str | None = None,
                              framework: str | None = None, caveat: str | None = None,
                              source_ref: str | None = None
                              ) -> tuple[SpecialistRegistry, Any]:
    """Evaluate/link/withdraw a BP21-owned intelligence item through its owner API."""
    if not isinstance(investigation, Investigation) or not isinstance(registry, SpecialistRegistry):
        raise SpecialistDispatchError("investigation and specialist registry are required")
    try:
        require_investigation_access(access_policy, actor_ref=actor_ref,
            action="dispatch_specialist", investigation_id=investigation.investigation_id,
            purpose="specialist_request")
    except PermissionError as exc:
        raise SpecialistDispatchError("BP42 denied intelligence progression") from exc
    dispatch = next((x for x in registry.dispatches
        if x.request_id == request_id and x.owner_division == "BP21"), None)
    if dispatch is None or dispatch.source_record.__class__.__name__ != "IntelligenceItem":
        raise SpecialistDispatchError("a dispatched BP21 intelligence item is required")
    try:
        item = dispatch.source_record
        if operation == "EVALUATE":
            if not all(isinstance(x, str) and x.strip() for x in
                       (evaluation_id, dimension, grade, framework, caveat)):
                raise SpecialistDispatchError("intelligence evaluation requires ID, dimension, grade, framework and caveat")
            changed = bp21.evaluate_item(item, evaluation_id=evaluation_id,
                dimension=dimension, grade=grade, framework=framework,
                caveat=caveat, actor_ref=actor_ref, tick=tick, event_id=event_id)
        elif operation == "LINK":
            if not isinstance(source_ref, str) or not source_ref.strip():
                raise SpecialistDispatchError("linked source reference is required")
            changed = bp21.link_item(item, source_ref=source_ref,
                actor_ref=actor_ref, tick=tick, event_id=event_id,
                reason=reason or "Related record linked; corroboration not implied")
        elif operation == "STATE":
            if reason not in {"SUPERSEDED", "WITHDRAWN"}:
                raise SpecialistDispatchError("intelligence state must be SUPERSEDED or WITHDRAWN")
            changed = bp21.change_item_state(item, state=reason,
                actor_ref=actor_ref, tick=tick, event_id=event_id,
                reason="Owner-authorised intelligence status change")
        else:
            raise SpecialistDispatchError("BP21 operation must be EVALUATE, LINK or STATE")
    except SpecialistDispatchError:
        raise
    except Exception as exc:
        raise SpecialistDispatchError("BP21 rejected intelligence progression") from exc
    updated = replace(dispatch, source_record=changed)
    return SpecialistRegistry(tuple(updated if x.request_id == request_id else x
        for x in registry.dispatches)), changed


def progress_bp23_exhibit(investigation: Investigation, registry: SpecialistRegistry, *,
                           request_id: str, actor_ref: str, tick: int,
                           access_policy: GameAccessPolicy, operation: str,
                           event_id: str, reason: str = "",
                           custodian_ref: str | None = None,
                           location_ref: str | None = None,
                           transfer_id: str | None = None,
                           from_ref: str | None = None, to_ref: str | None = None,
                           accepted: bool | None = None,
                           receiving_location_ref: str | None = None,
                           condition_id: str | None = None,
                           description: str | None = None,
                           limitation: str | None = None,
                           assessor_ref: str | None = None
                           ) -> tuple[SpecialistRegistry, Any]:
    """Progress BP23 custody, transfer and condition using the evidence owner API."""
    if not isinstance(investigation, Investigation) or not isinstance(registry, SpecialistRegistry):
        raise SpecialistDispatchError("investigation and specialist registry are required")
    try:
        require_investigation_access(access_policy, actor_ref=actor_ref,
            action="dispatch_specialist", investigation_id=investigation.investigation_id,
            purpose="specialist_request")
    except PermissionError as exc:
        raise SpecialistDispatchError("BP42 denied exhibit progression") from exc
    dispatch = next((x for x in registry.dispatches
        if x.request_id == request_id and x.owner_division == "BP23"), None)
    if dispatch is None or dispatch.source_record.__class__.__name__ != "Exhibit":
        raise SpecialistDispatchError("a dispatched BP23 exhibit is required")
    try:
        exhibit = dispatch.source_record
        if operation == "INITIAL_CUSTODY":
            if not all(isinstance(x, str) and x.strip() for x in (custodian_ref, location_ref)):
                raise SpecialistDispatchError("initial custody requires custodian and location")
            changed = bp23.accept_initial_custody(exhibit,
                custodian_ref=custodian_ref, location_ref=location_ref,
                actor_ref=actor_ref, tick=tick, event_id=event_id,
                purpose=reason or "Initial custody accepted")
        elif operation == "TRANSFER_DISPATCH":
            if not all(isinstance(x, str) and x.strip() for x in
                       (transfer_id, from_ref, to_ref, reason)):
                raise SpecialistDispatchError("transfer dispatch requires ID, sender, recipient and purpose")
            changed = bp23.dispatch_transfer(exhibit, transfer_id=transfer_id,
                from_ref=from_ref, to_ref=to_ref, actor_ref=actor_ref,
                tick=tick, event_id=event_id, purpose=reason)
        elif operation == "TRANSFER_RESOLVE":
            if not isinstance(transfer_id, str) or not transfer_id.strip() or type(accepted) is not bool:
                raise SpecialistDispatchError("transfer resolution requires ID and explicit acceptance decision")
            changed = bp23.resolve_transfer(exhibit, transfer_id=transfer_id,
                accepted=accepted, actor_ref=actor_ref, tick=tick,
                event_id=event_id, receiving_location_ref=receiving_location_ref,
                reason=reason or ("Accepted" if accepted else "Rejected"))
        elif operation == "CONDITION":
            if not all(isinstance(x, str) and x.strip() for x in
                       (condition_id, description, limitation, assessor_ref)):
                raise SpecialistDispatchError("condition record requires ID, description, limitation and assessor")
            changed = bp23.record_condition(exhibit, condition_id=condition_id,
                description=description, assessor_ref=assessor_ref, tick=tick,
                event_id=event_id, limitation=limitation, actor_ref=actor_ref)
        else:
            raise SpecialistDispatchError("BP23 operation must be INITIAL_CUSTODY, TRANSFER_DISPATCH, TRANSFER_RESOLVE or CONDITION")
    except SpecialistDispatchError:
        raise
    except Exception as exc:
        raise SpecialistDispatchError("BP23 rejected exhibit progression") from exc
    updated = replace(dispatch, source_record=changed)
    return SpecialistRegistry(tuple(updated if x.request_id == request_id else x
        for x in registry.dispatches)), changed



def progress_bp24_examination(investigation: Investigation, registry: SpecialistRegistry, *,
                              request_id: str, actor_ref: str, tick: int,
                              access_policy: GameAccessPolicy, operation: str,
                              event_id: str, reason: str = "",
                              new_status: str | None = None,
                              examiner_ref: str | None = None,
                              method_ref: str | None = None,
                              method_version: str | None = None,
                              equipment_ref: str | None = None,
                              reference_standard_ref: str | None = None,
                              competence_ref: str | None = None,
                              validation_ref: str | None = None,
                              method_limitations: str | None = None,
                              finding_id: str | None = None,
                              finding_kind: str | None = None,
                              finding_text: str | None = None,
                              limitation: str | None = None,
                              raw_result: str | None = None,
                              report_id: str | None = None,
                              addendum_text: str | None = None,
                              review_id: str | None = None,
                              reviewer_ref: str | None = None,
                              checklist_ref: str | None = None,
                              review_result: str | None = None,
                              validation_refs: tuple[str, ...] = (),
                              deviations: str | None = None,
                              corrective_action: str | None = None
                              ) -> tuple[SpecialistRegistry, Any]:
    """Progress BP24 examination, findings and reporting through BP24 owner APIs."""
    if not isinstance(investigation, Investigation) or not isinstance(registry, SpecialistRegistry):
        raise SpecialistDispatchError("investigation and specialist registry are required")
    try:
        require_investigation_access(access_policy, actor_ref=actor_ref,
            action="dispatch_specialist", investigation_id=investigation.investigation_id,
            purpose="specialist_request")
    except PermissionError as exc:
        raise SpecialistDispatchError("BP42 denied forensic examination progression") from exc
    dispatch = next((x for x in registry.dispatches
        if x.request_id == request_id and x.owner_division == "BP24"), None)
    if dispatch is None or dispatch.source_record.__class__.__name__ != "Examination":
        raise SpecialistDispatchError("a dispatched BP24 examination is required")
    exam = dispatch.source_record
    try:
        if operation == "STATE":
            if not isinstance(new_status, str) or not new_status.strip():
                raise SpecialistDispatchError("state progression requires new_status")
            changed = bp24.set_status(exam, new_status=new_status,
                actor_ref=actor_ref, tick=tick, event_id=event_id,
                reason=reason or f"Examination state changed to {new_status}",
                examiner_ref=examiner_ref, method_ref=method_ref, method_version=method_version,
                equipment_ref=equipment_ref,
                reference_standard_ref=reference_standard_ref,
                competence_ref=competence_ref, validation_ref=validation_ref,
                method_limitations=method_limitations)
        elif operation == "FINDING":
            if not all(isinstance(x, str) and x.strip() for x in
                       (finding_id, finding_kind, finding_text, limitation, raw_result)):
                raise SpecialistDispatchError("finding requires ID, kind, text, raw result and explicit limitation")
            changed = bp24.add_finding(exam, finding_id=finding_id,
                kind=finding_kind, text=finding_text, limitation=limitation,
                actor_ref=actor_ref, tick=tick, event_id=event_id,
                raw_result=raw_result)
        elif operation == "QUALITY_REVIEW":
            if not all(isinstance(x, str) and x.strip() for x in (
                review_id, reviewer_ref, checklist_ref, review_result,
                deviations, corrective_action,
            )) or not isinstance(validation_refs, tuple) or not validation_refs:
                raise SpecialistDispatchError(
                    "quality review requires identity, independent reviewer, checklist, result, validation references and dispositions"
                )
            changed = bp24.record_quality_review(
                exam, review_id=review_id, reviewer_ref=reviewer_ref,
                checklist_ref=checklist_ref, result=review_result,
                validation_refs=validation_refs, deviations=deviations,
                corrective_action=corrective_action, tick=tick, event_id=event_id,
            )
        elif operation == "REPORT":
            if not isinstance(report_id, str) or not report_id.strip():
                raise SpecialistDispatchError("report issue requires report_id")
            changed = bp24.issue_report(exam, report_id=report_id,
                actor_ref=actor_ref, tick=tick, event_id=event_id)
        elif operation == "ADDENDUM":
            if not all(isinstance(x, str) and x.strip() for x in (report_id, addendum_text)):
                raise SpecialistDispatchError("addendum requires report_id and text")
            changed = bp24.add_report_addendum(exam, report_id=report_id,
                text=addendum_text, actor_ref=actor_ref, tick=tick,
                event_id=event_id)
        else:
            raise SpecialistDispatchError("BP24 operation must be STATE, FINDING, QUALITY_REVIEW, REPORT or ADDENDUM")
    except SpecialistDispatchError:
        raise
    except Exception as exc:
        raise SpecialistDispatchError("BP24 rejected examination progression") from exc
    updated = replace(dispatch, source_record=changed)
    return SpecialistRegistry(tuple(updated if x.request_id == request_id else x
        for x in registry.dispatches)), changed


def retrieve_specialist_record(investigation: Investigation, registry: SpecialistRegistry, *,
                               request_id: str, actor_ref: str,
                               access_policy: GameAccessPolicy) -> tuple[str, str, Any]:
    """Read the source owner's actual typed record; never copy it into BP16."""
    dispatch = next((x for x in registry.dispatches if x.request_id == request_id), None)
    if dispatch is None:
        raise SpecialistDispatchError("no dispatched owner record exists for this request")
    try:
        require_investigation_access(access_policy, actor_ref=actor_ref,
            action="read", investigation_id=investigation.investigation_id,
            purpose="specialist_source_retrieval")
    except PermissionError as exc:
        raise SpecialistDispatchError("BP42 denied specialist source retrieval") from exc
    return dispatch.owner_division, dispatch.record_ref, dispatch.source_record




def progress_bp27_legal_referral(investigation: Investigation, registry: SpecialistRegistry, *,
                                 request_id: str, actor_ref: str, tick: int,
                                 access_policy: GameAccessPolicy, operation: str,
                                 event_id: str, reason: str = "",
                                 decision: str | None = None,
                                 decision_ref: str | None = None,
                                 charge_ref: str | None = None,
                                 source_ref: str | None = None,
                                 court_ref: str | None = None,
                                 filing_ref: str | None = None
                                 ) -> tuple[SpecialistRegistry, Any]:
    """Progress BP27 referral submission, charging decision, disclosure and BP28 filing."""
    try:
        require_investigation_access(access_policy, actor_ref=actor_ref,
            action="dispatch_specialist", investigation_id=investigation.investigation_id,
            purpose="specialist_request")
    except PermissionError as exc:
        raise SpecialistDispatchError("BP42 denied BP27 legal referral progression") from exc
    dispatch = next((x for x in registry.dispatches
        if x.request_id == request_id and x.owner_division == "BP27"), None)
    if dispatch is None or dispatch.source_record.__class__.__name__ != "LegalProcess":
        raise SpecialistDispatchError("a dispatched BP27 legal referral is required")
    try:
        record = dispatch.source_record
        if operation == "SUBMIT":
            changed = bp27.submit_referral(record, actor_ref=actor_ref,
                tick=tick, event_id=event_id,
                reason=reason or "Legal referral submitted for review")
        elif operation == "DECISION":
            if decision not in {"CHARGE", "NO_CHARGE", "DEFER"} or not isinstance(decision_ref, str) or not decision_ref.strip():
                raise SpecialistDispatchError("legal decision requires CHARGE, NO_CHARGE or DEFER and a decision reference")
            changed = bp27.decide_referral(record, decision=decision,
                decision_ref=decision_ref, actor_ref=actor_ref, tick=tick,
                event_id=event_id, reason=reason or f"Legal decision: {decision}",
                charge_ref=charge_ref)
        elif operation == "DISCLOSURE":
            if not isinstance(source_ref, str) or not source_ref.strip():
                raise SpecialistDispatchError("disclosure requires a source reference")
            changed = bp27.add_disclosure_reference(record, source_ref=source_ref,
                actor_ref=actor_ref, tick=tick, event_id=event_id,
                reason=reason or "Disclosure reference recorded")
        elif operation == "FILE":
            if not all(isinstance(x, str) and x.strip() for x in (court_ref, filing_ref)):
                raise SpecialistDispatchError("court filing requires court_ref and filing_ref")
            changed = bp27.file_with_court(record, court_ref=court_ref,
                filing_ref=filing_ref, actor_ref=actor_ref, tick=tick,
                event_id=event_id, reason=reason or "Filed with BP28 court workflow")
        else:
            raise SpecialistDispatchError("BP27 operation must be SUBMIT, DECISION, DISCLOSURE or FILE")
    except SpecialistDispatchError:
        raise
    except Exception as exc:
        raise SpecialistDispatchError("BP27 rejected legal referral progression") from exc
    updated = replace(dispatch, source_record=changed)
    return SpecialistRegistry(tuple(updated if x.request_id == request_id else x
        for x in registry.dispatches)), changed


def record_bp25_arrest_execution(investigation: Investigation, registry: SpecialistRegistry, *, request_id: str,
                                 decision: str, decision_ref: str,
                                 execution_outcome: str, actor_ref: str,
                                 tick: int, event_id: str, reason: str,
                                 access_policy: GameAccessPolicy
                                 ) -> tuple[SpecialistRegistry, Any]:
    """Progress a BP25 arrest record through its own decision/execution APIs."""
    from runtime.bp25_arrests_warrants import decide_arrest, record_arrest_execution
    try:
        require_investigation_access(access_policy, actor_ref=actor_ref,
            action="dispatch_specialist", investigation_id=investigation.investigation_id,
            purpose="specialist_request")
    except PermissionError as exc:
        raise SpecialistDispatchError("BP42 denied BP25 arrest progression") from exc
    dispatch = next((x for x in registry.dispatches if x.request_id == request_id
                     and x.owner_division == "BP25"), None)
    if dispatch is None or dispatch.source_record.__class__.__name__ != "ArrestRecord":
        raise SpecialistDispatchError("a BP25 arrest consideration record is required")
    record = dispatch.source_record
    try:
        decided = decide_arrest(record, decision=decision, decision_ref=decision_ref,
            actor_ref=actor_ref, tick=tick, event_id=f"{event_id}:DECISION", reason=reason)
        if decision != "AUTHORISED":
            if execution_outcome not in {"NOT_EXECUTED"}:
                raise SpecialistDispatchError("a non-authorised arrest cannot receive an execution outcome")
            changed = decided
        else:
            if execution_outcome not in {"COMPLETED", "FAILED", "CANCELLED"}:
                raise SpecialistDispatchError("authorised arrest requires an explicit execution outcome")
            changed = record_arrest_execution(decided, outcome=execution_outcome,
                actor_ref=actor_ref, tick=tick, event_id=f"{event_id}:EXECUTION", reason=reason)
    except SpecialistDispatchError:
        raise
    except Exception as exc:
        raise SpecialistDispatchError("BP25 rejected arrest decision or execution") from exc
    updated = replace(dispatch, source_record=changed)
    new_registry = SpecialistRegistry(tuple(updated if x.request_id == request_id else x
        for x in registry.dispatches))
    return new_registry, changed


def progress_bp25_warrant(investigation: Investigation, registry: SpecialistRegistry, *,
                          request_id: str, actor_ref: str, tick: int,
                          access_policy: GameAccessPolicy, operation: str,
                          event_id: str, decision: str | None = None,
                          new_status: str | None = None, reason: str = "",
                          new_expiry_ref: str | None = None
                          ) -> tuple[SpecialistRegistry, Any]:
    """Progress BP25 warrant decision, variation, suspension or execution state."""
    try:
        require_investigation_access(access_policy, actor_ref=actor_ref,
            action="dispatch_specialist", investigation_id=investigation.investigation_id,
            purpose="specialist_request")
    except PermissionError as exc:
        raise SpecialistDispatchError("BP42 denied BP25 warrant progression") from exc
    dispatch = next((x for x in registry.dispatches
        if x.request_id == request_id and x.owner_division == "BP25"), None)
    if dispatch is None or dispatch.source_record.__class__.__name__ != "WarrantRecord":
        raise SpecialistDispatchError("a dispatched BP25 warrant record is required")
    try:
        if operation == "DECISION":
            if decision not in {"ISSUED", "PARTIALLY_ISSUED", "REFUSED"}:
                raise SpecialistDispatchError("warrant decision must be ISSUED, PARTIALLY_ISSUED or REFUSED")
            changed = bp25.decide_warrant(dispatch.source_record, decision=decision,
                actor_ref=actor_ref, tick=tick, event_id=event_id,
                reason=reason or f"Warrant {decision.lower()}")
        elif operation == "UPDATE":
            if not isinstance(new_status, str) or not new_status.strip():
                raise SpecialistDispatchError("warrant update requires new_status")
            changed = bp25.update_warrant(dispatch.source_record, new_status=new_status,
                actor_ref=actor_ref, tick=tick, event_id=event_id,
                reason=reason or f"Warrant {new_status.lower()}",
                new_expiry_ref=new_expiry_ref)
        else:
            raise SpecialistDispatchError("BP25 warrant operation must be DECISION or UPDATE")
    except SpecialistDispatchError:
        raise
    except Exception as exc:
        raise SpecialistDispatchError("BP25 rejected warrant progression") from exc
    updated = replace(dispatch, source_record=changed)
    return SpecialistRegistry(tuple(updated if x.request_id == request_id else x
        for x in registry.dispatches)), changed


def progress_bp25_search(investigation: Investigation, registry: SpecialistRegistry, *,
                         request_id: str, actor_ref: str, tick: int,
                         access_policy: GameAccessPolicy, operation: str,
                         event_id: str, new_status: str | None = None,
                         exhibit_ref: str | None = None,
                         authority_ref: str | None = None,
                         reason: str = ""
                         ) -> tuple[SpecialistRegistry, Any]:
    """Progress BP25 search and link seizures to actual BP23 exhibit records."""
    try:
        require_investigation_access(access_policy, actor_ref=actor_ref,
            action="dispatch_specialist", investigation_id=investigation.investigation_id,
            purpose="specialist_request")
    except PermissionError as exc:
        raise SpecialistDispatchError("BP42 denied BP25 search progression") from exc
    dispatch = next((x for x in registry.dispatches
        if x.request_id == request_id and x.owner_division == "BP25"), None)
    if dispatch is None or dispatch.source_record.__class__.__name__ != "SearchRecord":
        raise SpecialistDispatchError("a dispatched BP25 search record is required")
    try:
        if operation == "STATE":
            if not isinstance(new_status, str) or not new_status.strip():
                raise SpecialistDispatchError("search state requires new_status")
            changed = bp25.update_search(dispatch.source_record, new_status=new_status,
                actor_ref=actor_ref, tick=tick, event_id=event_id,
                reason=reason or f"Search {new_status.lower()}")
        elif operation == "SEIZURE":
            if not isinstance(exhibit_ref, str) or not exhibit_ref.strip():
                raise SpecialistDispatchError("seizure requires a BP23 exhibit reference")
            exhibit = next((x for x in registry.dispatches
                if x.owner_division == "BP23" and x.record_ref == exhibit_ref
                and x.source_record.__class__.__name__ == "Exhibit"), None)
            if exhibit is None:
                raise SpecialistDispatchError("seizure must reference an actual BP23 exhibit record")
            changed = bp25.record_seizure(dispatch.source_record,
                exhibit_ref=exhibit_ref, authority_ref=authority_ref or "",
                actor_ref=actor_ref, tick=tick, event_id=event_id,
                reason=reason or "Seizure recorded against BP23 exhibit")
        else:
            raise SpecialistDispatchError("BP25 search operation must be STATE or SEIZURE")
    except SpecialistDispatchError:
        raise
    except Exception as exc:
        raise SpecialistDispatchError("BP25 rejected search progression") from exc
    updated = replace(dispatch, source_record=changed)
    return SpecialistRegistry(tuple(updated if x.request_id == request_id else x
        for x in registry.dispatches)), changed





def progress_bp28_court(investigation: Investigation, registry: SpecialistRegistry, *,
                        request_id: str, actor_ref: str, tick: int,
                        access_policy: GameAccessPolicy, operation: str,
                        event_id: str, court_request_id: str | None = None,
                        legal_request_id: str | None = None,
                        legal_filing_ref: str | None = None,
                        hearing_ref: str | None = None,
                        outcome: str | None = None,
                        source_ref: str | None = None,
                        treatment: str | None = None,
                        verdict: str | None = None,
                        judicial_decision_ref: str | None = None,
                        order_ref: str | None = None,
                        order_type: str | None = None,
                        sentence_ref: str | None = None,
                        reason: str = ""
                        ) -> tuple[SpecialistRegistry, Any]:
    """Create BP28 only from a real BP27 FILED record, then progress court-owned events."""
    try:
        require_investigation_access(access_policy, actor_ref=actor_ref,
            action="dispatch_specialist", investigation_id=investigation.investigation_id,
            purpose="specialist_request")
    except PermissionError as exc:
        raise SpecialistDispatchError("BP42 denied BP28 court progression") from exc
    try:
        if operation == "RECEIVE_FILING":
            legal = next((x for x in registry.dispatches
                if x.request_id == legal_request_id and x.owner_division == "BP27"
                and x.source_record.__class__.__name__ == "LegalProcess"), None)
            if legal is None or legal.source_record.status != "FILED":
                raise SpecialistDispatchError("BP28 requires an actual BP27 FILED legal process")
            if not all(isinstance(x, str) and x.strip()
                       for x in (court_request_id, legal_filing_ref)):
                raise SpecialistDispatchError("court request and legal filing references are required")
            if legal.source_record.court_ref is None or legal.source_record.charge_ref is None:
                raise SpecialistDispatchError("BP27 filing must identify its court and authorised charge")
            if any(x.request_id == court_request_id for x in registry.dispatches):
                raise SpecialistDispatchError("court request ID already exists")
            if type(tick) is not int or tick < (legal.source_record.events[-1].tick if legal.source_record.events else 0):
                raise SpecialistDispatchError("court receipt cannot precede the BP27 filing")
            proceeding = bp28.receive_filing(
                proceeding_id=_text({"id": court_request_id}, "id"),
                court_ref=legal.source_record.court_ref,
                legal_filing_ref=legal_filing_ref, legal_status=legal.source_record.status,
                charge_ref=legal.source_record.charge_ref,
                case_ref=legal.source_record.case_ref, person_ref=legal.source_record.person_ref,
                actor_ref=actor_ref, tick=tick, event_id=event_id,
                reason=reason or "BP27 filed charge received by BP28")
            dispatch = SpecialistDispatch(court_request_id, "BP28", proceeding.proceeding_id,
                _digest({"legal_request_id": legal_request_id, "legal_filing_ref": legal_filing_ref}),
                actor_ref, tick, proceeding)
            return SpecialistRegistry(registry.dispatches + (dispatch,)), proceeding

        dispatch = next((x for x in registry.dispatches
            if x.request_id == request_id and x.owner_division == "BP28"
            and x.source_record.__class__.__name__ == "CourtProceeding"), None)
        if dispatch is None:
            raise SpecialistDispatchError("a BP28 court proceeding is required")
        p = dispatch.source_record
        common = {"actor_ref": actor_ref, "tick": tick, "event_id": event_id,
                  "reason": reason or "Court event recorded"}
        if operation == "LIST_HEARING":
            if not hearing_ref:
                raise SpecialistDispatchError("hearing_ref is required")
            changed = bp28.list_hearing(p, hearing_ref=hearing_ref, **common)
        elif operation == "HEARING":
            if outcome not in {"HELD", "ADJOURNED", "CANCELLED"}:
                raise SpecialistDispatchError("hearing outcome must be HELD, ADJOURNED or CANCELLED")
            changed = bp28.record_hearing(p, outcome=outcome, **common)
        elif operation == "MATERIAL":
            if not source_ref or treatment not in {"RECEIVED", "ADMITTED", "LIMITED", "EXCLUDED", "DISPUTED"}:
                raise SpecialistDispatchError("court material requires source_ref and a valid treatment")
            changed = bp28.receive_material(p, source_ref=source_ref, treatment=treatment, **common)
        elif operation == "VERDICT":
            if verdict not in {"GUILTY", "NOT_GUILTY", "DISMISSED", "UNRESOLVED"} or not judicial_decision_ref:
                raise SpecialistDispatchError("verdict and judicial_decision_ref are required")
            changed = bp28.record_verdict(p, verdict=verdict,
                judicial_decision_ref=judicial_decision_ref, **common)
        elif operation == "ORDER":
            if not order_ref or order_type not in {"BAIL", "REMAND", "RELEASE", "SENTENCE", "OTHER"}:
                raise SpecialistDispatchError("order_ref and valid order_type are required")
            changed = bp28.issue_order(p, order_ref=order_ref, order_type=order_type,
                sentence_ref=sentence_ref, **common)
        else:
            raise SpecialistDispatchError("unsupported BP28 court operation")
    except SpecialistDispatchError:
        raise
    except Exception as exc:
        raise SpecialistDispatchError("BP28 rejected court progression") from exc
    updated = replace(dispatch, source_record=changed)
    return SpecialistRegistry(tuple(updated if x.request_id == request_id else x
        for x in registry.dispatches)), changed


def _progress_owner_record(investigation, registry, request_id, owner_division, actor_ref, tick, access_policy):
    if not isinstance(investigation, Investigation) or not isinstance(registry, SpecialistRegistry):
        raise SpecialistDispatchError('investigation and specialist registry are required')
    try:
        require_investigation_access(access_policy, actor_ref=actor_ref,
            action='dispatch_specialist', investigation_id=investigation.investigation_id,
            purpose='specialist_request')
    except PermissionError as exc:
        raise SpecialistDispatchError('BP42 denied specialist owner progression') from exc
    dispatch = next((item for item in registry.dispatches
        if item.request_id == request_id and item.owner_division == owner_division), None)
    if dispatch is None:
        raise SpecialistDispatchError(f'{owner_division} owner record is not dispatched')
    return dispatch


def _replace_owner_record(registry, dispatch, changed):
    updated = replace(dispatch, source_record=changed)
    return SpecialistRegistry(tuple(updated if item.request_id == dispatch.request_id else item
        for item in registry.dispatches)), changed


def progress_bp17_participant(investigation, registry, *, request_id, actor_ref, tick,
                              access_policy, operation, event_id, reason='',
                              participant_id=None, new_status=None, safe_contact_ref=None,
                              allowed_methods=(), outcome=None, needs_state=None,
                              source_ref=None, new_person_ref=None, new_role=None,
                              purpose=None, channel=None, authority_ref=None,
                              source_version=1, verification_state="UNVERIFIED",
                              expires_tick=None, need_category=None, need_detail=None,
                              attributed_to=None, concern_id=None, safeguarding_basis=None,
                              uncertainty=None, referral_id=None, provider_ref=None,
                              referral_purpose=None, consent_state=None,
                              disclosure_refs=(), referral_status=None,
                              referral_outcome=None, confidentiality_state=None):
    dispatch = _progress_owner_record(investigation, registry, request_id, 'BP17',
        actor_ref, tick, access_policy)
    try:
        record = dispatch.source_record
        if operation == 'ROLE_STATUS':
            changed = bp17.change_role_status(record, participant_id=participant_id,
                new_status=new_status, actor_ref=actor_ref, tick=tick, reason=reason, event_id=event_id)
        elif operation == 'CONTACT_PREFERENCES':
            changed = bp17.set_contact_preferences(record, safe_contact_ref=safe_contact_ref,
                allowed_methods=allowed_methods, actor_ref=actor_ref, tick=tick, reason=reason,
                event_id=event_id, verification_state=verification_state, expires_tick=expires_tick)
        elif operation == 'CONTACT_OUTCOME':
            changed = bp17.record_contact_outcome(record, outcome=outcome,
                actor_ref=actor_ref, tick=tick, reason=reason, event_id=event_id,
                purpose=purpose, channel=channel, authority_ref=authority_ref,
                source_ref=source_ref, source_version=source_version)
        elif operation == 'NEEDS_STATE':
            changed = bp17.set_needs_state(record, state=needs_state,
                actor_ref=actor_ref, tick=tick, reason=reason, event_id=event_id)
        elif operation == 'SOURCE_LINK':
            changed = bp17.link_source(record, source_ref=source_ref,
                actor_ref=actor_ref, tick=tick, reason=reason, event_id=event_id,
                source_version=source_version)
        elif operation == 'ADD_ROLE':
            changed = bp17.add_role(record, participant_id=participant_id,
                person_ref=new_person_ref, case_id=investigation.case_id, role=new_role,
                source_ref=source_ref, actor_ref=actor_ref, tick=tick, reason=reason,
                event_id=event_id, source_version=source_version)
        elif operation == 'NEED_DETAIL':
            changed = bp17.record_need(record, category=need_category, detail=need_detail,
                source_ref=source_ref, attributed_to=attributed_to, actor_ref=actor_ref,
                tick=tick, reason=reason, event_id=event_id, source_version=source_version)
        elif operation == 'SAFEGUARDING':
            changed = bp17.record_safeguarding_concern(record, concern_id=concern_id,
                basis=safeguarding_basis, uncertainty=uncertainty, source_ref=source_ref,
                authority_ref=authority_ref, actor_ref=actor_ref, tick=tick,
                reason=reason, event_id=event_id, source_version=source_version)
        elif operation == 'SAFEGUARDING_STATUS':
            changed = bp17.update_safeguarding_status(record, concern_id=concern_id,
                status=new_status, authority_ref=authority_ref, actor_ref=actor_ref,
                tick=tick, reason=reason, event_id=event_id)
        elif operation == 'REFERRAL_CREATE':
            changed = bp17.create_support_referral(record, referral_id=referral_id,
                provider_ref=provider_ref, purpose=referral_purpose,
                consent_state=consent_state, authority_ref=authority_ref,
                disclosure_refs=disclosure_refs, actor_ref=actor_ref,
                tick=tick, reason=reason, event_id=event_id)
        elif operation == 'REFERRAL_CONSENT':
            changed = bp17.update_referral_consent(record, referral_id=referral_id,
                consent_state=consent_state, actor_ref=actor_ref, tick=tick,
                reason=reason, event_id=event_id)
        elif operation == 'REFERRAL_STATUS':
            changed = bp17.progress_support_referral(record, referral_id=referral_id,
                status=referral_status, outcome=referral_outcome, actor_ref=actor_ref,
                tick=tick, reason=reason, event_id=event_id)
        elif operation == 'CONFIDENTIALITY':
            changed = bp17.set_confidentiality(record, state=confidentiality_state,
                authority_ref=authority_ref, actor_ref=actor_ref, tick=tick,
                reason=reason, event_id=event_id)
        else:
            raise SpecialistDispatchError('unsupported BP17 participant operation')
        return _replace_owner_record(registry, dispatch, changed)
    except SpecialistDispatchError:
        raise
    except Exception as exc:
        raise SpecialistDispatchError('BP17 rejected participant progression') from exc


def progress_bp18_suspect_role(investigation, registry, *, request_id, actor_ref, tick,
                               access_policy, operation, event_id, state=None,
                               source_refs=(), source_ref=None, detail='', reason=''):
    dispatch = _progress_owner_record(investigation, registry, request_id, 'BP18',
        actor_ref, tick, access_policy)
    try:
        if operation == 'STATE':
            changed = bp18.transition(dispatch.source_record, state=state, actor=actor_ref,
                tick=tick, event_id=event_id, source_refs=source_refs, detail=detail or reason)
        elif operation == 'SOURCE':
            changed = bp18.add_source(dispatch.source_record, source_ref=source_ref,
                actor=actor_ref, tick=tick, event_id=event_id, detail=detail or reason)
        else:
            raise SpecialistDispatchError('unsupported BP18 suspect-role operation')
        return _replace_owner_record(registry, dispatch, changed)
    except SpecialistDispatchError:
        raise
    except Exception as exc:
        raise SpecialistDispatchError('BP18 rejected suspect-role progression') from exc


def progress_bp22_scene(investigation, registry, *, request_id, actor_ref, tick,
                        access_policy, operation, event_id, reason='', state=None,
                        access_id=None, person_ref=None, role=None, action=None,
                        purpose=None, zone_ref=None, uncertainty='NONE_REPORTED',
                        area_id=None, description=None, limitations='Not yet assessed',
                        note_id=None, certainty=None, limitation=None, source_ref=None,
                        recovery_ref=None):
    dispatch = _progress_owner_record(investigation, registry, request_id, 'BP22',
        actor_ref, tick, access_policy)
    try:
        scene = dispatch.source_record
        if operation == 'STATE':
            changed = bp22.set_scene_state(scene, state=state, actor_ref=actor_ref,
                tick=tick, event_id=event_id, reason=reason)
        elif operation == 'ACCESS':
            changed = bp22.record_access(scene, access_id=access_id, person_ref=person_ref,
                role=role, action=action, purpose=purpose, zone_ref=zone_ref,
                actor_ref=actor_ref, tick=tick, event_id=event_id, uncertainty=uncertainty)
        elif operation == 'SEARCH_AREA_CREATE':
            changed = bp22.add_search_area(scene, area_id=area_id, description=description,
                actor_ref=actor_ref, tick=tick, event_id=event_id, limitations=limitations)
        elif operation == 'SEARCH_AREA_UPDATE':
            changed = bp22.update_search_area(scene, area_id=area_id, state=state,
                limitations=limitations, actor_ref=actor_ref, tick=tick,
                event_id=event_id, reason=reason)
        elif operation == 'NOTE':
            changed = bp22.add_scene_note(scene, note_id=note_id, description=description,
                actor_ref=actor_ref, tick=tick, event_id=event_id, certainty=certainty,
                limitation=limitation, source_ref=source_ref)
        elif operation == 'RECOVERY_LINK':
            changed = bp22.link_recovery_request(scene, recovery_ref=recovery_ref,
                actor_ref=actor_ref, tick=tick, event_id=event_id, reason=reason)
        else:
            raise SpecialistDispatchError('unsupported BP22 scene operation')
        return _replace_owner_record(registry, dispatch, changed)
    except SpecialistDispatchError:
        raise
    except Exception as exc:
        raise SpecialistDispatchError('BP22 rejected scene progression') from exc


def progress_bp26_custody(investigation, registry, *, request_id, actor_ref, tick,
                          access_policy, operation, event_id, reason='',
                          check_id=None, status=None, note=None, contact_ref=None,
                          outcome=None, authority_ref=None, destination_ref=None,
                          accepted=None, receiving_facility_ref=None, receiving_cell_ref=None):
    dispatch = _progress_owner_record(investigation, registry, request_id, 'BP26',
        actor_ref, tick, access_policy)
    try:
        record = dispatch.source_record
        if operation == 'WELFARE_CHECK':
            changed = bp26.record_welfare_check(record, check_id=check_id, status=status,
                actor_ref=actor_ref, tick=tick, event_id=event_id, note=note)
        elif operation == 'CONTACT':
            changed = bp26.record_contact(record, contact_ref=contact_ref,
                actor_ref=actor_ref, tick=tick, event_id=event_id, outcome=outcome)
        elif operation == 'RELEASE':
            changed = bp26.release_person(record, authority_ref=authority_ref,
                actor_ref=actor_ref, tick=tick, event_id=event_id, reason=reason)
        elif operation == 'TRANSFER_BEGIN':
            changed = bp26.begin_transfer(record, destination_ref=destination_ref,
                authority_ref=authority_ref, actor_ref=actor_ref, tick=tick,
                event_id=event_id, reason=reason)
        elif operation == 'TRANSFER_RESOLVE':
            changed = bp26.resolve_transfer(record, accepted=accepted,
                receiving_facility_ref=receiving_facility_ref,
                receiving_cell_ref=receiving_cell_ref, authority_ref=authority_ref,
                actor_ref=actor_ref, tick=tick, event_id=event_id, reason=reason)
        else:
            raise SpecialistDispatchError('unsupported BP26 custody operation')
        return _replace_owner_record(registry, dispatch, changed)
    except SpecialistDispatchError:
        raise
    except Exception as exc:
        raise SpecialistDispatchError('BP26 rejected custody progression') from exc
