"""Bounded NPC action selection and event intake for the shared Simulation Director.

This layer selects catalogue actions only when an owner-supplied prerequisite
check confirms eligibility. The registered executor remains responsible for
rechecking conditions and committing the real domain outcome.
"""
from __future__ import annotations

from dataclasses import dataclass
from hashlib import sha256
from typing import Callable, Iterable

from runtime.event_engine import (
    EventEngine, EventWork, EventWorkDefinition, HandlerReceipt, HandlerSpec,
)
from runtime.npc_action_catalogue import NPCActionDefinition, actions_for_role
from runtime.npc_action_extension_catalogue import (
    NPCActionExtensionDefinition,
)


@dataclass(frozen=True, slots=True)
class NPCActionSubject:
    npc_ref: str
    role: str
    additional_roles: tuple[str, ...] = ()

    @property
    def eligible_roles(self) -> tuple[str, ...]:
        return tuple(dict.fromkeys((self.role, *self.additional_roles)))


@dataclass(frozen=True, slots=True)
class NPCActionCycleResult:
    world_tick: int
    considered_npcs: int
    eligible_npcs: int
    actions_queued: int
    event_ids: tuple[int, ...]


class NPCActionSupervisor:
    """Choose at most one eligible action per supplied NPC in each bounded cycle."""

    OWNER_DOMAIN = "npc_actions"
    HANDLER_KEY = "npc.actions.execute"
    EVENT_CODE = "NPC_ACTION_REQUESTED"

    def __init__(
        self,
        event_engine: EventEngine,
        npc_provider: Callable[[int], Iterable[NPCActionSubject]],
        prerequisite_check: Callable[[NPCActionSubject, int, str], bool] | None,
        action_executor: Callable[[str, NPCActionDefinition, int], HandlerReceipt] | None,
        *,
        max_npcs_per_cycle: int = 25,
        subject_resolver: Callable[[str, int], NPCActionSubject | None] | None = None,
        extension_action_catalogue: Iterable[NPCActionExtensionDefinition] = (),
        extension_prerequisite_check: Callable[[NPCActionSubject, int, str], bool] | None = None,
        extension_action_executor: Callable[[str, NPCActionExtensionDefinition, int], HandlerReceipt] | None = None,
    ) -> None:
        if event_engine is None or not callable(getattr(event_engine, "register", None)):
            raise TypeError("an EventEngine is required")
        if not callable(npc_provider):
            raise TypeError("NPC provider is required")
        if subject_resolver is not None and not callable(subject_resolver):
            raise TypeError("subject_resolver must be callable")
        if type(max_npcs_per_cycle) is not int or not 1 <= max_npcs_per_cycle <= 100:
            raise ValueError("max_npcs_per_cycle must be from 1 to 100")
        self.event_engine = event_engine
        self.npc_provider = npc_provider
        self.prerequisite_check = prerequisite_check
        self.action_executor = action_executor
        self.max_npcs_per_cycle = max_npcs_per_cycle
        extension_actions = tuple(extension_action_catalogue)
        base_enabled = callable(prerequisite_check) and callable(action_executor)
        if (prerequisite_check is None) != (action_executor is None) or (
            prerequisite_check is not None and not base_enabled
        ):
            raise TypeError("legacy NPC actions require both trusted prerequisite and execution callbacks")
        if extension_actions and (not callable(extension_prerequisite_check) or not callable(extension_action_executor)):
            raise TypeError("extension actions require their own trusted prerequisite checker and executor")
        if not extension_actions and (extension_prerequisite_check is not None or extension_action_executor is not None):
            raise TypeError("extension prerequisite checker/executor require an extension catalogue")
        if not base_enabled and not extension_actions:
            raise TypeError("at least one NPC action catalogue with trusted execution callbacks is required")
        self.base_actions_enabled = base_enabled
        extension_ids = [item.action_id for item in extension_actions]
        if len(extension_ids) != len(set(extension_ids)):
            raise ValueError("extension action IDs must be unique")
        self.subject_resolver = subject_resolver
        self.extension_action_catalogue = extension_actions
        self.extension_action_by_id = {item.action_id: item for item in extension_actions}
        extension_by_role = {}
        for item in extension_actions:
            for role in item.eligible_roles:
                extension_by_role.setdefault(role, []).append(item)
        self._extension_actions_by_role = {
            role: tuple(items) for role, items in extension_by_role.items()
        }
        self.extension_prerequisite_check = extension_prerequisite_check
        self.extension_action_executor = extension_action_executor
        self._subjects_by_ref: dict[str, NPCActionSubject] = {}
        self.event_engine.register(HandlerSpec(
            owner_domain=self.OWNER_DOMAIN,
            handler_key=self.HANDLER_KEY,
            handler_version=1,
            event_codes=frozenset({self.EVENT_CODE}),
            schema_versions=frozenset({1}),
            permission_action="npc.action.execute",
            handle=self._handle_action,
        ))

    def _handle_action(self, work: EventWork, world_tick: int) -> HandlerReceipt:
        if not work.actor_ref or not work.source_ref:
            return HandlerReceipt(False, error_code="invalid_action_reference",
                                  retry_after_tick=world_tick, retryable=False)
        from runtime.npc_action_catalogue import NPC_ACTION_BY_ID
        action = NPC_ACTION_BY_ID.get(work.source_ref)
        is_extension = False
        if action is None:
            action = self.extension_action_by_id.get(work.source_ref)
            is_extension = action is not None
        if action is None:
            return HandlerReceipt(False, error_code="unknown_action_id",
                                  retry_after_tick=world_tick, retryable=False)
        if is_extension and action.runtime_status != "implemented":
            return HandlerReceipt(False, error_code="npc_action_not_implemented",
                                  retry_after_tick=world_tick, retryable=False)
        subject = (
            self.subject_resolver(work.actor_ref, world_tick)
            if self.subject_resolver is not None
            else self._subjects_by_ref.get(work.actor_ref)
        )
        if subject is None or subject.npc_ref != work.actor_ref:
            return HandlerReceipt(False, error_code="npc_subject_unavailable",
                                  retry_after_tick=world_tick, retryable=False)
        if not is_extension and not self.base_actions_enabled:
            return HandlerReceipt(False, error_code="legacy_npc_action_executor_unavailable",
                                  retry_after_tick=world_tick, retryable=False)
        if not set(action.eligible_roles).intersection(subject.eligible_roles):
            return HandlerReceipt(False, error_code="npc_action_role_changed",
                                  retry_after_tick=world_tick, retryable=False)
        # Recheck at execution: queued work cannot outlive its conditions.
        prerequisite_check = self.extension_prerequisite_check if is_extension else self.prerequisite_check
        if not all(prerequisite_check(subject, world_tick, requirement) is True
                   for requirement in action.prerequisites):
            return HandlerReceipt(False, error_code="npc_action_prerequisite_changed",
                                  retry_after_tick=world_tick, retryable=False)
        executor = self.extension_action_executor if is_extension else self.action_executor
        return executor(work.actor_ref, action, world_tick)

    def run_cycle(self, *, world_tick: int) -> NPCActionCycleResult:
        if type(world_tick) is not int or world_tick < 0:
            raise ValueError("world_tick must be a non-negative integer")
        all_subjects = tuple(self.npc_provider(world_tick))
        if all_subjects:
            # Never duplicate NPCs when the population is smaller than the
            # configured cycle budget. Otherwise rotate a fixed-size window.
            count = min(self.max_npcs_per_cycle, len(all_subjects))
            start = (world_tick * self.max_npcs_per_cycle) % len(all_subjects)
            stop = start + count
            subjects = (all_subjects[start:stop] if stop <= len(all_subjects)
                        else all_subjects[start:] + all_subjects[:stop - len(all_subjects)])
        else:
            subjects = ()
        queued = []
        eligible_count = 0
        for subject in subjects:
            if (not isinstance(subject, NPCActionSubject) or not subject.npc_ref
                    or not subject.role):
                raise ValueError("NPC provider returned an invalid subject")
            self._subjects_by_ref[subject.npc_ref] = subject
            candidates = ({
                action.action_id: (action, False)
                for role in subject.eligible_roles
                for action in actions_for_role(role)
            } if self.base_actions_enabled else {})
            candidates.update({
                action.action_id: (action, True)
                for role in subject.eligible_roles
                for action in self._extension_actions_by_role.get(role, ())
                if action.runtime_status == "implemented"
            })
            eligible = tuple(
                pair for pair in candidates.values()
                if all((self.extension_prerequisite_check if pair[1] else self.prerequisite_check)(
                    subject, world_tick, requirement
                ) is True for requirement in pair[0].prerequisites)
            )
            if not eligible:
                continue
            eligible_count += 1
            # Stable across process restarts; varies by NPC and committed world tick.
            digest = sha256(f"{subject.npc_ref}:{world_tick}".encode("utf-8")).digest()
            action, is_extension = eligible[int.from_bytes(digest[:8], "big") % len(eligible)]
            key_digest = sha256(
                f"{subject.npc_ref}:{action.action_id}:{world_tick}".encode("utf-8")
            ).hexdigest()
            event_id = self.event_engine.submit(EventWorkDefinition(
                event_code=self.EVENT_CODE,
                owner_domain=self.OWNER_DOMAIN,
                handler_key=self.HANDLER_KEY,
                handler_version=1,
                schema_version=1,
                # Catalogue duration is elapsed simulation time, not a label.
                # The shared event engine dispatches the completion only when due.
                due_tick=world_tick + action.duration_ticks,
                idempotency_key=f"npc-action:{key_digest}",
                actor_ref=subject.npc_ref,
                source_division="npc_action_catalogue",
                source_ref=action.action_id,
                priority=0,
                max_attempts=3,
            ))
            queued.append(event_id)
        return NPCActionCycleResult(
            world_tick=world_tick,
            considered_npcs=len(subjects),
            eligible_npcs=eligible_count,
            actions_queued=len(queued),
            event_ids=tuple(queued),
        )
