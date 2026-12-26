"""Durable BP16 NPC Director task-result submission."""
from __future__ import annotations

from dataclasses import replace
from typing import Any, Callable, Mapping
from uuid import UUID

from runtime.bp16_access import (require_investigation_access, require_source_read,
                                 require_resource_asset_read)
from runtime.bp16_investigation import record_npc_task_result, restore_investigation
from runtime.bp16_npc_readiness import (
    PostgresBP16NPCReadinessReader,
    require_bp06_bp08_npc_readiness,
)
from runtime.postgres_investigation_port import PostgresInvestigationPort


class BP16NPCTaskResultError(RuntimeError):
    pass


class PostgresBP16NPCTaskResultService:
    @staticmethod
    def _reservation_changes(task, supplied, *, world_tick: int) -> tuple[dict, ...]:
        if not task.required_asset_refs:
            if supplied or task.asset_reservation_refs or task.asset_reservation_changes:
                raise BP16NPCTaskResultError(
                    "task without asset requirements cannot carry reservation state"
                )
            return ()
        if not isinstance(supplied, tuple):
            raise BP16NPCTaskResultError(
                "asset-dependent task completion requires an explicit tuple of reservation changes"
            )
        reserved = dict(task.asset_reservation_refs)
        if (set(reserved) != set(task.required_asset_refs)
                or len(reserved) != len(task.asset_reservation_refs)
                or len(set(reserved.values())) != len(reserved)):
            raise BP16NPCTaskResultError(
                "task does not have a complete persisted BP09 reservation set"
            )
        rows = []
        seen = set()
        seen_reservations = set()
        seen_sources = set()
        seen_idempotency = set()
        for item in supplied:
            if not isinstance(item, Mapping):
                raise BP16NPCTaskResultError("each reservation change must be a mapping")
            asset_ref = item.get("asset_ref")
            if not isinstance(asset_ref, str) or not asset_ref.strip():
                raise BP16NPCTaskResultError("reservation change asset refs must be unique")
            asset_ref = asset_ref.strip()
            if asset_ref in seen:
                raise BP16NPCTaskResultError("reservation change asset refs must be unique")
            seen.add(asset_ref)
            reservation_id = item.get("reservation_id")
            if (not isinstance(reservation_id, str) or not reservation_id.strip()
                    or reservation_id != reserved.get(asset_ref)
                    or reservation_id in seen_reservations):
                raise BP16NPCTaskResultError(
                    "reservation change must identify the exact reservation stored on the task"
                )
            action = item.get("action")
            if not isinstance(action, str) or action not in {"release", "fulfil"}:
                raise BP16NPCTaskResultError("reservation action must be release or fulfil")
            fields = {
                "authority_ref": (1, 160), "bp09_decision_id": (1, 160),
                "reason": (10, 1000), "source_ref": (3, 200),
                "idempotency_key": (8, 180),
            }
            row = {"asset_ref": asset_ref, "reservation_id": reservation_id, "action": action}
            for field, (minimum, maximum) in fields.items():
                value = item.get(field)
                if (not isinstance(value, str) or len(value.strip()) < minimum
                        or len(value) > maximum):
                    raise BP16NPCTaskResultError(
                        f"reservation change {field} must be {minimum}-{maximum} characters"
                    )
                row[field] = value.strip()
            if row["source_ref"] in seen_sources or row["idempotency_key"] in seen_idempotency:
                raise BP16NPCTaskResultError(
                    "reservation change source and idempotency references must be unique"
                )
            seen_reservations.add(reservation_id)
            seen_sources.add(row["source_ref"])
            seen_idempotency.add(row["idempotency_key"])
            rows.append(row)
        if seen != set(task.required_asset_refs):
            raise BP16NPCTaskResultError(
                "reservation changes must cover every required asset exactly once"
            )
        return tuple(sorted(rows, key=lambda row: row["asset_ref"]))

    @staticmethod
    def _reservation_change_signature(rows) -> tuple[tuple[str, str, str, str, str, str, str, str], ...]:
        return tuple((row["asset_ref"], row["reservation_id"], row["action"],
                      row["authority_ref"], row["bp09_decision_id"], row["reason"],
                      row["source_ref"], row["idempotency_key"]) for row in rows)

    def _verify_asset_reservation_bindings(self, conn, investigation_id, task, rows, *,
                                           personnel_id, unit_id):
        if not unit_id:
            raise BP16NPCTaskResultError(
                "asset completion requires the assigned NPC's verified BP08 unit"
            )
        try:
            beneficiary_id = UUID(str(personnel_id))
        except (TypeError, ValueError, AttributeError) as exc:
            raise BP16NPCTaskResultError(
                "asset completion requires a canonical BP06 personnel ID"
            ) from exc
        expected = {row["reservation_id"]: row["asset_ref"] for row in rows}
        if len(expected) != len(rows):
            raise BP16NPCTaskResultError("asset completion reservation IDs must be unique")
        with conn.cursor() as cur:
            cur.execute(
                """SELECT reservation_id,asset_id,unit_id,reserved_for_personnel_id,
                          reservation_state,purpose
                   FROM sw_police.resource_asset_reservation
                   WHERE reservation_id = ANY(%s)
                   FOR SHARE""",
                (list(expected),),
            )
            found = cur.fetchall()
        by_id = {row[0]: row for row in found}
        if len(by_id) != len(expected) or set(by_id) != set(expected):
            raise BP16NPCTaskResultError(
                "BP09 reservation set changed before BP16 task result"
            )
        expected_purpose = f"BP16:{investigation_id}:{task.task_id}"
        for reservation_id, asset_ref in expected.items():
            row = by_id[reservation_id]
            if (row[1] != asset_ref or row[2] != unit_id
                    or row[3] != beneficiary_id or row[4] != "reserved"
                    or row[5] != expected_purpose):
                raise BP16NPCTaskResultError(
                    "BP09 reservation is not bound to this investigation, task, unit and personnel"
                )

    @staticmethod
    def _complete_bp09_reservations(conn, rows, *, bp09_session_id,
                                    bp09_principal_id, world_tick):
        try:
            session_id = UUID(str(bp09_session_id))
            principal_id = UUID(str(bp09_principal_id))
        except (TypeError, ValueError, AttributeError) as exc:
            raise BP16NPCTaskResultError(
                "BP09 reservation completion requires a trusted officer session and principal"
            ) from exc
        with conn.cursor() as cur:
            for row in rows:
                completion_kind = "fulfilled" if row["action"] == "fulfil" else "cancelled"
                cur.execute(
                    "SELECT sw_police.bp09_complete_asset_reservation(%s,%s,%s,%s,%s,%s,%s,%s,%s)",
                    (
                        session_id, principal_id, row["bp09_decision_id"], world_tick,
                        row["reservation_id"], completion_kind, row["reason"],
                        row["source_ref"], row["idempotency_key"],
                    ),
                )
                if cur.fetchone() is None:
                    raise BP16NPCTaskResultError(
                        "BP09 reservation completion writer returned no event"
                    )

    def _change_reservations_and_save(self, conn, changed, task, rows, *,
                                      investigation_id, actor_ref, personnel_id, unit_id,
                                      bp09_session_id, bp09_principal_id, world_tick,
                                      reason, idempotency_key, expected_version,
                                      authority_ref):
        self._verify_asset_reservation_bindings(
            conn, investigation_id, task, rows,
            personnel_id=personnel_id, unit_id=unit_id,
        )
        self._complete_bp09_reservations(
            conn, rows, bp09_session_id=bp09_session_id,
            bp09_principal_id=bp09_principal_id, world_tick=world_tick,
        )
        return self._port.save_in_transaction(
            conn, changed, expected_version=expected_version, actor_ref=actor_ref,
            authority_ref=authority_ref, tick=world_tick, reason=reason,
            idempotency_key=idempotency_key,
        )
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
        reservation_changes: tuple[Mapping[str, Any], ...] = (),
        personnel_id: str | None = None,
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
        if expected_kind == "NPC_TASK_RESULT_RECORDED":
            rows = self._reservation_changes(task, reservation_changes, world_tick=world_tick)
            if task.asset_reservation_changes != self._reservation_change_signature(rows):
                raise BP16NPCTaskResultError(
                    "BP16 NPC task-result replay differs from the original reservation changes"
                )
            for row in rows:
                self._authority.require_authority(
                    authority_ref=row["authority_ref"], actor_ref=npc_ref,
                    action=f"resource.asset.reservation.{row['action']}",
                    scope_ref=row["asset_ref"], tick=world_tick,
                    scope_kind="resource_asset",
                )
            if rows:
                context = self._director_context(investigation_id, npc_ref, world_tick)
                if (not isinstance(context, Mapping)
                        or context.get("personnel_id") != personnel_id
                        or context.get("simulation_paused") is not False):
                    raise BP16NPCTaskResultError(
                        "BP09 reservation replay requires the matching active NPC Director context"
                    )
                if not callable(getattr(self._port, "transaction", None)):
                    raise BP16NPCTaskResultError(
                        "BP09 reservation replay requires the shared BP09/BP16 transaction writer"
                    )
                with self._port.transaction() as conn:
                    self._complete_bp09_reservations(
                        conn, rows,
                        bp09_session_id=context.get("bp09_session_id"),
                        bp09_principal_id=context.get("bp09_principal_id"),
                        world_tick=world_tick,
                    )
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

    def _require_active_asset_reservations(self, conn, task, *, investigation_id: str,
                                           npc_ref: str, personnel_id: str,
                                           unit_id: str | None, world_tick: int) -> None:
        if not task.required_asset_refs:
            if task.asset_reservation_refs or task.asset_reservation_changes:
                raise BP16NPCTaskResultError(
                    "task without asset requirements cannot carry reservation state"
                )
            return
        reserved = dict(task.asset_reservation_refs)
        if (set(reserved) != set(task.required_asset_refs)
                or len(reserved) != len(task.asset_reservation_refs)
                or len(set(reserved.values())) != len(reserved)
                or task.asset_reservation_changes):
            raise BP16NPCTaskResultError(
                "asset-dependent task requires a complete, unchanged reservation set"
            )
        for asset_ref in sorted(reserved):
            require_resource_asset_read(
                self._access, actor_ref=npc_ref, asset_ref=asset_ref,
                purpose="npc_task_resource_reservation",
            )
        try:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT reservation_id,asset_id,unit_id,reserved_for_personnel_id,
                              reservation_state,start_tick,end_tick,purpose
                       FROM sw_police.resource_asset_reservation
                       WHERE reservation_id = ANY(%s)
                       FOR SHARE""",
                    (list(reserved.values()),),
                )
                rows = cur.fetchall()
        except Exception as exc:
            raise BP16NPCTaskResultError(
                "BP09 reservation state is unavailable; task start is denied"
            ) from exc
        by_id = {row[0]: row for row in rows}
        if len(by_id) != len(rows) or set(by_id) != set(reserved.values()):
            raise BP16NPCTaskResultError(
                "one or more required BP09 asset reservations are missing"
            )
        if not unit_id:
            raise BP16NPCTaskResultError(
                "asset-dependent task start requires the assigned NPC's verified BP08 unit"
            )
        try:
            beneficiary_id = UUID(str(personnel_id))
        except (TypeError, ValueError, AttributeError) as exc:
            raise BP16NPCTaskResultError(
                "asset-dependent task start requires a canonical BP06 personnel ID"
            ) from exc
        expected_purpose = f"BP16:{investigation_id}:{task.task_id}"
        for asset_ref, reservation_id in reserved.items():
            row = by_id[reservation_id]
            if (row[1] != asset_ref or row[2] != unit_id
                    or row[3] != beneficiary_id or row[4] != "reserved"
                    or type(row[5]) is not int or type(row[6]) is not int
                    or row[5] > world_tick or row[6] <= world_tick
                    or row[7] != expected_purpose):
                raise BP16NPCTaskResultError(
                    "required BP09 asset reservation is expired, inactive or assigned to another task/person/unit"
                )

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
        self._authority.require_authority(
            authority_ref=authority_ref, actor_ref=npc_ref,
            action="investigative_task_start",
            scope_ref=f"investigation:{investigation_id}",
            tick=world_tick, scope_kind="investigation",
        )
        replay = self._replay(
            investigation_id, task_id, npc_ref=npc_ref, world_tick=world_tick,
            reason=reason, event_id=event_id, idempotency_key=idempotency_key,
            expected_kind="TASK_IN_PROGRESS", expected_status="IN_PROGRESS",
        )
        if replay is not None:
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
        if task.required_asset_refs:
            if (not callable(getattr(self._port, "transaction", None))
                    or not callable(getattr(self._port, "save_in_transaction", None))):
                raise BP16NPCTaskResultError(
                    "asset-dependent task start requires the shared BP09/BP16 transaction writer"
                )
            with self._port.transaction() as conn:
                self._require_active_asset_reservations(
                    conn, task, investigation_id=investigation_id,
                    npc_ref=npc_ref, personnel_id=personnel_id,
                    unit_id=readiness.unit_id, world_tick=world_tick,
                )
                saved = self._port.save_in_transaction(
                    conn, changed, expected_version=record_version, actor_ref=npc_ref,
                    authority_ref=authority_ref, tick=world_tick, reason=reason,
                    idempotency_key=idempotency_key,
                )
        else:
            saved = self._port.save(
                changed, expected_version=record_version, actor_ref=npc_ref,
                authority_ref=authority_ref, tick=world_tick, reason=reason,
                idempotency_key=idempotency_key,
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
        reservation_changes: tuple[Mapping[str, Any], ...] = (),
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
        self._authority.require_authority(
            authority_ref=authority_ref, actor_ref=npc_ref,
            action="investigative_task_result",
            scope_ref=f"investigation:{investigation_id}",
            tick=world_tick, scope_kind="investigation",
        )
        replay = self._replay(
            investigation_id, task_id, npc_ref=npc_ref, world_tick=world_tick,
            reason=reason, event_id=event_id, idempotency_key=idempotency_key,
            expected_kind="NPC_TASK_RESULT_RECORDED", expected_status="COMPLETED",
            result_category=result_category, result_summary=result_summary,
            result_source_refs=result_source_refs,
            reservation_changes=reservation_changes, personnel_id=personnel_id,
        )
        if replay is not None:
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

        rows = self._reservation_changes(task, reservation_changes, world_tick=world_tick)
        if task.asset_reservation_changes:
            raise BP16NPCTaskResultError(
                "reservation changes have already been recorded for this task"
            )
        for row in rows:
            self._authority.require_authority(
                authority_ref=row["authority_ref"], actor_ref=npc_ref,
                action=f"resource.asset.reservation.{row['action']}",
                scope_ref=row["asset_ref"], tick=world_tick,
                scope_kind="resource_asset",
            )
        changed = record_npc_task_result(
            inv, task_id=task_id, npc_ref=npc_ref,
            capabilities=capabilities, authorities=authorities,
            known_source_refs=known_source_refs, available=readiness.eligible,
            simulation_paused=False, result_category=result_category,
            result_summary=result_summary, result_source_refs=result_source_refs,
            tick=world_tick, reason=reason, event_id=event_id,
            access_policy=self._access,
        )
        if rows:
            changed_task = next(item for item in changed.tasks if item.task_id == task_id)
            changed_task = replace(
                changed_task,
                asset_reservation_changes=self._reservation_change_signature(rows),
            )
            changed = replace(changed, tasks=tuple(
                changed_task if item.task_id == task_id else item
                for item in changed.tasks
            ))
            if (not callable(getattr(self._port, "transaction", None))
                    or not callable(getattr(self._port, "save_in_transaction", None))):
                raise BP16NPCTaskResultError(
                    "asset-dependent task completion requires the shared BP09/BP16 transaction writer"
                )
            with self._port.transaction() as conn:
                saved = self._change_reservations_and_save(
                    conn, changed, task, rows, investigation_id=investigation_id,
                    actor_ref=npc_ref, personnel_id=personnel_id,
                    unit_id=readiness.unit_id,
                    bp09_session_id=context.get("bp09_session_id"),
                    bp09_principal_id=context.get("bp09_principal_id"),
                    world_tick=world_tick, reason=reason,
                    idempotency_key=idempotency_key,
                    expected_version=record_version, authority_ref=authority_ref,
                )
        else:
            saved = self._port.save(
                changed, expected_version=record_version, actor_ref=npc_ref,
                authority_ref=authority_ref, tick=world_tick, reason=reason,
                idempotency_key=idempotency_key,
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
