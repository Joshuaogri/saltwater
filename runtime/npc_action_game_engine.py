"""Shared game-state executor for NPC actions.

The action catalogues describe fictional game activities. This module records
those activities in the simulation state; it does not call real-world services.
A persistent store can implement the same small interface when the runtime is
wired to its durable world-state repository.
"""
from __future__ import annotations

from collections import Counter, defaultdict
from threading import RLock
from typing import Any, Mapping

from runtime.event_engine import HandlerReceipt
from runtime.npc_action_catalogue import NPC_ACTIONS, NPCActionDefinition
from runtime.npc_action_extension_catalogue import (
    NPC_ACTION_EXTENSIONS, NPCActionExtensionDefinition,
)


class InMemoryNPCActionGameStateStore:
    """Deterministic game-state store with idempotent action history.

    This adapter is useful for local play and tests. It deliberately records
    only simulation effects: activity history and per-NPC/domain counters.
    """

    def __init__(self, *, max_history_per_npc: int = 100):
        if type(max_history_per_npc) is not int or max_history_per_npc < 1:
            raise ValueError("max_history_per_npc must be a positive integer")
        self._max_history = max_history_per_npc
        self._lock = RLock()
        self._actors: dict[str, dict[str, Any]] = {}
        self._idempotency: dict[str, dict[str, Any]] = {}

    def set_actor_enabled(self, npc_ref: str, enabled: bool) -> None:
        if not isinstance(npc_ref, str) or not npc_ref.strip() or type(enabled) is not bool:
            raise ValueError("a valid NPC reference and boolean enabled state are required")
        with self._lock:
            actor = self._actors.setdefault(npc_ref, {
                "total_actions": 0, "domain_counts": {}, "category_counts": {},
                "last_action": None, "last_action_tick": None, "history": [],
            })
            actor["enabled"] = enabled

    def is_actor_enabled(self, npc_ref: str) -> bool:
        if not isinstance(npc_ref, str) or not npc_ref.strip():
            return False
        with self._lock:
            actor = self._actors.get(npc_ref)
            return actor is None or actor.get("enabled", True) is True

    def record_action(self, npc_ref: str, action: Any, world_tick: int) -> dict[str, Any]:
        if not isinstance(npc_ref, str) or not npc_ref.strip():
            raise ValueError("NPC reference is required")
        if type(world_tick) is not int or world_tick < 0:
            raise ValueError("world tick must be a non-negative integer")
        action_id = getattr(action, "action_id", None)
        if not isinstance(action_id, str) or not action_id.startswith("NPC-ACT-"):
            raise ValueError("a canonical NPC action ID is required")
        domain = getattr(action, "domain", None) or getattr(action, "category", None)
        if not isinstance(domain, str) or not domain.strip():
            raise ValueError("NPC action domain/category is required")
        name = getattr(action, "name", None)
        if not isinstance(name, str) or not name.strip():
            raise ValueError("NPC action name is required")
        key = f"{npc_ref}:{action_id}:{world_tick}"
        with self._lock:
            if key in self._idempotency:
                return dict(self._idempotency[key])
            actor = self._actors.setdefault(npc_ref, {
                "total_actions": 0, "domain_counts": {}, "category_counts": {},
                "last_action": None, "last_action_tick": None, "history": [],
            })
            if actor.get("enabled", True) is not True:
                raise PermissionError("NPC is disabled in the simulation")
            actor["total_actions"] += 1
            counts = actor["domain_counts"]
            counts[domain] = counts.get(domain, 0) + 1
            outcome_code = getattr(action, "outcome_code", None)
            if not isinstance(outcome_code, str) or not outcome_code:
                outcome_code = f"NPC_{domain.upper()}_ACTION_COMPLETED"
            result = {
                "npc_ref": npc_ref, "action_id": action_id, "domain": domain,
                "name": name, "world_tick": world_tick,
                "context": getattr(action, "context", None),
                "operational_object": getattr(action, "operational_object", None),
                "duration_ticks": getattr(action, "duration_ticks", 1),
                "outcome_code": outcome_code,
                "outcome_status": "completed",
                "npc_action_total": actor["total_actions"],
                "domain_action_total": counts[domain],
                "outcome_ref": f"npc-game-action:{npc_ref}:{action_id}:{world_tick}",
            }
            actor["last_action"] = action_id
            actor["last_action_tick"] = world_tick
            actor["history"].append(result)
            del actor["history"][:-self._max_history]
            self._idempotency[key] = result
            return dict(result)

    def snapshot(self, npc_ref: str) -> dict[str, Any] | None:
        with self._lock:
            actor = self._actors.get(npc_ref)
            if actor is None:
                return None
            return {
                **{k: v for k, v in actor.items() if k != "history"},
                "domain_counts": dict(actor["domain_counts"]),
                "history": tuple(dict(item) for item in actor["history"]),
            }


class NPCActionGameExecutor:
    """One executor for both 2,000-action catalogues."""

    def __init__(self, store: Any):
        if not callable(getattr(store, "record_action", None)):
            raise TypeError("game state store must implement record_action")
        self.store = store

    def execute(self, npc_ref: str, action: Any, world_tick: int) -> HandlerReceipt:
        try:
            result = self.store.record_action(npc_ref, action, world_tick)
            if not isinstance(result, Mapping) or not result.get("outcome_ref"):
                return HandlerReceipt(False, error_code="npc_game_action_invalid_outcome",
                                      retryable=False)
            return HandlerReceipt(True, outcome_ref=str(result["outcome_ref"]))
        except PermissionError:
            return HandlerReceipt(False, error_code="npc_game_actor_disabled", retryable=False)
        except Exception:
            return HandlerReceipt(False, error_code="npc_game_action_record_failed", retryable=False)


class NPCActionGameDomainHandler:
    """Reusable game handler with optional canonical domain-system delegation."""

    def __init__(self, domain: str, store: Any, specialist: Any = None):
        if not isinstance(domain, str) or not domain.strip():
            raise ValueError("domain is required")
        self.domain = domain
        self.store = store
        self.specialist = specialist
        definitions = tuple(item for item in NPC_ACTION_EXTENSIONS if item.domain == domain)
        if len(definitions) != 100:
            raise ValueError(f"unknown or incomplete NPC action domain: {domain}")
        self._definitions = definitions
        self._by_base_action = {item.base_action: item for item in definitions}
        self._eligibility_requirement = definitions[0].prerequisites[0]
        self.outcome_handler = definitions[0].outcome_handler
        if specialist is not None:
            specialist_outcome = getattr(specialist, "outcome_handler", None)
            if specialist_outcome != self.outcome_handler:
                raise ValueError(f"specialist outcome contract does not match {domain}")
        if domain == "police_patrol" and specialist is not None:
            self._specialist_actions = frozenset(getattr(specialist, "ACTIVITY_TYPES", {}))
        elif domain == "police_response" and specialist is not None:
            action_name = getattr(specialist, "ACTION_NAME", None)
            self._specialist_actions = frozenset((action_name,)) if action_name else frozenset()
        else:
            self._specialist_actions = frozenset()

    @staticmethod
    def _eligible_role(subject: Any, roles: tuple[str, ...]) -> bool:
        return bool(set(getattr(subject, "eligible_roles", ())) & set(roles))

    def check(self, subject: Any, world_tick: int, requirement: str) -> bool:
        if type(world_tick) is not int or world_tick < 0:
            return False
        npc_ref = getattr(subject, "npc_ref", None)
        if not isinstance(npc_ref, str) or not self.store.is_actor_enabled(npc_ref):
            return False
        if requirement == self._eligibility_requirement:
            active = tuple(item for item in self._definitions
                           if item.runtime_status == "implemented")
            if not active or not any(self._eligible_role(subject, item.eligible_roles)
                                     for item in active):
                return False
            return (self.specialist.check(subject, world_tick, requirement) is True
                    if self.specialist is not None else False)
        prefix = f"action:{self.domain}:"
        if requirement.startswith(prefix):
            base_action = requirement[len(prefix):]
            definition = self._by_base_action.get(base_action)
            if (not definition or definition.runtime_status != "implemented"
                    or not self._eligible_role(subject, definition.eligible_roles)
                    or self.specialist is None
                    or base_action not in self._specialist_actions):
                return False
            return self.specialist.check(subject, world_tick, requirement) is True
        return False

    def execute(self, npc_ref: str, action: NPCActionExtensionDefinition,
                world_tick: int) -> HandlerReceipt:
        if not isinstance(action, NPCActionExtensionDefinition) or action.domain != self.domain:
            return HandlerReceipt(False, error_code="npc_game_action_domain_mismatch",
                                  retryable=False)
        if (action.runtime_status != "implemented" or self.specialist is None
                or action.base_action not in self._specialist_actions):
            return HandlerReceipt(False, error_code="npc_action_canonical_owner_unavailable",
                                  retryable=False)
        return self.specialist.execute(npc_ref, action, world_tick)


def build_npc_action_game_domain_handlers(
    store: Any, *, specialists: Mapping[str, Any] | None = None,
) -> dict[str, NPCActionGameDomainHandler]:
    """Create twenty reusable adapters, delegating supported actions to owners."""
    domains = tuple(dict.fromkeys(item.domain for item in NPC_ACTION_EXTENSIONS))
    specialists = specialists or {}
    unknown = set(specialists) - set(domains)
    if unknown:
        raise ValueError(f"unknown NPC action specialist domains: {', '.join(sorted(unknown))}")
    return {
        domain: NPCActionGameDomainHandler(domain, store, specialists.get(domain))
        for domain in domains
    }


def validate_all_npc_game_action_ids() -> None:
    """Guard the complete 4,000-action game catalogue."""
    base_ids = tuple(item.action_id for item in NPC_ACTIONS)
    extension_ids = tuple(item.action_id for item in NPC_ACTION_EXTENSIONS)
    all_ids = base_ids + extension_ids
    if len(base_ids) != 2000 or len(extension_ids) != 2000:
        raise ValueError("Saltwater must expose 2,000 base and 2,000 extension NPC actions")
    if len(set(all_ids)) != 4000:
        raise ValueError("Saltwater NPC action IDs must be unique across both catalogues")
    if all_ids[0] != "NPC-ACT-0001" or all_ids[-1] != "NPC-ACT-4000":
        raise ValueError("Saltwater NPC action IDs must span NPC-ACT-0001 through NPC-ACT-4000")


def build_npc_action_game_supervisor(
    event_engine: Any,
    npc_provider: Any,
    store: Any,
    *,
    max_npcs_per_cycle: int = 25,
    subject_resolver: Any = None,
    base_action_prerequisite_check: Any = None,
    base_action_executor: Any = None,
    bp03_sleep_cycle_handler: Any = None,
):
    """Compose the shared supervisor without inventing base-action outcomes.

    The base catalogue is descriptive until trusted owner-domain prerequisite
    and execution callbacks are supplied. The extension catalogue remains
    routed only through its registered canonical specialists. An in-memory
    activity counter is never accepted as proof of a domain outcome.
    """
    from runtime.npc_action_domain_handlers import NPCActionExtensionRouter
    from runtime.npc_action_supervisor import NPCActionSupervisor

    if not callable(npc_provider):
        raise TypeError("npc_provider must be callable")
    if bp03_sleep_cycle_handler is not None:
        if base_action_prerequisite_check is not None or base_action_executor is not None:
            raise TypeError("BP03 sleep-cycle handler cannot be combined with separate base-action callbacks")
        base_action_prerequisite_check = getattr(bp03_sleep_cycle_handler, "check", None)
        base_action_executor = getattr(bp03_sleep_cycle_handler, "execute", None)
        if not callable(base_action_prerequisite_check) or not callable(base_action_executor):
            raise TypeError("BP03 sleep-cycle handler must implement trusted check and execute methods")
    if (base_action_prerequisite_check is None) != (base_action_executor is None):
        raise TypeError("base actions require both owner prerequisite and execution callbacks")
    if base_action_prerequisite_check is not None and (
        not callable(base_action_prerequisite_check) or not callable(base_action_executor)
    ):
        raise TypeError("base action owner callbacks must be callable")
    router = NPCActionExtensionRouter(build_npc_action_game_domain_handlers(store))

    return NPCActionSupervisor(
        event_engine,
        npc_provider,
        base_action_prerequisite_check,
        base_action_executor,
        max_npcs_per_cycle=max_npcs_per_cycle,
        subject_resolver=subject_resolver,
        extension_action_catalogue=NPC_ACTION_EXTENSIONS,
        extension_prerequisite_check=router.check,
        extension_action_executor=router.execute,
    )
