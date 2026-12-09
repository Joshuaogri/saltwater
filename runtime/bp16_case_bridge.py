"""Explicit BP16-to-BP15 case lifecycle routing without duplicating case state."""
from __future__ import annotations

from runtime.bp15_case_management import PoliceCase, transition_case, record_investigation_activity
from runtime.bp16_investigation import Investigation, InvestigationError, record_action
from runtime.bp42_game_access import GameAccessPolicy
from runtime.bp16_access import require_investigation_access


class BP16CaseBridgeError(ValueError):
    pass


def route_case_transition(investigation: Investigation, case: PoliceCase, *,
                          new_state: str, actor_ref: str, tick: int,
                          reason: str, event_id: str,
                          access_policy: GameAccessPolicy) -> tuple[Investigation, PoliceCase]:
    """Call BP15's canonical transition API; BP16 records only the linked action."""
    if not isinstance(investigation, Investigation) or not isinstance(case, PoliceCase):
        raise BP16CaseBridgeError("BP16 investigation and BP15 case records are required")
    if investigation.case_id != case.case_id:
        raise BP16CaseBridgeError("case reference does not match the investigation's BP15 parent")
    try:
        require_investigation_access(access_policy, actor_ref=actor_ref,
            action="write", investigation_id=investigation.investigation_id,
            purpose="bp15_case_transition")
    except PermissionError as exc:
        raise BP16CaseBridgeError("BP42 denied BP15 case transition request") from exc
    try:
        changed_case = transition_case(case, event_id=event_id,
            new_state=new_state, actor_ref=actor_ref, tick=tick, reason=reason)
    except Exception as exc:
        raise BP16CaseBridgeError("BP15 rejected the case lifecycle transition") from exc
    changed_investigation = record_action(investigation,
        action=f"BP15 case transition {case.state} -> {changed_case.state}",
        actor_ref=actor_ref, tick=tick, reason=reason,
        event_id=f"{event_id}:BP16", source_refs=(case.case_id,))
    return changed_investigation, changed_case



def route_investigation_activity(investigation: Investigation, case: PoliceCase, *,
                                 activity_ref: str, source_refs: tuple[str, ...] = (),
                                 actor_ref: str, tick: int, reason: str, event_id: str,
                                 access_policy: GameAccessPolicy) -> tuple[Investigation, PoliceCase]:
    """Mirror an investigation activity into BP15's canonical case chronology."""
    if not isinstance(investigation, Investigation) or not isinstance(case, PoliceCase):
        raise BP16CaseBridgeError("BP16 investigation and BP15 case records are required")
    if investigation.case_id != case.case_id:
        raise BP16CaseBridgeError("case reference does not match the investigation's BP15 parent")
    try:
        require_investigation_access(access_policy, actor_ref=actor_ref,
            action="write", investigation_id=investigation.investigation_id,
            purpose="bp15_case_chronology")
    except PermissionError as exc:
        raise BP16CaseBridgeError("BP42 denied case chronology activity") from exc
    try:
        changed_case = record_investigation_activity(case,
            investigation_id=investigation.investigation_id, activity_ref=activity_ref,
            source_refs=source_refs, actor_ref=actor_ref, tick=tick,
            event_id=event_id, reason=reason)
    except Exception as exc:
        raise BP16CaseBridgeError("BP15 rejected investigation chronology activity") from exc
    changed_investigation = record_action(investigation,
        action=f"BP15 chronology activity: {activity_ref}", actor_ref=actor_ref,
        tick=tick, reason=reason, event_id=f"{event_id}:BP16",
        source_refs=(case.case_id, *source_refs))
    return changed_investigation, changed_case
