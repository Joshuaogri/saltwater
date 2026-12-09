"""Durable BP16 NPC Director task-result submission."""
from __future__ import annotations

from typing import Any, Callable, Mapping

from runtime.bp16_access import require_investigation_access, require_source_read
from runtime.bp16_investigation import record_npc_task_result, restore_investigation
from runtime.bp16_npc_readiness import (
    PostgresBP16NPCReadinessReader,
    require_bp06_bp08_npc_readiness,
)
from runtime.postgres_investigation_port import PostgresInvestigationPort


class BP16NPCTaskResultError(RuntimeError):
    pass


class PostgresBP16NPCTaskResultService:
    """Validate current NPC identity/readiness and durably append its task result."""

    def __init__(
        self,
        port: PostgresInvestigationPort,
        readiness: PostgresBP16NPCReadinessReader,
        access_policy: Any,
        authority_resolver: Any,
        director_context: Callable[[str, str, int], Mapping[str, Any]],
    ):
        if not callable(getattr(port, "get_versioned", None)) or not callable(getattr(port, "save", None)):
            raise TypeError("a durable BP16 investigation port is required")
        if not callable(getattr(readiness, "read", None)):
            raise TypeError("a BP06/BP08 readiness reader is required")
        if not callable(getattr(authority_resolver, "require_authority", None)):
            raise TypeError("a durable BP30 authority resolver is required")
        if not callable(director_context):
            raise TypeError("NPC Director context provider is required")
        self._port = port
        self._readiness = readiness
        self._access = access_policy
        self._authority = authority_resolver
        self._director_context = director_context

    def _replay(
        self, investigation_id: str, task_id: str, *,
        npc_ref: str, world_tick: int, reason: str, event_id: str,
        idempotency_key: str, expected_kind: str, expected_status: str,
        result_category: str | None = None,
        result_summary: str | None = None,
        result_source_refs: tuple[str, ...] = (),
    ) -> dict | None:
        prior = self._port.find_idempotent_snapshot(investigation_id, idempotency_key)
        if prior is None:
            return None
        inv = restore_investigation(prior["snapshot"])
        event = next((item for item in inv.events if item.event_id == event_id), None)
        task = next((item for item in inv.tasks if item.task_id == task_id), None)
        if (
            prior["actor_ref"] != npc_ref
            or prior["effective_tick"] != world_tick
            or prior["reason"] != reason
            or event is None
            or event.kind != expected_kind
            or event.actor_ref != npc_ref
            or event.tick != world_tick
            or event.reason != reason
            or event.subject_ref != task_id
            or task is None
            or task.owner_ref != npc_ref
            or task.status != expected_status
        ):
            raise BP16NPCTaskResultError("BP16 NPC task idempotency key conflicts with the original action")
        if expected_kind == "NPC_TASK_RESULT_RECORDED" and (
            task.result_category != result_category
            or task.result_summary != result_summary
            or event.source_refs != tuple(result_source_refs)
        ):
            raise BP16NPCTaskResultError("BP16 NPC task-result replay differs from the original outcome")
        return {
            "investigation_id": investigation_id,
            "task_id": task_id,
            "npc_ref": npc_ref,
            "personnel_id": task.owner_ref,
            "result_category": task.result_category,
            "readiness_tick": world_tick,
            "record_version": prior["record_version"],
            "replayed": True,
        }

    def start_task(
        self, investigation_id: str, task_id: str, *, npc_ref: str,
        personnel_id: str, authority_ref: str, world_tick: int,
        reason: str, event_id: str, idempotency_key: str,
        simulation_paused: bool,
    ) -> dict:
        if simulation_paused:
            raise PermissionError("BP16 NPC task start is blocked while simulation is paused")
        if not isinstance(npc_ref, str) or not npc_ref.startswith("npc-director:"):
            raise PermissionError("only the assigned NPC Director actor can start investigative work")
        require_investigation_access(
            self._access, actor_ref=npc_ref, action="write",
            investigation_id=investigation_id, purpose="start_npc_task",
        )
        replay = self._replay(
            investigation_id, task_id, npc_ref=npc_ref, world_tick=world_tick,
            reason=reason, event_id=event_id, idempotency_key=idempotency_key,
            expected_kind="TASK_IN_PROGRESS", expected_status="IN_PROGRESS",
        )
        if replay is not None:
            self._authority.require_authority(
                authority_ref=authority_ref, actor_ref=npc_ref,
                action="investigative_task_start",
                scope_ref=f"investigation:{investigation_id}",
                tick=world_tick, scope_kind="investigation",
            )
            replay["personnel_id"] = personnel_id
            return replay
        versioned = self._port.get_versioned(investigation_id)
        if versioned is None:
            raise BP16NPCTaskResultError("investigation not found")
        inv, record_version = versioned
        task = next((item for item in inv.tasks if item.task_id == task_id), None)
        if task is None:
            raise BP16NPCTaskResultError("investigative task not found")
        if task.owner_ref != npc_ref or task.status != "ASSIGNED":
            raise PermissionError("NPC task start requires this NPC to own an assigned task")
        self._authority.require_authority(
            authority_ref=authority_ref, actor_ref=npc_ref,
            action="investigative_task_start",
            scope_ref=f"investigation:{investigation_id}",
            tick=world_tick, scope_kind="investigation",
        )
        readiness = require_bp06_bp08_npc_readiness(
            self._readiness, personnel_id, world_tick=world_tick
        )
        context = self._director_context(investigation_id, npc_ref, world_tick)
        if not isinstance(context, Mapping):
            raise BP16NPCTaskResultError("NPC Director context is unavailable")
        if context.get("personnel_id") != personnel_id:
            raise BP16NPCTaskResultError("NPC Director identity does not match BP06 personnel")
        if context.get("simulation_paused") is not False:
            raise PermissionError("NPC Director context reports paused or unknown simulation state")
        capabilities = tuple(context.get("capabilities", ()))
        authorities = tuple(context.get("authorities", ()))
        known_source_refs = tuple(context.get("known_source_refs", ()))
        if not all(isinstance(x, str) and x for x in (*capabilities, *authorities, *known_source_refs)):
            raise BP16NPCTaskResultError("NPC Director capability, authority and knowledge context is invalid")
        from runtime.bp16_investigation import npc_task_eligibility, update_task
        eligible, explanation = npc_task_eligibility(
            task, npc_ref=npc_ref, capabilities=capabilities,
            authorities=authorities, known_source_refs=known_source_refs,
            available=readiness.eligible, simulation_paused=False,
        )
        if not eligible:
            raise PermissionError(explanation)
        changed = update_task(
            inv, task_id=task_id, new_status="IN_PROGRESS",
            actor_ref=npc_ref, tick=world_tick, reason=reason, event_id=event_id,
        )
        saved = self._port.save(
            changed, expected_version=record_version, actor_ref=npc_ref,
            tick=world_tick, reason=reason, idempotency_key=idempotency_key,
        )
        return {
            "investigation_id": investigation_id, "task_id": task_id,
            "npc_ref": npc_ref, "personnel_id": personnel_id,
            "readiness_tick": readiness.world_tick,
            "record_version": saved["record_version"],
            "replayed": saved["replayed"],
        }

    def record_result(
        self,
        investigation_id: str,
        task_id: str,
        *,
        npc_ref: str,
        personnel_id: str,
        authority_ref: str,
        world_tick: int,
        result_category: str,
        result_summary: str,
        result_source_refs: tuple[str, ...],
        reason: str,
        event_id: str,
        idempotency_key: str,
        simulation_paused: bool,
    ) -> dict:
        if simulation_paused:
            raise PermissionError("BP16 NPC task results are blocked while simulation is paused")
        if not isinstance(npc_ref, str) or not npc_ref.startswith("npc-director:"):
            raise PermissionError("only the assigned NPC Director actor can submit an NPC task result")
        # BP42 must deny before any investigation, roster, Director or BP30 lookup.
        require_investigation_access(
            self._access, actor_ref=npc_ref, action="write",
            investigation_id=investigation_id, purpose="record_npc_task_result",
        )
        if (not isinstance(result_source_refs, tuple)
                or any(not isinstance(ref, str) or not ref.strip()
                       for ref in result_source_refs)
                or len(result_source_refs) != len(set(result_source_refs))):
            raise BP16NPCTaskResultError(
                "NPC task result source references must be unique non-empty strings"
            )
        for source_ref in result_source_refs:
            require_source_read(
                self._access, actor_ref=npc_ref, source_ref=source_ref,
                purpose="npc_task_result_source",
            )
        replay = self._replay(
            investigation_id, task_id, npc_ref=npc_ref, world_tick=world_tick,
            reason=reason, event_id=event_id, idempotency_key=idempotency_key,
            expected_kind="NPC_TASK_RESULT_RECORDED", expected_status="COMPLETED",
            result_category=result_category, result_summary=result_summary,
            result_source_refs=result_source_refs,
        )
        if replay is not None:
            self._authority.require_authority(
                authority_ref=authority_ref, actor_ref=npc_ref,
                action="investigative_task_result",
                scope_ref=f"investigation:{investigation_id}",
                tick=world_tick, scope_kind="investigation",
            )
            replay["personnel_id"] = personnel_id
            return replay
        versioned = self._port.get_versioned(investigation_id)
        if versioned is None:
            raise BP16NPCTaskResultError("investigation not found")
        inv, record_version = versioned
        task = next((item for item in inv.tasks if item.task_id == task_id), None)
        if task is None:
            raise BP16NPCTaskResultError("investigative task not found")
        if task.owner_ref != npc_ref or task.status != "IN_PROGRESS":
            raise PermissionError("NPC result requires this NPC to own an in-progress task")
        self._authority.require_authority(
            authority_ref=authority_ref, actor_ref=npc_ref,
            action="investigative_task_result",
            scope_ref=f"investigation:{investigation_id}",
            tick=world_tick, scope_kind="investigation",
        )

        readiness = require_bp06_bp08_npc_readiness(
            self._readiness, personnel_id, world_tick=world_tick
        )
        context = self._director_context(investigation_id, npc_ref, world_tick)
        if not isinstance(context, Mapping):
            raise BP16NPCTaskResultError("NPC Director context is unavailable")
        if context.get("personnel_id") != personnel_id:
            raise BP16NPCTaskResultError("NPC Director identity does not match BP06 personnel")
        if context.get("simulation_paused") is not False:
            raise PermissionError("NPC Director context reports paused or unknown simulation state")
        capabilities = tuple(context.get("capabilities", ()))
        authorities = tuple(context.get("authorities", ()))
        known_source_refs = tuple(context.get("known_source_refs", ()))
        if not all(isinstance(x, str) and x for x in (*capabilities, *authorities, *known_source_refs)):
            raise BP16NPCTaskResultError("NPC Director capability, authority and knowledge context is invalid")

        changed = record_npc_task_result(
            inv, task_id=task_id, npc_ref=npc_ref,
            capabilities=capabilities, authorities=authorities,
            known_source_refs=known_source_refs, available=readiness.eligible,
            simulation_paused=False, result_category=result_category,
            result_summary=result_summary, result_source_refs=result_source_refs,
            tick=world_tick, reason=reason, event_id=event_id,
            access_policy=self._access,
        )
        saved = self._port.save(
            changed, expected_version=record_version, actor_ref=npc_ref,
            tick=world_tick, reason=reason, idempotency_key=idempotency_key,
        )
        return {
            "investigation_id": investigation_id,
            "task_id": task_id,
            "npc_ref": npc_ref,
            "personnel_id": personnel_id,
            "result_category": result_category,
            "readiness_tick": readiness.world_tick,
            "record_version": saved["record_version"],
            "replayed": saved["replayed"],
        }
