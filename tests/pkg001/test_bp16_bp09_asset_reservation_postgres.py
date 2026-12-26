"""Disposable integration of BP16 NPC assignment with the real BP09 asset writer."""
from __future__ import annotations

import json
import os
import unittest
from contextlib import contextmanager
from types import SimpleNamespace

import psycopg

from runtime.bp16_investigation import add_task, create_investigation, investigation_snapshot
from runtime.bp16_npc_assignment_service import PostgresBP16NPCAssignmentService
from runtime.bp42_game_access import (
    GameAccessPolicy, GameActorKind, GameGrant, InMemoryGameAccessAudit,
)

DATABASE_URL = os.environ.get("DATABASE_URL")
SESSION_ID = "00000000-0000-4000-8000-000000000001"
PRINCIPAL_ID = "00000000-0000-4000-8000-000000000002"
PERSONNEL_ID = "00000000-0000-4000-8000-000000000003"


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
                    "BP16-TEST-ASSET-02", "TEST-RADIO", "BP16-TEST-ASSET-TAG-02",
                    "TEST-OWNER-COMPONENT", "SWPS-UNIT-POOL:TEST-UNIT", "good",
                    "BP16-TEST-ASSET-REGISTER", "BP16:TEST:ASSET:REGISTER",
                ),
            )
            conn.execute(
                "SELECT sw_police.bp09_change_asset_state(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)",
                (
                    SESSION_ID, PRINCIPAL_ID, "TEST-BP30", 0,
                    "BP16-TEST-ASSET-02", "registered", "serviceable",
                    "Passed BP16 disposable asset inspection",
                    "BP16-TEST-ASSET-SERVICEABLE", "BP16:TEST:ASSET:SERVICEABLE",
                ),
            )
            conn.execute(
                "SELECT sw_police.bp09_allocate_asset(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)",
                (
                    SESSION_ID, PRINCIPAL_ID, "TEST-BP30", 0,
                    "BP16-TEST-ALLOCATION-02", "BP16-TEST-ASSET-02", "TEST-UNIT",
                    "unit_pool", "BP16-TEST-ALLOCATION-02", "BP16:TEST:ALLOCATION:CREATE",
                ),
            )

    def _port(self, investigation, *, fail_save=False):
        class Port:
            def __init__(self):
                self.investigation = investigation
                self.fail_save = fail_save

            def get_versioned(self, investigation_id):
                if investigation_id != self.investigation.investigation_id:
                    return None
                return self.investigation, 1

            def find_idempotent_snapshot(self, investigation_id, idempotency_key):
                return None

            def save(self, *args, **kwargs):
                raise AssertionError("asset assignment must use the shared transaction writer")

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
                return {"record_version": 2, "replayed": False}

        return Port()

    def _service(self, port):
        readiness = SimpleNamespace(
            read=lambda personnel_id, world_tick: SimpleNamespace(
                eligible=True,
                personnel_id=personnel_id,
                world_tick=world_tick,
                personnel_state="active",
                npc_career_active=True,
                player_bound=False,
                roster_state="eligible_for_controlled_assignment_only",
                unit_id="TEST-UNIT",
            )
        )
        access = GameAccessPolicy(
            (
                GameGrant(GameActorKind.PLAYER, "write", "investigation:*",
                          "npc_task_assignment"),
                GameGrant(GameActorKind.PLAYER, "write", "investigation:*",
                          "assign_investigative_task"),
            ),
            InMemoryGameAccessAudit(), "bp16-bp09-disposable",
        )

        class Authority:
            def require_authority(self, **kwargs):
                return True

        def director_context(investigation_id, npc_ref, tick):
            return {
                "personnel_id": PERSONNEL_ID,
                "capabilities": ("records",),
                "authorities": ("case-read",),
                "known_source_refs": (),
                "simulation_paused": False,
                "bp09_session_id": SESSION_ID,
                "bp09_principal_id": PRINCIPAL_ID,
            }

        return PostgresBP16NPCAssignmentService(
            port, readiness, access, Authority(), director_context,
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
            required_asset_refs=("BP16-TEST-ASSET-02",),
        )

    def _reservation(self, suffix):
        return ({
            "asset_ref": "BP16-TEST-ASSET-02",
            "reservation_id": f"BP16-TEST-RES-{suffix}",
            "reserved_for_ref": PERSONNEL_ID,
            "expires_tick": 10,
            "authority_ref": "BP30:BP16:ASSET",
            "bp09_decision_id": "TEST-BP30",
            "reason": "Reserve scene camera for BP16 integration",
            "source_ref": f"BP16:TEST:RESERVATION:{suffix}",
            "idempotency_key": f"BP16-TEST-RESERVATION-{suffix}",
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

    def _complete_reservation(self, reservation_id, suffix):
        with connect_as_game_command() as conn:
            conn.execute(
                "SELECT sw_police.bp09_complete_asset_reservation("
                "%s,%s,%s,%s,%s,%s,%s,%s,%s)",
                (
                    SESSION_ID, PRINCIPAL_ID, "TEST-BP30", 0, reservation_id,
                    "fulfilled", "Complete BP16 disposable asset reservation",
                    f"BP16:TEST:RESERVATION:{suffix}:FULFIL",
                    f"BP16-TEST-RESERVATION-{suffix}-FULFIL",
                ),
            )

    def test_bp16_assignment_uses_real_bp09_writer_and_shares_snapshot_transaction(self):
        self._register_test_asset()
        first_task = "TASK-BP09-ASSET"
        first_port = self._port(self._investigation(first_task))
        first_service = self._service(first_port)
        first_result = first_service.assign(
            first_port.investigation.investigation_id, first_task,
            npc_ref="npc-director:bp09-test", personnel_id=PERSONNEL_ID,
            actor_ref="player", authority_ref="BP30:BP16:INVESTIGATION",
            world_tick=0, reason="NPC Director assigns asset-dependent work",
            event_id="EV-BP16-BP09-ASSET",
            idempotency_key="BP16-TEST-ASSIGNMENT-001",
            simulation_paused=False,
            asset_reservations=self._reservation("001"),
        )
        self.assertEqual(first_result["record_version"], 2)
        self.assertEqual(
            self._count("sw_police.resource_asset_reservation", "reservation_id",
                        "BP16-TEST-RES-001"), 1,
        )
        self.assertEqual(
            self._count("sw_core.simulation_event", "idempotency_key",
                        "BP16-TEST-RESERVATION-001"), 1,
        )
        self.assertEqual(
            self._count("sw_police.bp16_test_snapshot", "idempotency_key",
                        "BP16-TEST-ASSIGNMENT-001"), 1,
        )

        self._complete_reservation("BP16-TEST-RES-001", "001")

        rollback_task = "TASK-BP09-ASSET-ROLLBACK"
        rollback_port = self._port(self._investigation(rollback_task), fail_save=True)
        rollback_service = self._service(rollback_port)
        with self.assertRaisesRegex(RuntimeError, "simulated BP16 snapshot writer failure"):
            rollback_service.assign(
                rollback_port.investigation.investigation_id, rollback_task,
                npc_ref="npc-director:bp09-test", personnel_id=PERSONNEL_ID,
                actor_ref="player", authority_ref="BP30:BP16:INVESTIGATION",
                world_tick=0, reason="NPC Director assigns rollback test work",
                event_id="EV-BP16-BP09-ROLLBACK",
                idempotency_key="BP16-TEST-ASSIGNMENT-ROLLBACK",
                simulation_paused=False,
                asset_reservations=self._reservation("ROLLBACK"),
            )
        self.assertEqual(
            self._count("sw_police.resource_asset_reservation", "reservation_id",
                        "BP16-TEST-RES-ROLLBACK"), 0,
        )
        self.assertEqual(
            self._count("sw_core.simulation_event", "idempotency_key",
                        "BP16-TEST-RESERVATION-ROLLBACK"), 0,
        )
        self.assertEqual(
            self._count("sw_police.bp16_test_snapshot", "idempotency_key",
                        "BP16-TEST-ASSIGNMENT-ROLLBACK"), 0,
        )


if __name__ == "__main__":
    unittest.main()
