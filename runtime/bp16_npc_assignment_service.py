"""Player-command/NPC-Director composition for BP16 assignment.

The NPC Director supplies its simulated knowledge and skill context. BP06/BP08
personnel and roster readiness is independently read from PostgreSQL and is
never caller-asserted.
"""
from __future__ import annotations

from dataclasses import replace
from typing import Any, Callable, Mapping
from uuid import UUID

from runtime.bp16_investigation import assign_npc_task, restore_investigation
from runtime.bp16_npc_readiness import (
    PostgresBP16NPCReadinessReader,
    require_bp06_bp08_npc_readiness,
)
from runtime.postgres_investigation_port import PostgresInvestigationPort
from runtime.bp16_access import require_investigation_access


class BP16NPCAssignmentError(RuntimeError):
    pass


class PostgresBP16NPCAssignmentService:
    @staticmethod
    def _asset_reservations(task, supplied, *, world_tick: int) -> tuple[dict, ...]:
        if not task.required_asset_refs:
            if supplied or task.asset_reservation_refs or task.asset_reservation_changes:
                raise BP16NPCAssignmentError(
                    "task without asset requirements cannot carry reservation state"
                )
            return ()
        if not isinstance(supplied, tuple):
            raise BP16NPCAssignmentError(
                "asset-dependent tasks require an explicit tuple of reservation instructions"
            )
        rows = []
        seen = set()
        seen_reservations = set()
        seen_sources = set()
        seen_idempotency = set()
        required = set(task.required_asset_refs)
        for item in supplied:
            if not isinstance(item, Mapping):
                raise BP16NPCAssignmentError("each asset reservation must be a mapping")
            asset_ref = item.get("asset_ref")
            if not isinstance(asset_ref, str) or not asset_ref.strip():
                raise BP16NPCAssignmentError("asset reservation refs must be unique non-empty strings")
            asset_ref = asset_ref.strip()
            if asset_ref in seen:
                raise BP16NPCAssignmentError("asset reservation refs must be unique non-empty strings")
            seen.add(asset_ref)
            fields = {
                "reservation_id": (1, 160), "reserved_for_ref": (1, 200),
                "authority_ref": (1, 160), "bp09_decision_id": (1, 160),
                "reason": (10, 1000),
                "source_ref": (3, 200), "idempotency_key": (8, 180),
            }
            row = {"asset_ref": asset_ref}
            for field, (minimum, maximum) in fields.items():
                value = item.get(field)
                if (not isinstance(value, str) or len(value.strip()) < minimum
                        or len(value) > maximum):
                    raise BP16NPCAssignmentError(
                        f"asset reservation {field} must be {minimum}-{maximum} characters"
                    )
                row[field] = value.strip()
            if (row["reservation_id"] in seen_reservations
                    or row["source_ref"] in seen_sources
                    or row["idempotency_key"] in seen_idempotency):
                raise BP16NPCAssignmentError(
                    "reservation IDs, source refs and idempotency keys must be unique"
                )
            seen_reservations.add(row["reservation_id"])
            seen_sources.add(row["source_ref"])
            seen_idempotency.add(row["idempotency_key"])
            expires_tick = item.get("expires_tick")
            if type(expires_tick) is not int or expires_tick <= world_tick:
                raise BP16NPCAssignmentError(
                    "asset reservation expiry must be after the current world tick"
                )
            row["expires_tick"] = expires_tick
            rows.append(row)
        if seen != required:
            raise BP16NPCAssignmentError(
                "asset reservation instructions must cover every required asset exactly once"
            )
        return tuple(sorted(rows, key=lambda row: row["asset_ref"]))

    def _replay_asset_assignment(self, investigation_id, task_id, *, npc_ref,
                                 actor_ref, authority_ref, world_tick, reason,
                                 event_id, idempotency_key, reservations, personnel_id,
                                 unit_id, bp09_session_id, bp09_principal_id,
                                 readiness) -> dict | None:
        prior = self._port.find_idempotent_snapshot(investigation_id, idempotency_key)
        if prior is None:
            return None
        if not isinstance(prior, Mapping):
            raise BP16NPCAssignmentError("BP16 assignment idempotency lookup returned an invalid record")
        inv = restore_investigation(prior["snapshot"])
        event = next((item for item in inv.events if item.event_id == event_id), None)
        task = next((item for item in inv.tasks if item.task_id == task_id), None)
        expected_refs = tuple((row["asset_ref"], row["reservation_id"]) for row in reservations)
        if (
            prior["actor_ref"] != actor_ref
            or prior["effective_tick"] != world_tick
            or prior["reason"] != reason
            or event is None
            or event.kind != "TASK_ASSIGNED"
            or event.actor_ref != actor_ref
            or event.tick != world_tick
            or event.reason != reason
            or event.subject_ref != task_id
            or task is None
            or task.owner_ref != npc_ref
            or task.status != "ASSIGNED"
            or task.asset_reservation_refs != expected_refs
        ):
            raise BP16NPCAssignmentError(
                "BP16 NPC asset assignment idempotency key conflicts with the original action"
            )
        self._authority.require_authority(
            authority_ref=authority_ref, actor_ref=actor_ref,
            action="investigative_task_assignment",
            scope_ref=f"investigation:{investigation_id}", tick=world_tick,
            scope_kind="investigation",
        )
        for row in reservations:
            self._authority.require_authority(
                authority_ref=row["authority_ref"], actor_ref=actor_ref,
                action="resource.asset.reserve", scope_ref=row["asset_ref"],
                tick=world_tick, scope_kind="resource_asset",
            )
        if reservations:
            if not callable(getattr(self._port, "transaction", None)):
                raise BP16NPCAssignmentError(
                    "asset-dependent replay requires the shared BP09/BP16 transaction writer"
                )
            with self._port.transaction() as conn:
                self._reserve_bp09_assets(
                    conn, investigation_id, task, reservations, personnel_id=personnel_id,
                    unit_id=unit_id, bp09_session_id=bp09_session_id,
                    bp09_principal_id=bp09_principal_id, world_tick=world_tick,
                )
        return {
            "investigation_id": investigation_id, "task_id": task_id,
            "npc_ref": npc_ref, "personnel_id": personnel_id,
            "readiness_tick": world_tick,
            "bp06_personnel_state": readiness.personnel_state,
            "bp08_roster_state": readiness.roster_state,
            "record_version": prior["record_version"],
            "replayed": True,
        }

    @staticmethod
    def _reserve_bp09_assets(conn, investigation_id, task, reservations, *,
                             personnel_id, unit_id, bp09_session_id,
                             bp09_principal_id, world_tick):
        if not unit_id:
            raise BP16NPCAssignmentError(
                "BP09 asset reservation requires the assigned NPC's verified BP08 unit"
            )
        try:
            session_id = UUID(str(bp09_session_id))
            principal_id = UUID(str(bp09_principal_id))
            beneficiary_id = UUID(str(personnel_id))
        except (TypeError, ValueError, AttributeError) as exc:
            raise BP16NPCAssignmentError(
                "BP09 asset reservation requires a trusted verified officer session and principal"
            ) from exc
        reservation_refs = []
        with conn.cursor() as cur:
            for row in reservations:
                cur.execute(
                    "SELECT sw_police.bp09_reserve_asset(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)",
                    (
                        session_id, principal_id, row["bp09_decision_id"], world_tick,
                        row["reservation_id"], row["asset_ref"], unit_id, beneficiary_id,
                        world_tick, row["expires_tick"],
                        f"BP16:{investigation_id}:{task.task_id}", row["reason"],
                        row["source_ref"], row["idempotency_key"],
                    ),
                )
                if cur.fetchone() is None:
                    raise BP16NPCAssignmentError(
                        "BP09 asset reservation writer returned no event"
                    )
                reservation_refs.append((row["asset_ref"], row["reservation_id"]))
        return tuple(reservation_refs)

    def _reserve_assets_and_save(self, conn, changed, task, reservations, *,
                                 actor_ref, investigation_id, personnel_id, unit_id,
                                 bp09_session_id, bp09_principal_id, world_tick, reason, idempotency_key,
                                 expected_version, authority_ref):
        reservation_refs = self._reserve_bp09_assets(
            conn, investigation_id, task, reservations, personnel_id=personnel_id, unit_id=unit_id,
            bp09_session_id=bp09_session_id, bp09_principal_id=bp09_principal_id,
            world_tick=world_tick,
        )
        changed_task = next(item for item in changed.tasks if item.task_id == task.task_id)
        changed_task = replace(changed_task, asset_reservation_refs=tuple(reservation_refs))
        changed = replace(changed, tasks=tuple(
            changed_task if item.task_id == task.task_id else item
            for item in changed.tasks
        ))
        return self._port.save_in_transaction(
            conn, changed, expected_version=expected_version, actor_ref=actor_ref,
            authority_ref=authority_ref, tick=world_tick, reason=reason,
            idempotency_key=idempotency_key,
        )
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
        asset_reservations: tuple[Mapping[str, Any], ...] = (),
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

        reservations = self._asset_reservations(
            task, asset_reservations, world_tick=world_tick
        )
        if any(row["reserved_for_ref"] != personnel_id for row in reservations):
            raise BP16NPCAssignmentError(
                "asset reservations must name the assigned BP06 personnel as beneficiary"
            )
        bp09_session_id = context.get("bp09_session_id")
        bp09_principal_id = context.get("bp09_principal_id")
        if reservations:
            if not readiness.unit_id:
                raise BP16NPCAssignmentError(
                    "BP09 asset reservation requires the assigned NPC's verified BP08 unit"
                )
            try:
                UUID(str(bp09_session_id))
                UUID(str(bp09_principal_id))
                UUID(str(personnel_id))
            except (TypeError, ValueError, AttributeError) as exc:
                raise BP16NPCAssignmentError(
                    "asset-dependent assignments require a trusted BP09 officer session context and canonical personnel ID"
                ) from exc
        if reservations:
            replay = self._replay_asset_assignment(
                investigation_id, task_id, npc_ref=npc_ref, actor_ref=actor_ref,
                authority_ref=authority_ref, world_tick=world_tick, reason=reason,
                event_id=event_id, idempotency_key=idempotency_key,
                reservations=reservations, personnel_id=personnel_id,
                unit_id=readiness.unit_id, bp09_session_id=bp09_session_id,
                bp09_principal_id=bp09_principal_id, readiness=readiness,
            )
            if replay is not None:
                return replay
        for row in reservations:
            self._authority.require_authority(
                authority_ref=row["authority_ref"], actor_ref=actor_ref,
                action="resource.asset.reserve", scope_ref=row["asset_ref"],
                tick=world_tick, scope_kind="resource_asset",
            )
        changed = assign_npc_task(
            inv, task_id=task_id, npc_ref=npc_ref,
            capabilities=capabilities, authorities=authorities,
            known_source_refs=known_source_refs, available=readiness.eligible,
            simulation_paused=False, access_policy=self._access,
            actor_ref=actor_ref, tick=world_tick, reason=reason, event_id=event_id,
        )
        if reservations:
            if (not callable(getattr(self._port, "transaction", None))
                    or not callable(getattr(self._port, "save_in_transaction", None))):
                raise BP16NPCAssignmentError(
                    "asset-dependent assignment requires the shared BP09/BP16 transaction writer"
                )
            with self._port.transaction() as conn:
                saved = self._reserve_assets_and_save(
                    conn, changed, task, reservations, actor_ref=actor_ref,
                    investigation_id=investigation_id, personnel_id=personnel_id,
                    unit_id=readiness.unit_id,
                    bp09_session_id=bp09_session_id,
                    bp09_principal_id=bp09_principal_id,
                    world_tick=world_tick, reason=reason,
                    idempotency_key=idempotency_key,
                    expected_version=record_version, authority_ref=authority_ref,
                )
        else:
            saved = self._port.save(
                changed, expected_version=record_version, actor_ref=actor_ref,
                authority_ref=authority_ref, tick=world_tick, reason=reason,
                idempotency_key=idempotency_key,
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
