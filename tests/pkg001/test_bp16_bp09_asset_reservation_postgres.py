"""Disposable integration of BP16 NPC task lifecycle with the real BP09 asset writers."""
from __future__ import annotations

import json
import os
import unittest
from contextlib import contextmanager

import psycopg

from runtime.bp16_investigation import (
    add_task, create_investigation, investigation_snapshot,
)
from runtime.bp16_npc_assignment_service import PostgresBP16NPCAssignmentService
from runtime.bp16_npc_task_result_service import PostgresBP16NPCTaskResultService
from runtime.bp42_game_access import (
    GameAccessPolicy, GameActorKind, GameGrant, InMemoryGameAccessAudit,
)

DATABASE_URL = os.environ.get("DATABASE_URL")
SESSION_ID = "00000000-0000-4000-8000-000000000001"
PRINCIPAL_ID = "00000000-0000-4000-8000-000000000002"
PERSONNEL_ID = "00000000-0000-4000-8000-000000000003"
ASSET_ID = "BP16-TEST-ASSET-02"
NPC_REF = "npc-director:bp09-test"


def connect_as_game_command():
    if not DATABASE_URL:
        raise RuntimeError("DATABASE_URL is required for the disposable BP09 integration")
    conn = psycopg.connect(DATABASE_URL)
    conn.execute("SET ROLE sw_game_command")
    return conn


class BP16BP09AssetReservationPostgresTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not DATABASE_URL:
            raise unittest.SkipTest("DATABASE_URL is not configured")
        with psycopg.connect(DATABASE_URL, autocommit=True) as conn:
            conn.execute("SET ROLE sw_police_owner")
            conn.execute("""
                CREATE TABLE IF NOT EXISTS sw_police.bp16_test_snapshot (
                    idempotency_key text PRIMARY KEY,
                    snapshot jsonb NOT NULL CHECK(jsonb_typeof(snapshot)='object')
                )
            """)
            conn.execute("RESET ROLE")
            conn.execute(
                "GRANT INSERT,SELECT ON sw_police.bp16_test_snapshot TO sw_game_command"
            )

    def _register_test_asset(self):
        with connect_as_game_command() as conn:
            conn.execute(
                "SELECT sw_police.bp09_register_asset(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)",
                (
                    SESSION_ID, PRINCIPAL_ID, "TEST-BP30", 0,
                    ASSET_ID, "TEST-RADIO", "BP16-TEST-ASSET-TAG-02",
                    "TEST-OWNER-COMPONENT", "SWPS-UNIT-POOL:TEST-UNIT", "good",
                    "BP16-TEST-ASSET-REGISTER", "BP16:TEST:ASSET:REGISTER",
                ),
            )
            conn.execute(
                "SELECT sw_police.bp09_change_asset_state(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)",
                (
                    SESSION_ID, PRINCIPAL_ID, "TEST-BP30", 0,
                    ASSET_ID, "registered", "serviceable",
                    "Passed BP16 disposable asset inspection",
                    "BP16-TEST-ASSET-SERVICEABLE", "BP16:TEST:ASSET:SERVICEABLE",
                ),
            )
            conn.execute(
                "SELECT sw_police.bp09_allocate_asset(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)",
                (
                    SESSION_ID, PRINCIPAL_ID, "TEST-BP30", 0,
                    "BP16-TEST-ALLOCATION-02", ASSET_ID, "TEST-UNIT",
                    "unit_pool", "BP16-TEST-ALLOCATION-02",
                    "BP16:TEST:ALLOCATION:CREATE",
                ),
            )

    def _port(self, investigation, *, fail_save=False):
        class Port:
            def __init__(self):
                self.investigation = investigation
                self.version = 1
                self.fail_save = fail_save

            def get_versioned(self, investigation_id):
                if investigation_id != self.investigation.investigation_id:
                    return None
                return self.investigation, self.version

            def find_idempotent_snapshot(self, investigation_id, idempotency_key):
                return None

            def save(self, *args, **kwargs):
                raise AssertionError("asset-dependent BP16 changes must use the shared transaction writer")

            @contextmanager
            def transaction(self):
                conn = connect_as_game_command()
                try:
                    yield conn
                    conn.commit()
                except BaseException:
                    conn.rollback()
                    raise
                finally:
                    conn.close()

            def save_in_transaction(self, conn, changed, **kwargs):
                if self.fail_save:
                    raise RuntimeError("simulated BP16 snapshot writer failure")
                conn.execute(
                    "INSERT INTO sw_police.bp16_test_snapshot(idempotency_key,snapshot) "
                    "VALUES (%s,%s::jsonb)",
                    (kwargs["idempotency_key"],
                     json.dumps(investigation_snapshot(changed), separators=(",", ":"))),
                )
                self.investigation = changed
                self.version += 1
                return {"record_version": self.version, "replayed": False}

        return Port()

    def _context(self, investigation_id, npc_ref, tick):
        return {
            "personnel_id": PERSONNEL_ID,
            "capabilities": ("records",),
            "authorities": ("case-read",),
            "known_source_refs": ("BP19:STATEMENT-1",),
            "simulation_paused": False,
            "bp09_session_id": SESSION_ID,
            "bp09_principal_id": PRINCIPAL_ID,
        }

    def _authority(self):
        class Authority:
            def require_authority(self, **kwargs):
                return True
        return Authority()

    def _readiness(self):
        class Readiness:
            def read(self, personnel_id, world_tick):
                from types import SimpleNamespace
                return SimpleNamespace(
                    eligible=True, personnel_id=personnel_id, world_tick=world_tick,
                    personnel_state="active", npc_career_active=True,
                    player_bound=False,
                    roster_state="eligible_for_controlled_assignment_only",
                    unit_id="TEST-UNIT",
                )
        return Readiness()

    def _assignment_service(self, port):
        access = GameAccessPolicy(
            (
                GameGrant(GameActorKind.PLAYER, "write", "investigation:*",
                          "npc_task_assignment"),
                GameGrant(GameActorKind.PLAYER, "write", "investigation:*",
                          "assign_investigative_task"),
            ),
            InMemoryGameAccessAudit(), "bp16-bp09-disposable-assignment",
        )
        return PostgresBP16NPCAssignmentService(
            port, self._readiness(), access, self._authority(), self._context,
        )

    def _task_result_service(self, port):
        access = GameAccessPolicy(
            (
                GameGrant(GameActorKind.NPC_DIRECTOR, "write", "investigation:*",
                          "start_npc_task"),
                GameGrant(GameActorKind.NPC_DIRECTOR, "write", "investigation:*",
                          "record_npc_task_result"),
                GameGrant(GameActorKind.NPC_DIRECTOR, "read",
                          f"resource-asset:{ASSET_ID}",
                          "npc_task_resource_reservation"),
                GameGrant(GameActorKind.NPC_DIRECTOR, "read",
                          "source:BP19:STATEMENT-1", "npc_task_result_source"),
            ),
            InMemoryGameAccessAudit(), "bp16-bp09-disposable-task-result",
        )
        return PostgresBP16NPCTaskResultService(
            port, self._readiness(), access, self._authority(), self._context,
        )

    def _investigation(self, task_id):
        inv = create_investigation(
            investigation_id=f"INV-{task_id}",
            case_id="CASE-BP09-DISPOSABLE",
            title="BP16/BP09 asset reservation integration",
            actor_ref="player", tick=0,
        )
        return add_task(
            inv, task_id=task_id, description="Photograph a controlled scene",
            actor_ref="player", tick=0, reason="Create asset-dependent work",
            required_capabilities=("records",),
            required_authorities=("case-read",),
            knowledge_refs=("BP19:STATEMENT-1",),
            required_asset_refs=(ASSET_ID,),
        )

    def _reservation(self, suffix):
        return ({
            "asset_ref": ASSET_ID,
            "reservation_id": f"BP16-TEST-RES-{suffix}",
            "reserved_for_ref": PERSONNEL_ID,
            "expires_tick": 10,
            "authority_ref": "BP30:BP16:ASSET",
            "bp09_decision_id": "TEST-BP30",
            "reason": "Reserve scene camera for BP16 integration",
            "source_ref": f"BP16-TEST-RESERVATION-{suffix}",
            "idempotency_key": f"BP16:TEST:RESERVATION:{suffix}",
        },)

    def _count(self, table, column, value):
        allowed = {
            "sw_police.resource_asset_reservation": "reservation_id",
            "sw_core.simulation_event": "idempotency_key",
            "sw_police.bp16_test_snapshot": "idempotency_key",
        }
        if allowed.get(table) != column:
            raise AssertionError("unexpected test table lookup")
        with psycopg.connect(DATABASE_URL) as conn:
            return conn.execute(
                f"SELECT count(*) FROM {table} WHERE {column}=%s", (value,)
            ).fetchone()[0]

    def _reservation_state(self, reservation_id):
        with psycopg.connect(DATABASE_URL) as conn:
            row = conn.execute(
                "SELECT reservation_state FROM sw_police.resource_asset_reservation "
                "WHERE reservation_id=%s", (reservation_id,)
            ).fetchone()
            return None if row is None else row[0]

    def _assign_and_start(self, task_id, suffix):
        investigation = self._investigation(task_id)
        port = self._port(investigation)
        assignment = self._assignment_service(port)
        assignment_result = assignment.assign(
            port.investigation.investigation_id, task_id,
            npc_ref=NPC_REF, personnel_id=PERSONNEL_ID,
            actor_ref="player", authority_ref="BP30:BP16:INVESTIGATION",
            world_tick=0, reason="NPC Director assigns asset-dependent work",
            event_id=f"EV-BP16-ASSIGN-{suffix}",
            idempotency_key=f"BP16-TEST-ASSIGNMENT-{suffix}",
            simulation_paused=False, asset_reservations=self._reservation(suffix),
        )
        task_results = self._task_result_service(port)
        start_result = task_results.start_task(
            port.investigation.investigation_id, task_id,
            npc_ref=NPC_REF, personnel_id=PERSONNEL_ID,
            authority_ref="BP30:BP16:START", world_tick=0,
            reason="NPC starts assigned asset-dependent work",
            event_id=f"EV-BP16-START-{suffix}",
            idempotency_key=f"BP16-TEST-START-{suffix}",
            simulation_paused=False,
        )
        return port, task_results, assignment_result, start_result

    def _record_result(self, port, task_results, task_id, suffix, action):
        return task_results.record_result(
            port.investigation.investigation_id, task_id,
            npc_ref=NPC_REF, personnel_id=PERSONNEL_ID,
            authority_ref="BP30:BP16:RESULT", world_tick=0,
            result_category="NO_HIT",
            result_summary="No matching record located; scene documentation completed.",
            result_source_refs=("BP19:STATEMENT-1",),
            reason="NPC completed the assigned scene documentation task",
            event_id=f"EV-BP16-RESULT-{suffix}",
            idempotency_key=f"BP16-TEST-RESULT-{suffix}",
            simulation_paused=False,
            reservation_changes=({
                "asset_ref": ASSET_ID,
                "reservation_id": f"BP16-TEST-RES-{suffix}",
                "action": action,
                "authority_ref": "BP30:BP16:ASSET-COMPLETE",
                "bp09_decision_id": "TEST-BP30",
                "reason": "Complete or cancel BP16 scene asset reservation",
                "source_ref": f"BP16-TEST-RESERVATION-{suffix}-COMPLETE",
                "idempotency_key": f"BP16:TEST:RESERVATION:{suffix}:COMPLETE",
            },),
        )

    def test_bp16_full_asset_lifecycle_uses_real_bp09_writers_and_one_transaction(self):
        self._register_test_asset()

        first_task = "TASK-BP09-ASSET"
        first_port, first_results, assignment, start = self._assign_and_start(first_task, "001")
        self.assertEqual(assignment["record_version"], 2)
        self.assertEqual(start["record_version"], 3)
        self.assertEqual(self._reservation_state("BP16-TEST-RES-001"), "reserved")
        self.assertEqual(
            self._count("sw_police.resource_asset_reservation", "reservation_id",
                        "BP16-TEST-RES-001"), 1,
        )
        self.assertEqual(
            self._count("sw_core.simulation_event", "idempotency_key",
                        "BP16:TEST:RESERVATION:001"), 1,
        )

        result = self._record_result(first_port, first_results, first_task, "001", "fulfil")
        self.assertEqual(result["record_version"], 4)
        self.assertEqual(self._reservation_state("BP16-TEST-RES-001"), "fulfilled")
        self.assertEqual(
            self._count("sw_core.simulation_event", "idempotency_key",
                        "BP16:TEST:RESERVATION:001:COMPLETE"), 1,
        )
        self.assertEqual(
            self._count("sw_police.bp16_test_snapshot", "idempotency_key",
                        "BP16-TEST-RESULT-001"), 1,
        )

        rollback_task = "TASK-BP09-ASSET-ROLLBACK"
        rollback_port, rollback_results, _, rollback_start = self._assign_and_start(
            rollback_task, "ROLLBACK"
        )
        self.assertEqual(rollback_start["record_version"], 3)
        rollback_port.fail_save = True
        with self.assertRaisesRegex(RuntimeError, "simulated BP16 snapshot writer failure"):
            self._record_result(
                rollback_port, rollback_results, rollback_task, "ROLLBACK", "release"
            )
        self.assertEqual(
            self._reservation_state("BP16-TEST-RES-ROLLBACK"), "reserved"
        )
        self.assertEqual(
            self._count("sw_core.simulation_event", "idempotency_key",
                        "BP16:TEST:RESERVATION:ROLLBACK:COMPLETE"), 0,
        )
        self.assertEqual(
            self._count("sw_police.bp16_test_snapshot", "idempotency_key",
                        "BP16-TEST-RESULT-ROLLBACK"), 0,
        )


if __name__ == "__main__":
    unittest.main()
