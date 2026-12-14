"""Player-command/NPC-Director composition for BP16 assignment.

The NPC Director supplies its simulated knowledge and skill context. BP06/BP08
personnel and roster readiness is independently read from PostgreSQL and is
never caller-asserted.
"""
from __future__ import annotations

from typing import Any, Callable, Mapping

from runtime.bp16_investigation import assign_npc_task
from runtime.bp16_npc_readiness import (
    PostgresBP16NPCReadinessReader,
    require_bp06_bp08_npc_readiness,
)
from runtime.postgres_investigation_port import PostgresInvestigationPort
from runtime.bp16_access import require_investigation_access


class BP16NPCAssignmentError(RuntimeError):
    pass


class PostgresBP16NPCAssignmentService:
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

    def assign(
        self,
        investigation_id: str,
        task_id: str,
        *,
        npc_ref: str,
        personnel_id: str,
        actor_ref: str,
        authority_ref: str,
        world_tick: int,
        reason: str,
        event_id: str,
        idempotency_key: str,
        simulation_paused: bool,
    ) -> dict:
        if simulation_paused:
            raise PermissionError("BP16 NPC task assignment is blocked while simulation is paused")
        if not npc_ref.startswith("npc-director:"):
            raise PermissionError("only the NPC Director can assign NPC investigative work")
        # BP42 is the first protected-data boundary: deny before reading the
        # investigation, roster readiness, Director context or BP30 authority.
        require_investigation_access(
            self._access, actor_ref=actor_ref, action="write",
            investigation_id=investigation_id, purpose="npc_task_assignment",
        )
        versioned = self._port.get_versioned(investigation_id)
        if versioned is None:
            raise BP16NPCAssignmentError("investigation not found")
        inv, record_version = versioned
        task = next((item for item in inv.tasks if item.task_id == task_id), None)
        if task is None:
            raise BP16NPCAssignmentError("investigative task not found")

        # BP30 authority is checked at the mutation boundary, not merely recorded
        # as metadata on the task.
        self._authority.require_authority(
            authority_ref=authority_ref,
            actor_ref=actor_ref,
            action="investigative_task_assignment",
            scope_ref=f"investigation:{inv.investigation_id}",
            tick=world_tick,
            scope_kind="investigation",
        )
        readiness = require_bp06_bp08_npc_readiness(
            self._readiness, personnel_id, world_tick=world_tick
        )
        context = self._director_context(investigation_id, npc_ref, world_tick)
        if not isinstance(context, Mapping):
            raise BP16NPCAssignmentError("NPC Director context is unavailable")
        if context.get("personnel_id") != personnel_id:
            raise BP16NPCAssignmentError("NPC Director identity does not match BP06 personnel")
        if context.get("simulation_paused") is not False:
            raise PermissionError("NPC Director context reports paused or unknown simulation state")
        capabilities = tuple(context.get("capabilities", ()))
        authorities = tuple(context.get("authorities", ()))
        known_source_refs = tuple(context.get("known_source_refs", ()))
        if not all(isinstance(x, str) and x for x in (*capabilities, *authorities, *known_source_refs)):
            raise BP16NPCAssignmentError("NPC Director capability, authority and knowledge context is invalid")

        changed = assign_npc_task(
            inv, task_id=task_id, npc_ref=npc_ref,
            capabilities=capabilities, authorities=authorities,
            known_source_refs=known_source_refs, available=readiness.eligible,
            simulation_paused=False, access_policy=self._access,
            actor_ref=actor_ref, tick=world_tick, reason=reason, event_id=event_id,
        )
        saved = self._port.save(
            changed, expected_version=record_version, actor_ref=actor_ref,
            tick=world_tick, reason=reason, idempotency_key=idempotency_key,
        )
        return {
            "investigation_id": investigation_id,
            "task_id": task_id,
            "npc_ref": npc_ref,
            "personnel_id": personnel_id,
            "readiness_tick": readiness.world_tick,
            "bp06_personnel_state": readiness.personnel_state,
            "bp08_roster_state": readiness.roster_state,
            "record_version": saved["record_version"],
            "replayed": saved["replayed"],
        }
