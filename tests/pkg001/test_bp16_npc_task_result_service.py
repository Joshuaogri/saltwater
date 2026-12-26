import unittest
from contextlib import nullcontext
from types import SimpleNamespace
from unittest.mock import MagicMock, Mock
from uuid import UUID

from runtime.bp16_investigation import (
    create_investigation, add_task, update_task, investigation_snapshot,
)
from runtime.bp16_npc_task_result_service import (
    PostgresBP16NPCTaskResultService,
)
from runtime.bp42_game_access import (
    GameAccessPolicy, GameActorKind, GameGrant, InMemoryGameAccessAudit,
)


class BP16NPCTaskResultServiceTests(unittest.TestCase):
    def setUp(self):
        inv = create_investigation(
            investigation_id="INV-RESULT", case_id="CASE-RESULT",
            title="NPC result", actor_ref="player", tick=1,
        )
        inv = add_task(
            inv, task_id="TASK-RESULT", description="Check a supplied record",
            actor_ref="player", tick=2, reason="Player instruction",
            required_capabilities=("records",),
            required_authorities=("case-read",),
            knowledge_refs=("BP19:STATEMENT-1",),
        )
        inv = update_task(
            inv, task_id="TASK-RESULT", new_status="ASSIGNED",
            owner_ref="npc-director:one", actor_ref="player", tick=3,
            reason="NPC Director assignment", event_id="EV-ASSIGN",
        )
        inv = update_task(
            inv, task_id="TASK-RESULT", new_status="IN_PROGRESS",
            actor_ref="npc-director:one", tick=4,
            reason="NPC began assigned work", event_id="EV-START",
        )
        self.inv = inv
        self.port = Mock()
        self.port.find_idempotent_snapshot.return_value = None
        self.port.get_versioned.return_value = (inv, 9)
        self.port.save.return_value = {"record_version": 10, "replayed": False}
        self.readiness = Mock()
        self.readiness.read.return_value = SimpleNamespace(
            eligible=True, world_tick=5, personnel_state="active",
            npc_career_active=True, player_bound=False,
            roster_state="eligible_for_controlled_assignment_only",
            unit_id="TEST-UNIT",
        )
        self.authority = Mock()
        self.context = lambda *args: {
            "personnel_id": "00000000-0000-4000-8000-000000000101",
            "capabilities": ("records",),
            "authorities": ("case-read",),
            "known_source_refs": ("BP19:STATEMENT-1",),
            "simulation_paused": False,
            "bp09_session_id": "00000000-0000-4000-8000-000000000001",
            "bp09_principal_id": "00000000-0000-4000-8000-000000000002",
        }
        self.access = GameAccessPolicy(
            (GameGrant(GameActorKind.NPC_DIRECTOR, "write",
                       "investigation:*", "record_npc_task_result"),
             GameGrant(GameActorKind.NPC_DIRECTOR, "write",
                       "investigation:*", "start_npc_task"),
             GameGrant(GameActorKind.NPC_DIRECTOR, "read",
                       "source:BP19:STATEMENT-1", "npc_task_result_source")),
            InMemoryGameAccessAudit(), "bp16-npc-result-service",
        )
        self.service = PostgresBP16NPCTaskResultService(
            self.port, self.readiness, self.access, self.authority, self.context,
        )

    def submit(self, **overrides):
        args = {
            "npc_ref": "npc-director:one", "personnel_id": "00000000-0000-4000-8000-000000000101",
            "authority_ref": "AUTH:INVESTIGATIVE-RESULT", "world_tick": 5,
            "result_category": "NO_HIT",
            "result_summary": "No matching record located.",
            "result_source_refs": ("BP19:STATEMENT-1",),
            "reason": "NPC completed the assigned record check",
            "event_id": "EV-RESULT", "idempotency_key": "bp16-result-001",
            "simulation_paused": False,
        }
        args.update(overrides)
        return self.service.record_result("INV-RESULT", "TASK-RESULT", **args)

    def test_start_requires_authority_readiness_and_persists_in_progress_transition(self):
        from dataclasses import replace
        assigned_task = replace(
            self.inv.tasks[0], status="ASSIGNED", owner_ref="npc-director:one"
        )
        assigned = replace(self.inv, tasks=(assigned_task,))
        self.port.get_versioned.return_value = (assigned, 9)
        result = self.service.start_task(
            "INV-RESULT", "TASK-RESULT", npc_ref="npc-director:one",
            personnel_id="00000000-0000-4000-8000-000000000101", authority_ref="AUTH:INVESTIGATIVE-START",
            world_tick=5, reason="NPC began assigned task", event_id="EV-START-DB",
            idempotency_key="bp16-start-001", simulation_paused=False,
        )
        self.assertEqual(result["record_version"], 10)
        self.authority.require_authority.assert_called_once()
        self.port.save.assert_called_once()
        changed = self.port.save.call_args.args[0]
        self.assertEqual(changed.tasks[0].status, "IN_PROGRESS")
        self.assertEqual(self.port.save.call_args.kwargs["expected_version"], 9)

    def test_asset_dependent_start_requires_exact_active_reservations(self):
        from contextlib import nullcontext
        from dataclasses import replace
        from runtime.bp42_game_access import GameAccessPolicy, GameGrant, GameActorKind, InMemoryGameAccessAudit
        task = replace(self.inv.tasks[0], status="ASSIGNED",
            owner_ref="npc-director:one",
            required_asset_refs=("ASSET-CAMERA-01",),
            asset_reservation_refs=(("ASSET-CAMERA-01", "RES-CAMERA-01"),))
        assigned = replace(self.inv, tasks=(task,))
        self.port.get_versioned.return_value = (assigned, 9)
        self.access = GameAccessPolicy((
            GameGrant(GameActorKind.NPC_DIRECTOR, "write", "investigation:*", "start_npc_task"),
            GameGrant(GameActorKind.NPC_DIRECTOR, "read", "resource-asset:ASSET-CAMERA-01",
                      "npc_task_resource_reservation"),
        ), InMemoryGameAccessAudit(), "bp16-asset-start")
        self.service._access = self.access
        connection = MagicMock()
        cursor = connection.cursor.return_value.__enter__.return_value
        cursor.fetchall.return_value = [(
            "RES-CAMERA-01", "ASSET-CAMERA-01", "TEST-UNIT",
            UUID("00000000-0000-4000-8000-000000000101"),
            "reserved", 5, 20, "BP16:INV-RESULT:TASK-RESULT",
        )]
        self.port.transaction.return_value = nullcontext(connection)
        self.port.save_in_transaction.return_value = {"record_version": 10, "replayed": False}
        result = self.service.start_task(
            "INV-RESULT", "TASK-RESULT", npc_ref="npc-director:one",
            personnel_id="00000000-0000-4000-8000-000000000101", authority_ref="AUTH:INVESTIGATIVE-START",
            world_tick=5, reason="NPC began assigned task", event_id="EV-START-ASSET",
            idempotency_key="bp16-start-asset-001", simulation_paused=False,
        )
        self.assertEqual(result["record_version"], 10)
        self.port.transaction.assert_called_once()
        self.port.save_in_transaction.assert_called_once()
        self.port.save.assert_not_called()

    def test_asset_dependent_start_rejects_expired_or_wrong_beneficiary_reservation(self):
        from contextlib import nullcontext
        from dataclasses import replace
        from runtime.bp16_npc_task_result_service import BP16NPCTaskResultError
        from runtime.bp42_game_access import GameAccessPolicy, GameGrant, GameActorKind, InMemoryGameAccessAudit
        task = replace(self.inv.tasks[0], status="ASSIGNED",
            owner_ref="npc-director:one",
            required_asset_refs=("ASSET-CAMERA-01",),
            asset_reservation_refs=(("ASSET-CAMERA-01", "RES-CAMERA-01"),))
        self.port.get_versioned.return_value = (replace(self.inv, tasks=(task,)), 9)
        self.access = GameAccessPolicy((
            GameGrant(GameActorKind.NPC_DIRECTOR, "write", "investigation:*", "start_npc_task"),
            GameGrant(GameActorKind.NPC_DIRECTOR, "read", "resource-asset:ASSET-CAMERA-01",
                      "npc_task_resource_reservation"),
        ), InMemoryGameAccessAudit(), "bp16-asset-start-deny")
        self.service._access = self.access
        connection = MagicMock()
        cursor = connection.cursor.return_value.__enter__.return_value
        cursor.fetchall.return_value = [(
            "RES-CAMERA-01", "ASSET-CAMERA-01", "TEST-UNIT",
            UUID("00000000-0000-4000-8000-000000000102"),
            "reserved", 1, 5, "BP16:INV-RESULT:TASK-RESULT",
        )]
        self.port.transaction.return_value = nullcontext(connection)
        self.port.save_in_transaction.return_value = {"record_version": 10, "replayed": False}
        with self.assertRaises(BP16NPCTaskResultError):
            self.service.start_task(
                "INV-RESULT", "TASK-RESULT", npc_ref="npc-director:one",
                personnel_id="00000000-0000-4000-8000-000000000101", authority_ref="AUTH:INVESTIGATIVE-START",
                world_tick=5, reason="NPC began assigned task", event_id="EV-START-ASSET-DENY",
                idempotency_key="bp16-start-asset-deny-001", simulation_paused=False,
            )
        self.port.save.assert_not_called()

    def test_start_replay_returns_prior_success_without_reapplying_transition(self):
        from dataclasses import replace
        assigned_task = replace(
            self.inv.tasks[0], status="ASSIGNED", owner_ref="npc-director:one"
        )
        assigned = replace(self.inv, tasks=(assigned_task,))
        self.port.get_versioned.return_value = (assigned, 9)
        args = {
            "npc_ref": "npc-director:one", "personnel_id": "00000000-0000-4000-8000-000000000101",
            "authority_ref": "AUTH:INVESTIGATIVE-START", "world_tick": 5,
            "reason": "NPC began assigned task", "event_id": "EV-START-DB",
            "idempotency_key": "bp16-start-001", "simulation_paused": False,
        }
        self.service.start_task("INV-RESULT", "TASK-RESULT", **args)
        changed = self.port.save.call_args.args[0]
        self.port.find_idempotent_snapshot.return_value = {
            "actor_ref": "npc-director:one", "effective_tick": 5,
            "reason": args["reason"], "source_refs": (),
            "snapshot": investigation_snapshot(changed), "record_version": 10,
        }
        self.port.get_versioned.reset_mock()
        self.port.save.reset_mock()
        replay = self.service.start_task("INV-RESULT", "TASK-RESULT", **args)
        self.assertTrue(replay["replayed"])
        self.assertEqual(replay["record_version"], 10)
        self.port.get_versioned.assert_not_called()
        self.port.save.assert_not_called()

    def test_result_replay_returns_prior_success_without_duplicate_event(self):
        args = {
            "npc_ref": "npc-director:one", "personnel_id": "00000000-0000-4000-8000-000000000101",
            "authority_ref": "AUTH:INVESTIGATIVE-RESULT", "world_tick": 5,
            "result_category": "NO_HIT",
            "result_summary": "No matching record located.",
            "result_source_refs": ("BP19:STATEMENT-1",),
            "reason": "NPC completed the assigned record check",
            "event_id": "EV-RESULT", "idempotency_key": "bp16-result-001",
            "simulation_paused": False,
        }
        self.service.record_result("INV-RESULT", "TASK-RESULT", **args)
        changed = self.port.save.call_args.args[0]
        self.port.find_idempotent_snapshot.return_value = {
            "actor_ref": "npc-director:one", "effective_tick": 5,
            "reason": args["reason"], "source_refs": (),
            "snapshot": investigation_snapshot(changed), "record_version": 10,
        }
        self.port.get_versioned.reset_mock()
        self.port.save.reset_mock()
        replay = self.service.record_result("INV-RESULT", "TASK-RESULT", **args)
        self.assertTrue(replay["replayed"])
        self.assertEqual(replay["result_category"], "NO_HIT")
        self.assertEqual(replay["record_version"], 10)
        self.port.get_versioned.assert_not_called()
        self.port.save.assert_not_called()

    def test_reused_idempotency_key_with_different_reason_is_rejected(self):
        from dataclasses import replace
        assigned_task = replace(
            self.inv.tasks[0], status="ASSIGNED", owner_ref="npc-director:one"
        )
        assigned = replace(self.inv, tasks=(assigned_task,))
        self.port.get_versioned.return_value = (assigned, 9)
        args = {
            "npc_ref": "npc-director:one", "personnel_id": "00000000-0000-4000-8000-000000000101",
            "authority_ref": "AUTH:INVESTIGATIVE-START", "world_tick": 5,
            "reason": "Original start reason", "event_id": "EV-START-DB",
            "idempotency_key": "bp16-start-conflict", "simulation_paused": False,
        }
        self.service.start_task("INV-RESULT", "TASK-RESULT", **args)
        changed = self.port.save.call_args.args[0]
        self.port.find_idempotent_snapshot.return_value = {
            "actor_ref": "npc-director:one", "effective_tick": 5,
            "reason": args["reason"], "source_refs": (),
            "snapshot": investigation_snapshot(changed), "record_version": 10,
        }
        with self.assertRaisesRegex(RuntimeError, "idempotency key conflicts"):
            self.service.start_task(
                "INV-RESULT", "TASK-RESULT", **{**args, "reason": "Altered reason"}
            )

    def test_asset_dependent_result_changes_reservations_and_snapshot_atomically_and_replays_exactly(self):
        from dataclasses import replace
        task = replace(self.inv.tasks[0],
            required_asset_refs=("ASSET-CAMERA-01",),
            asset_reservation_refs=(("ASSET-CAMERA-01", "RES-CAMERA-01"),))
        asset_inv = replace(self.inv, tasks=(task,))
        self.port.get_versioned.return_value = (asset_inv, 9)
        cursor = Mock()
        cursor.fetchone.return_value = (202,)
        cursor.fetchall.return_value = [(
            "RES-CAMERA-01", "ASSET-CAMERA-01", "TEST-UNIT",
            UUID("00000000-0000-4000-8000-000000000101"),
            "reserved", "BP16:INV-RESULT:TASK-RESULT",
        )]
        connection = MagicMock()
        connection.cursor.return_value.__enter__.return_value = cursor
        self.port.transaction.return_value = nullcontext(connection)
        self.port.save_in_transaction.return_value = {"record_version": 10, "replayed": False}
        changes = ({
            "asset_ref": "ASSET-CAMERA-01", "reservation_id": "RES-CAMERA-01",
            "action": "release", "authority_ref": "AUTH:ASSET-RELEASE",
            "bp09_decision_id": "TEST-BP30",
            "reason": "Release unused scene camera after task",
            "source_ref": "BP16:RELEASE-CAMERA-01",
            "idempotency_key": "release-camera-0001",
        },)
        result = self.submit(reservation_changes=changes)
        self.assertEqual(result["record_version"], 10)
        self.assertEqual(cursor.execute.call_count, 2)
        self.assertIn("bp09_read_asset_reservations", cursor.execute.call_args_list[0].args[0])
        self.assertIn("bp09_complete_asset_reservation", cursor.execute.call_args_list[1].args[0])
        params = cursor.execute.call_args_list[1].args[1]
        self.assertEqual(params[0], UUID("00000000-0000-4000-8000-000000000001"))
        self.assertEqual(params[1], UUID("00000000-0000-4000-8000-000000000002"))
        self.assertEqual(params[2], "TEST-BP30")
        self.assertEqual(params[3:6], (5, "RES-CAMERA-01", "cancelled"))
        saved = self.port.save_in_transaction.call_args.args[1]
        self.assertEqual(saved.tasks[0].asset_reservation_changes, (
            ("ASSET-CAMERA-01", "RES-CAMERA-01", "release", "AUTH:ASSET-RELEASE",
             "TEST-BP30", "Release unused scene camera after task",
             "BP16:RELEASE-CAMERA-01", "release-camera-0001"),
        ))
        self.assertEqual(self.authority.require_authority.call_count, 2)

        self.port.find_idempotent_snapshot.return_value = {
            "actor_ref": "npc-director:one", "effective_tick": 5,
            "reason": "NPC completed the assigned record check", "source_refs": (),
            "snapshot": investigation_snapshot(saved), "record_version": 10,
        }
        self.port.get_versioned.reset_mock()
        self.port.save_in_transaction.reset_mock()
        replay = self.submit(reservation_changes=changes)
        self.assertTrue(replay["replayed"])
        self.port.get_versioned.assert_not_called()
        self.port.save_in_transaction.assert_not_called()

        conflicting = ({**changes[0], "action": "fulfil"},)
        with self.assertRaisesRegex(RuntimeError, "reservation changes"):
            self.submit(reservation_changes=conflicting)

    def test_asset_reservation_state_without_task_requirements_fails_closed(self):
        from dataclasses import replace
        from runtime.bp16_npc_task_result_service import BP16NPCTaskResultError
        malformed = replace(self.inv.tasks[0],
            asset_reservation_refs=(("ASSET-CAMERA-01", "RES-CAMERA-01"),))
        self.port.get_versioned.return_value = (
            replace(self.inv, tasks=(malformed,)), 9
        )
        with self.assertRaisesRegex(BP16NPCTaskResultError, "cannot carry reservation state"):
            self.submit()
        self.port.save.assert_not_called()
        self.port.transaction.assert_not_called()

    def test_result_requires_bp42_bp30_bp06_bp08_and_director_context_then_persists(self):
        result = self.submit()
        self.assertEqual(result["record_version"], 10)
        self.assertEqual(result["result_category"], "NO_HIT")
        self.authority.require_authority.assert_called_once()
        self.readiness.read.assert_called_once_with("00000000-0000-4000-8000-000000000101", world_tick=5)
        self.port.save.assert_called_once()
        changed = self.port.save.call_args.args[0]
        self.assertEqual(changed.tasks[0].status, "COMPLETED")
        self.assertEqual(changed.tasks[0].result_category, "NO_HIT")
        self.assertEqual(self.port.save.call_args.kwargs["expected_version"], 9)

    def test_bp42_denial_precedes_all_investigation_and_readiness_access(self):
        denied = GameAccessPolicy((), InMemoryGameAccessAudit(), "bp16-deny-result")
        service = PostgresBP16NPCTaskResultService(
            self.port, self.readiness, denied, self.authority, self.context,
        )
        with self.assertRaises(PermissionError):
            service.record_result(
                "INV-RESULT", "TASK-RESULT",
                npc_ref="npc-director:one", personnel_id="00000000-0000-4000-8000-000000000101",
                authority_ref="AUTH", world_tick=5, result_category="NO_HIT",
                result_summary="No result", result_source_refs=(),
                reason="Denied", event_id="EV-DENY",
                idempotency_key="bp16-result-denied", simulation_paused=False,
            )
        self.port.get_versioned.assert_not_called()
        self.readiness.read.assert_not_called()
        self.authority.require_authority.assert_not_called()

    def test_result_rejects_wrong_owner_or_non_active_task(self):
        self.port.get_versioned.return_value = (self.inv, 9)
        with self.assertRaises(PermissionError):
            self.submit(npc_ref="npc-director:two")
        self.authority.require_authority.assert_called_once()
        self.port.save.assert_not_called()

    def test_bp42_source_read_denial_blocks_npc_result_before_database_access(self):
        denied = GameAccessPolicy(
            (GameGrant(GameActorKind.NPC_DIRECTOR, "write",
                       "investigation:*", "record_npc_task_result"),
             GameGrant(GameActorKind.NPC_DIRECTOR, "read",
                       "source:*", "npc_task_result_source", False)),
            InMemoryGameAccessAudit(), "bp16-deny-result-source",
        )
        service = PostgresBP16NPCTaskResultService(
            self.port, self.readiness, denied, self.authority, self.context,
        )
        with self.assertRaises(PermissionError):
            service.record_result(
                "INV-RESULT", "TASK-RESULT", npc_ref="npc-director:one",
                personnel_id="00000000-0000-4000-8000-000000000101", authority_ref="AUTH", world_tick=5,
                result_category="NO_HIT", result_summary="No result",
                result_source_refs=("BP19:STATEMENT-1",), reason="Denied source",
                event_id="EV-DENY-SOURCE", idempotency_key="bp16-deny-source",
                simulation_paused=False,
            )
        self.port.get_versioned.assert_not_called()
        self.readiness.read.assert_not_called()
        self.authority.require_authority.assert_not_called()
        self.assertFalse(denied._audit.records[-1].allowed)
        self.assertEqual(denied._audit.records[-1].resource,
                         "source:BP19:STATEMENT-1")

    def test_result_cannot_cite_unheld_source(self):
        with self.assertRaises(PermissionError):
            self.submit(result_source_refs=("BP21:UNHELD",))
        self.port.save.assert_not_called()

    def test_paused_simulation_blocks_result_before_database_read(self):
        with self.assertRaises(PermissionError):
            self.submit(simulation_paused=True)
        self.port.get_versioned.assert_not_called()


if __name__ == "__main__":
    unittest.main()
