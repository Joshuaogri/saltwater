"""Database-backed, fail-closed BP16 NPC Director proposal providers.

The Director may assign only explicitly rostered investigation-team members,
using their recorded capabilities/authorities and a live BP30 decision. This
initial adapter deliberately excludes tasks requiring source knowledge or
assets until their owner-scoped readers are connected. It never fabricates a
task result.
"""
from __future__ import annotations

import hashlib
import json
from dataclasses import replace
from typing import Any, Callable, Mapping

from runtime.bp16_investigation import (
    Investigation,
    InvestigationTask,
    npc_task_eligibility,
    restore_investigation,
)


class BP16NPCDirectorProviderError(RuntimeError):
    """Trusted BP16 NPC Director source records could not be read safely."""


class PostgresBP16NPCDirectorProviders:
    """Read-only proposal/context providers consumed by the BP16 supervisor."""

    _PRIORITY = {"URGENT": 0, "HIGH": 1, "NORMAL": 2, "LOW": 3}

    def __init__(
        self,
        connect: Callable[[], Any],
        *,
        director_actor_ref: str = "npc-director:main",
    ) -> None:
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        if (not isinstance(director_actor_ref, str)
                or not director_actor_ref.startswith("npc-director:")
                or not director_actor_ref[13:].strip()):
            raise ValueError("a canonical NPC Director actor reference is required")
        self._connect = connect
        self.director_actor_ref = director_actor_ref

    @staticmethod
    def _stable_token(*parts: str) -> str:
        encoded = "|".join(parts).encode("utf-8")
        return hashlib.sha256(encoded).hexdigest()

    @staticmethod
    def _strings(value: Any) -> tuple[str, ...]:
        if not isinstance(value, (tuple, list)):
            return ()
        values = tuple(value)
        if any(not isinstance(item, str) or not item.strip() for item in values):
            return ()
        return tuple(dict.fromkeys(item.strip() for item in values))

    def _world_is_active(self, world_tick: int) -> bool:
        if type(world_tick) is not int or world_tick < 0:
            raise ValueError("world_tick must be a non-negative integer")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT world_tick,state,player_present "
                        "FROM sw_runtime.state WHERE singleton=1"
                    )
                    row = cur.fetchone()
        except Exception as exc:
            raise BP16NPCDirectorProviderError(
                "BP16 simulation state could not be read"
            ) from exc
        return bool(
            row is not None
            and int(row[0]) == world_tick
            and int(row[1]) == 2
            and row[2] is True
        )

    def _investigations(self) -> tuple[Investigation, ...]:
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT snapshot
                        FROM sw_police.investigation_record
                        WHERE investigation_state IN ('OPEN','ACTIVE')
                        ORDER BY last_event_tick,investigation_id
                        """
                    )
                    rows = cur.fetchall()
            investigations = []
            for (snapshot,) in rows:
                if isinstance(snapshot, str):
                    snapshot = json.loads(snapshot)
                investigations.append(restore_investigation(snapshot))
            return tuple(investigations)
        except Exception as exc:
            raise BP16NPCDirectorProviderError(
                "BP16 investigation queue could not be read"
            ) from exc

    @classmethod
    def _team_members(cls, investigation: Investigation, world_tick: int):
        members = []
        for item in investigation.items:
            if item.kind != "TEAM_MEMBER" or item.status != "ACTIVE":
                continue
            attributes = dict(item.attributes)
            member_ref = attributes.get("member_ref")
            if (not isinstance(member_ref, str)
                    or not member_ref.startswith("npc-director:")
                    or not member_ref[13:].strip()):
                continue
            effective_from = attributes.get("effective_from_tick", item.created_tick)
            effective_to = attributes.get("effective_to_tick")
            if type(effective_from) is not int or effective_from > world_tick:
                continue
            if effective_to is not None and (
                type(effective_to) is not int or world_tick >= effective_to
            ):
                continue
            capabilities = cls._strings(attributes.get("capabilities", ()))
            authorities = cls._strings(attributes.get("authorities", ()))
            members.append({
                "npc_ref": member_ref,
                "capabilities": capabilities,
                "authorities": authorities,
            })
        return tuple(sorted(members, key=lambda item: item["npc_ref"]))

    def _personnel_identity(self, npc_ref: str, world_tick: int):
        # The NPC team-member suffix is the canonical BP06 service number.
        service_number = npc_ref.removeprefix("npc-director:")
        if not service_number or service_number == npc_ref:
            return None
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT personnel_id,person_id
                        FROM sw_police.personnel_service_current
                        WHERE service_number=%s
                          AND current_tick=%s
                          AND dossier_state='serving'
                          AND identity_link_state='verified'
                          AND service_state='active'
                          AND active_police_service IS TRUE
                        """,
                        (service_number, world_tick),
                    )
                    rows = cur.fetchall()
        except Exception as exc:
            raise BP16NPCDirectorProviderError(
                "BP06 NPC personnel identity could not be read"
            ) from exc
        if len(rows) != 1:
            return None
        return str(rows[0][0]), int(rows[0][1])

    def _context_for_member(
        self,
        investigation: Investigation,
        npc_ref: str,
        world_tick: int,
    ) -> Mapping[str, Any] | None:
        member = next(
            (item for item in self._team_members(investigation, world_tick)
             if item["npc_ref"] == npc_ref),
            None,
        )
        if member is None:
            return None
        identity = self._personnel_identity(npc_ref, world_tick)
        if identity is None:
            return None
        personnel_id, _person_id = identity
        # No knowledge is inferred from an assignment. Tasks with knowledge_refs
        # are excluded until the BP14/BP42 owner-backed knowledge projection is wired.
        return {
            "personnel_id": personnel_id,
            "capabilities": member["capabilities"],
            "authorities": member["authorities"],
            "known_source_refs": (),
            "simulation_paused": False,
            "bp09_session_id": None,
            "bp09_principal_id": None,
        }

    def director_context(
        self, investigation_id: str, npc_ref: str, world_tick: int
    ) -> Mapping[str, Any] | None:
        if not self._world_is_active(world_tick):
            return None
        investigation = next(
            (item for item in self._investigations()
             if item.investigation_id == investigation_id),
            None,
        )
        if investigation is None:
            return None
        return self._context_for_member(investigation, npc_ref, world_tick)

    def _authority_ref(
        self, actor_ref: str, action: str, investigation_id: str, world_tick: int
    ) -> str | None:
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT decision_id
                        FROM sw_governance.bp30_authorised_decision_refs(
                          %s,%s,'investigation',%s,%s
                        )
                        ORDER BY decision_id
                        LIMIT 1
                        """,
                        (
                            actor_ref, action,
                            f"investigation:{investigation_id}", world_tick,
                        ),
                    )
                    row = cur.fetchone()
            return str(row[0]) if row and row[0] else None
        except Exception:
            # Missing BP30 reader, missing decision or denied scope all fail closed.
            return None

    @staticmethod
    def _dependencies_complete(task: InvestigationTask, investigation: Investigation) -> bool:
        states = {item.task_id: item.status for item in investigation.tasks}
        return all(states.get(dependency) == "COMPLETED" for dependency in task.dependencies)

    @classmethod
    def _task_order(cls, task: InvestigationTask):
        return (
            cls._PRIORITY.get(task.priority, 9),
            task.due_tick if task.due_tick is not None else 2**63 - 1,
            task.created_tick,
            task.task_id,
        )

    @staticmethod
    def _eligible(task: InvestigationTask, member: Mapping[str, Any], *, assigned: bool) -> bool:
        # No synthetic evidence or asset availability: these tasks wait for their
        # authoritative BP14/BP09 providers instead of being partially assigned.
        if task.knowledge_refs or task.required_asset_refs:
            return False
        candidate = (
            replace(task, status="ASSIGNED", owner_ref=member["npc_ref"])
            if assigned else task
        )
        if not assigned and (
            candidate.status != "ASSIGNED"
            or candidate.owner_ref != member["npc_ref"]
        ):
            return False
        eligible, _reason = npc_task_eligibility(
            candidate,
            npc_ref=member["npc_ref"],
            capabilities=member["capabilities"],
            authorities=member["authorities"],
            known_source_refs=(),
            available=True,
            simulation_paused=False,
        )
        return eligible

    def next_assignment(self, world_tick: int) -> Mapping[str, Any] | None:
        if not self._world_is_active(world_tick):
            return None
        for investigation in self._investigations():
            members = self._team_members(investigation, world_tick)
            if not members:
                continue
            for task in sorted(
                (item for item in investigation.tasks if item.status in {"OPEN", "BLOCKED"}),
                key=self._task_order,
            ):
                if not self._dependencies_complete(task, investigation):
                    continue
                for member in members:
                    if not self._eligible(task, member, assigned=True):
                        continue
                    identity = self._personnel_identity(member["npc_ref"], world_tick)
                    if identity is None:
                        continue
                    authority_ref = self._authority_ref(
                        self.director_actor_ref, "investigative_task_assignment",
                        investigation.investigation_id, world_tick,
                    )
                    if authority_ref is None:
                        continue
                    token = self._stable_token(
                        investigation.investigation_id, task.task_id,
                        member["npc_ref"], str(world_tick), "assignment",
                    )
                    return {
                        "investigation_id": investigation.investigation_id,
                        "task_id": task.task_id,
                        "npc_ref": member["npc_ref"],
                        "personnel_id": identity[0],
                        "actor_ref": self.director_actor_ref,
                        "authority_ref": authority_ref,
                        "reason": "NPC Director assigned an eligible, explicitly rostered investigation-team member.",
                        "event_id": f"BP16-NPC-ASSIGN-{token[:32]}",
                        "idempotency_key": f"bp16-npc-assign:{token}",
                        "simulation_paused": False,
                        "asset_reservations": (),
                    }
        return None

    def next_task_action(self, world_tick: int) -> Mapping[str, Any] | None:
        if not self._world_is_active(world_tick):
            return None
        for investigation in self._investigations():
            members = self._team_members(investigation, world_tick)
            for task in sorted(
                (item for item in investigation.tasks if item.status == "ASSIGNED"),
                key=self._task_order,
            ):
                member = next(
                    (item for item in members if item["npc_ref"] == task.owner_ref),
                    None,
                )
                if member is None or not self._eligible(task, member, assigned=False):
                    continue
                if not self._dependencies_complete(task, investigation):
                    continue
                identity = self._personnel_identity(member["npc_ref"], world_tick)
                if identity is None:
                    continue
                authority_ref = self._authority_ref(
                    member["npc_ref"], "investigative_task_start",
                    investigation.investigation_id, world_tick,
                )
                if authority_ref is None:
                    continue
                token = self._stable_token(
                    investigation.investigation_id, task.task_id,
                    member["npc_ref"], str(world_tick), "start",
                )
                return {
                    "action": "START_TASK",
                    "investigation_id": investigation.investigation_id,
                    "task_id": task.task_id,
                    "npc_ref": member["npc_ref"],
                    "personnel_id": identity[0],
                    "authority_ref": authority_ref,
                    "reason": "NPC Director started an assigned task after rechecking its recorded prerequisites.",
                    "event_id": f"BP16-NPC-START-{token[:32]}",
                    "idempotency_key": f"bp16-npc-start:{token}",
                    "simulation_paused": False,
                }
        # RECORD_RESULT is intentionally not synthesized. It requires a verified
        # result and source references from the relevant BP owner, not an NPC guess.
        return None
