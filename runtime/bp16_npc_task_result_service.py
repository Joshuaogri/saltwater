"""Durable BP16 NPC Director task-result submission."""
from __future__ import annotations

from typing import Any, Callable, Mapping

from runtime.bp16_access import require_investigation_access
from runtime.bp16_investigation import record_npc_task_result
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
            scope_ref=f"investigation:{inv.investigation_id}",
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
            authority_ref=authority_ref,
            actor_ref=npc_ref,
            action="investigative_task_result",
            scope_ref=f"investigation:{inv.investigation_id}",
            tick=world_tick,
            scope_kind="investigation",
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
