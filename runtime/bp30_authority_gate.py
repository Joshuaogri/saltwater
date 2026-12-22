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
        scope_ref = f"investigation:{investigation.investigation_id}"
        durable_check = getattr(register, "require_authority", None)
        if callable(durable_check):
            durable_check(authority_ref=authority_ref, actor_ref=actor_ref,
                action=action, scope_ref=scope_ref, tick=tick,
                scope_kind="investigation")
        else:
            require_governance_authority(register, authority_ref=authority_ref,
                holder_ref=actor_ref, action=action,
                scope_ref=scope_ref, tick=tick)
    except (PermissionError, GovernanceError, ValueError) as exc:
        raise AuthorityGateError(
            f"BP30 has no active grant for {actor_ref}, {action}, "
            f"investigation:{investigation.investigation_id} at tick {tick}"
        ) from exc


def dispatch_specialist_request_governed(investigation: Investigation,
        registry: SpecialistRegistry, *, request_id: str, payload: Mapping[str, Any],
        actor_ref: str, tick: int, event_id: str, access_policy: GameAccessPolicy,
        authority_ref: str, authority_register: AuthorityRegister | None = None,
        authority_resolver: Any | None = None):
    if (authority_register is None) == (authority_resolver is None):
        raise AuthorityGateError("exactly one BP30 authority register or durable resolver is required")
    authority_source = authority_resolver if authority_resolver is not None else authority_register
    require_action_authority(authority_source, authority_ref=authority_ref,
        actor_ref=actor_ref, action="specialist_dispatch",
        investigation=investigation, tick=tick)
    return dispatch_specialist_request(investigation, registry,
        request_id=request_id, payload=payload, actor_ref=actor_ref, tick=tick,
        event_id=event_id, access_policy=access_policy,
        authority_register=authority_register,
        authority_resolver=authority_resolver)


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


# Owner-record progression is a separate delegated action from dispatch. Keep the
# owner API authoritative while making BP30 mandatory for the governed route.
_SPECIALIST_PROGRESSIONS = {
    "BP19_INTERVIEW": ("interview_progress", "progress_bp19_interview"),
    "BP20_SURVEILLANCE": ("surveillance_progress", "progress_bp20_surveillance"),
    "BP21_INTELLIGENCE": ("intelligence_progress", "progress_bp21_intelligence"),
    "BP23_EXHIBIT": ("evidence_custody_progress", "progress_bp23_exhibit"),
    "BP24_FORENSIC": ("forensic_examination_progress", "progress_bp24_examination"),
    "BP25_ARREST": ("arrest_execution_progress", "record_bp25_arrest_execution"),
    "BP25_WARRANT": ("warrant_progress", "progress_bp25_warrant"),
    "BP25_SEARCH": ("search_progress", "progress_bp25_search"),
    "BP27_LEGAL_REFERRAL": ("legal_referral_progress", "progress_bp27_legal_referral"),
}


def progress_specialist_owner_governed(investigation: Investigation,
        registry: SpecialistRegistry, *, authority_register: AuthorityRegister,
        authority_ref: str, owner_operation: str, **kwargs):
    """Route a named BP19–BP27 owner mutation through an effective BP30 grant.

    The allowlist prevents callers from supplying arbitrary functions. BP42 and
    the specialist owner's own validation still run inside the original API.
    """
    from runtime import bp16_specialist_bridge as bridge

    route = _SPECIALIST_PROGRESSIONS.get(owner_operation)
    if route is None:
        raise AuthorityGateError("unsupported specialist owner progression")
    action, function_name = route
    actor_ref, tick = kwargs.get("actor_ref"), kwargs.get("tick")
    require_action_authority(authority_register, authority_ref=authority_ref,
        actor_ref=actor_ref, action=action, investigation=investigation, tick=tick)
    function = getattr(bridge, function_name)
    return function(investigation, registry, **kwargs)


def progress_bp19_interview_governed(investigation, registry, **kwargs):
    return progress_specialist_owner_governed(investigation, registry,
        owner_operation="BP19_INTERVIEW", **kwargs)


def progress_bp20_surveillance_governed(investigation, registry, **kwargs):
    return progress_specialist_owner_governed(investigation, registry,
        owner_operation="BP20_SURVEILLANCE", **kwargs)


def progress_bp21_intelligence_governed(investigation, registry, **kwargs):
    return progress_specialist_owner_governed(investigation, registry,
        owner_operation="BP21_INTELLIGENCE", **kwargs)


def progress_bp23_exhibit_governed(investigation, registry, **kwargs):
    return progress_specialist_owner_governed(investigation, registry,
        owner_operation="BP23_EXHIBIT", **kwargs)


def progress_bp24_examination_governed(investigation, registry, **kwargs):
    return progress_specialist_owner_governed(investigation, registry,
        owner_operation="BP24_FORENSIC", **kwargs)


def progress_bp25_arrest_governed(investigation, registry, **kwargs):
    return progress_specialist_owner_governed(investigation, registry,
        owner_operation="BP25_ARREST", **kwargs)


def progress_bp25_warrant_governed(investigation, registry, **kwargs):
    return progress_specialist_owner_governed(investigation, registry,
        owner_operation="BP25_WARRANT", **kwargs)


def progress_bp25_search_governed(investigation, registry, **kwargs):
    return progress_specialist_owner_governed(investigation, registry,
        owner_operation="BP25_SEARCH", **kwargs)


def progress_bp27_legal_referral_governed(investigation, registry, **kwargs):
    return progress_specialist_owner_governed(investigation, registry,
        owner_operation="BP27_LEGAL_REFERRAL", **kwargs)
