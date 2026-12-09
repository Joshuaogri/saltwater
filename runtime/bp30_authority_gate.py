"""BP30 mandatory authority gates for specialist, court and corrections actions.

These governed entry points require an actual, effective BP30 grant. A caller-
supplied authority reference string alone is never accepted as proof.
"""
from __future__ import annotations
from typing import Any, Mapping

from runtime.bp30_governance import (
    AuthorityRegister, GovernanceError, require_governance_authority,
)
from runtime.bp16_investigation import Investigation
from runtime.bp16_specialist_bridge import (
    SpecialistRegistry, dispatch_specialist_request,
    progress_bp28_court,
)
from runtime.bp28_bp29_bridge import (
    CourtExecutionRegistry, receive_bp28_sentence, progress_bp29_execution,
)
from runtime.bp42_game_access import GameAccessPolicy
from runtime import bp28_courts_outcomes as bp28


class AuthorityGateError(PermissionError):
    """BP30 did not authorise the requested action."""


def require_action_authority(register: AuthorityRegister, *, authority_ref: str,
                             actor_ref: str, action: str, investigation: Investigation,
                             tick: int) -> None:
    if not isinstance(investigation, Investigation):
        raise AuthorityGateError("an investigation context is required")
    try:
        require_governance_authority(register, authority_ref=authority_ref,
            holder_ref=actor_ref, action=action,
            scope_ref=f"investigation:{investigation.investigation_id}", tick=tick)
    except (PermissionError, GovernanceError, ValueError) as exc:
        raise AuthorityGateError(
            f"BP30 has no active grant for {actor_ref}, {action}, "
            f"investigation:{investigation.investigation_id} at tick {tick}"
        ) from exc


def dispatch_specialist_request_governed(investigation: Investigation,
        registry: SpecialistRegistry, *, request_id: str, payload: Mapping[str, Any],
        actor_ref: str, tick: int, event_id: str, access_policy: GameAccessPolicy,
        authority_register: AuthorityRegister, authority_ref: str):
    require_action_authority(authority_register, authority_ref=authority_ref,
        actor_ref=actor_ref, action="specialist_dispatch",
        investigation=investigation, tick=tick)
    return dispatch_specialist_request(investigation, registry,
        request_id=request_id, payload=payload, actor_ref=actor_ref, tick=tick,
        event_id=event_id, access_policy=access_policy,
        authority_register=authority_register)


def progress_bp28_court_governed(investigation: Investigation,
        registry: SpecialistRegistry, *, authority_register: AuthorityRegister,
        authority_ref: str, **kwargs):
    require_action_authority(authority_register, authority_ref=authority_ref,
        actor_ref=kwargs["actor_ref"], action="court_proceeding",
        investigation=investigation, tick=kwargs["tick"])
    return progress_bp28_court(investigation, registry, **kwargs)


def receive_bp28_sentence_governed(investigation: Investigation,
        registry: CourtExecutionRegistry, *, authority_register: AuthorityRegister,
        authority_ref: str, proceeding: bp28.CourtProceeding, **kwargs):
    require_action_authority(authority_register, authority_ref=authority_ref,
        actor_ref=kwargs["actor_ref"], action="sentence_execution",
        investigation=investigation, tick=kwargs["tick"])
    return receive_bp28_sentence(investigation, registry,
        proceeding=proceeding, **kwargs)


def progress_bp29_execution_governed(investigation: Investigation,
        registry: CourtExecutionRegistry, *, authority_register: AuthorityRegister,
        authority_ref: str, **kwargs):
    require_action_authority(authority_register, authority_ref=authority_ref,
        actor_ref=kwargs["actor_ref"], action="sentence_execution",
        investigation=investigation, tick=kwargs["tick"])
    return progress_bp29_execution(investigation, registry, **kwargs)
