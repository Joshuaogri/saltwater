import unittest
from contextlib import nullcontext
from types import SimpleNamespace
from unittest.mock import MagicMock, Mock, patch
from uuid import UUID

from runtime.bp16_npc_assignment_service import BP16NPCAssignmentError, PostgresBP16NPCAssignmentService
from runtime.bp16_npc_investigation_supervisor import BP16NPCInvestigationSupervisor
from runtime.bp16_investigation import create_investigation, add_task
from runtime.bp42_game_access import GameAccessPolicy, GameActorKind, GameGrant, InMemoryGameAccessAudit


class BP16NPCAssignmentServiceTests(unittest.TestCase):
    def setUp(self):
        self.inv = create_investigation(
            investigation_id="INV-READY", case_id="CASE-READY",
            title="Readiness test", actor_ref="player", tick=1,
        )
        self.inv = add_task(
            self.inv, task_id="TASK-READY", description="Check a supplied record",
            actor_ref="player", tick=2, reason="Player instruction",
            required_capabilities=("records",),
            required_authorities=("case-read",),
        )
        self.port = Mock()
        self.port.get.return_value = self.inv
        self.port.get_versioned.return_value = (self.inv, 7)
        self.port.find_idempotent_snapshot.return_value = None
        self.port.save.return_value = {
            "record_version": self.inv.version + 1, "replayed": False,
        }
        self.readiness = Mock()
        self.readiness.read.return_value = SimpleNamespace(
            eligible=True, personnel_id="00000000-0000-4000-8000-000000000101", world_tick=3,
            personnel_state="active",
            roster_state="eligible_for_controlled_assignment_only",
            unit_id="SWPS-UNIT-PATROL",
        )
        self.authority = Mock()
        self.context = lambda investigation_id, npc_ref, tick: {
            "personnel_id": "00000000-0000-4000-8000-000000000101",
            "capabilities": ("records",),
            "authorities": ("case-read",),
            "known_source_refs": (),
            "simulation_paused": False,
            "bp09_session_id": "00000000-0000-4000-8000-000000000001",
            "bp09_principal_id": "00000000-0000-4000-8000-000000000002",
        }
        self.access = GameAccessPolicy(
            (GameGrant(GameActorKind.PLAYER, "write", "investigation:*",
                       "npc_task_assignment"),
             GameGrant(GameActorKind.PLAYER, "write", "investigation:*",
                       "assign_investigative_task")),
            InMemoryGameAccessAudit(), "bp16-npc-test",
        )
        self.service = PostgresBP16NPCAssignmentService(
            self.port, self.readiness, self.access, self.authority, self.context,
        )

    @patch("runtime.bp16_npc_assignment_service.assign_npc_task")
    def test_assignment_requires_bp30_bp06_bp08_and_director_context(self, assign):
        changed = Mock(version=self.inv.version + 1)
        assign.return_value = changed
        result = self.service.assign(
            "INV-READY", "TASK-READY", npc_ref="npc-director:one",
            personnel_id="00000000-0000-4000-8000-000000000101", actor_ref="player",
            authority_ref="BP30:DECISION:INVESTIGATION", world_tick=3,
            reason="NPC Director assignment", event_id="EV-READY",
            idempotency_key="bp16-npc-ready-001", simulation_paused=False,
        )
        self.authority.require_authority.assert_called_once()
        self.readiness.read.assert_called_once_with("00000000-0000-4000-8000-000000000101", world_tick=3)
        assign.assert_called_once()
        self.port.save.assert_called_once()
        self.assertEqual(self.port.save.call_args.kwargs["expected_version"], 7)
        self.assertEqual(result["bp06_personnel_state"], "active")
        self.assertEqual(result["bp08_roster_state"],
            "eligible_for_controlled_assignment_only")

    def test_asset_dependent_assignment_reserves_and_saves_on_one_shared_transaction(self):
        from runtime.bp16_investigation import add_task
        self.inv = add_task(self.inv, task_id="TASK-ASSET",
            description="Photograph a controlled scene", actor_ref="player",
            tick=2, reason="Create asset-dependent work",
            required_capabilities=("records",),
            required_asset_refs=("ASSET-CAMERA-01", "ASSET-VAN-02"))
        self.port.get_versioned.return_value = (self.inv, 7)
        cursor = Mock()
        cursor.fetchone.return_value = (101,)
        connection = MagicMock()
        connection.cursor.return_value.__enter__.return_value = cursor
        self.port.transaction.return_value = nullcontext(connection)
        self.port.save_in_transaction.return_value = {
            "record_version": 8, "replayed": False,
        }
        reservations = (
            {"asset_ref":"ASSET-CAMERA-01","reservation_id":"RES-CAMERA-01",
             "reserved_for_ref":"00000000-0000-4000-8000-000000000101","expires_tick":20,
             "authority_ref":"AUTH-CAMERA","bp09_decision_id":"BP30:DECISION:CAMERA","reason":"Reserve scene camera for task",
             "source_ref":"BP16:RES-CAMERA-01","idempotency_key":"reserve-camera-001"},
            {"asset_ref":"ASSET-VAN-02","reservation_id":"RES-VAN-02",
             "reserved_for_ref":"00000000-0000-4000-8000-000000000101","expires_tick":20,
             "authority_ref":"AUTH-VAN","bp09_decision_id":"BP30:DECISION:VAN","reason":"Reserve scene vehicle for task",
             "source_ref":"BP16:RES-VAN-02","idempotency_key":"reserve-van-0001"},
        )
        result = self.service.assign(
            "INV-READY", "TASK-ASSET", npc_ref="npc-director:one",
            personnel_id="00000000-0000-4000-8000-000000000101", actor_ref="player",
            authority_ref="BP30:DECISION:INVESTIGATION", world_tick=3,
            reason="NPC Director asset assignment", event_id="EV-ASSET",
            idempotency_key="bp16-asset-assignment-001", simulation_paused=False,
            asset_reservations=reservations,
        )
        self.assertEqual(result["record_version"], 8)
        self.assertEqual(cursor.execute.call_count, 2)
        self.assertIn("bp09_reserve_asset", cursor.execute.call_args_list[0].args[0])
        self.assertIn("bp09_reserve_asset", cursor.execute.call_args_list[1].args[0])
        first_params = cursor.execute.call_args_list[0].args[1]
        self.assertEqual(first_params[0], UUID("00000000-0000-4000-8000-000000000001"))
        self.assertEqual(first_params[1], UUID("00000000-0000-4000-8000-000000000002"))
        self.assertEqual(first_params[2], "BP30:DECISION:CAMERA")
        self.assertEqual(first_params[3:10], (
            3, "RES-CAMERA-01", "ASSET-CAMERA-01", "SWPS-UNIT-PATROL",
            UUID("00000000-0000-4000-8000-000000000101"), 3, 20,
        ))
        self.assertEqual(first_params[10], "BP16 investigative task TASK-ASSET")
        saved = self.port.save_in_transaction.call_args.args[1]
        saved_task = next(task for task in saved.tasks if task.task_id == "TASK-ASSET")
        self.assertEqual(saved_task.asset_reservation_refs, (
            ("ASSET-CAMERA-01", "RES-CAMERA-01"),
            ("ASSET-VAN-02", "RES-VAN-02"),
        ))
        self.port.save.assert_not_called()
        self.assertEqual(self.authority.require_authority.call_count, 3)

    def test_asset_dependent_assignment_replay_returns_prior_success_without_second_reservation(self):
        from runtime.bp16_investigation import add_task, investigation_snapshot
        self.inv = add_task(self.inv, task_id="TASK-ASSET-REPLAY",
            description="Use a scene vehicle", actor_ref="player", tick=2,
            reason="Create asset-dependent work",
            required_asset_refs=("ASSET-VAN-02",))
        self.port.get_versioned.return_value = (self.inv, 7)
        cursor = Mock()
        cursor.fetchone.return_value = (101,)
        connection = MagicMock()
        connection.cursor.return_value.__enter__.return_value = cursor
        self.port.transaction.return_value = nullcontext(connection)
        self.port.save_in_transaction.return_value = {"record_version": 8, "replayed": False}
        reservations = ({
            "asset_ref":"ASSET-VAN-02","reservation_id":"RES-VAN-REPLAY",
            "reserved_for_ref":"00000000-0000-4000-8000-000000000101","expires_tick":20,
            "authority_ref":"AUTH-VAN","bp09_decision_id":"BP30:DECISION:VAN","reason":"Reserve scene vehicle for task",
            "source_ref":"BP16:RES-VAN-REPLAY","idempotency_key":"reserve-van-replay-1"},
        )
        args = {
            "npc_ref":"npc-director:one","personnel_id":"00000000-0000-4000-8000-000000000101","actor_ref":"player",
            "authority_ref":"AUTH:INVESTIGATION","world_tick":3,
            "reason":"NPC Director asset assignment","event_id":"EV-ASSET-REPLAY",
            "idempotency_key":"bp16-asset-assignment-replay","simulation_paused":False,
            "asset_reservations":reservations,
        }
        self.service.assign("INV-READY", "TASK-ASSET-REPLAY", **args)
        saved = self.port.save_in_transaction.call_args.args[1]
        self.port.find_idempotent_snapshot.return_value = {
            "actor_ref":"player","effective_tick":3,"reason":args["reason"],
            "source_refs":(),"snapshot":investigation_snapshot(saved),"record_version":8,
        }
        self.port.get_versioned.return_value = (saved, 8)
        self.port.transaction.reset_mock()
        self.port.save_in_transaction.reset_mock()
        replay = self.service.assign("INV-READY", "TASK-ASSET-REPLAY", **args)
        self.assertTrue(replay["replayed"])
        self.assertEqual(replay["record_version"], 8)
        self.port.transaction.assert_called_once()
        self.port.save_in_transaction.assert_not_called()

    def test_asset_dependent_assignment_fails_closed_without_exact_reservation_coverage(self):
        from runtime.bp16_investigation import add_task
        self.inv = add_task(self.inv, task_id="TASK-ASSET-REQUIRED",
            description="Use a scene vehicle", actor_ref="player", tick=2,
            reason="Create asset-dependent work",
            required_asset_refs=("ASSET-VAN-02",))
        self.port.get_versioned.return_value = (self.inv, 7)
        with self.assertRaisesRegex(BP16NPCAssignmentError, "cover every required asset"):
            self.service.assign(
                "INV-READY", "TASK-ASSET-REQUIRED", npc_ref="npc-director:one",
                personnel_id="00000000-0000-4000-8000-000000000101", actor_ref="player",
                authority_ref="AUTH", world_tick=3, reason="Assignment",
                event_id="EV-ASSET-REQUIRED", idempotency_key="bp16-asset-required",
                simulation_paused=False, asset_reservations=(),
            )
        self.port.save.assert_not_called()
        self.port.transaction.assert_not_called()

    def test_bp42_denial_precedes_investigation_and_all_readiness_lookups(self):
        denied = GameAccessPolicy((), InMemoryGameAccessAudit(), "bp16-deny")
        service = PostgresBP16NPCAssignmentService(
            self.port, self.readiness, denied, self.authority, self.context,
        )
        with self.assertRaises(PermissionError):
            service.assign(
                "INV-READY", "TASK-READY", npc_ref="npc-director:one",
                personnel_id="00000000-0000-4000-8000-000000000101", actor_ref="player",
                authority_ref="AUTH", world_tick=3, reason="Denied",
                event_id="EV-DENY", idempotency_key="bp16-npc-denied",
                simulation_paused=False,
            )
        self.port.get_versioned.assert_not_called()
        self.readiness.read.assert_not_called()
        self.authority.require_authority.assert_not_called()

    def test_paused_simulation_and_non_director_cannot_assign(self):
        with self.assertRaises(PermissionError):
            self.service.assign(
                "INV-READY", "TASK-READY", npc_ref="npc-director:one",
                personnel_id="00000000-0000-4000-8000-000000000101", actor_ref="player",
                authority_ref="AUTH", world_tick=3, reason="Paused",
                event_id="EV-1", idempotency_key="bp16-npc-ready-002",
                simulation_paused=True,
            )
        with self.assertRaises(PermissionError):
            self.service.assign(
                "INV-READY", "TASK-READY", npc_ref="player",
                personnel_id="00000000-0000-4000-8000-000000000101", actor_ref="player",
                authority_ref="AUTH", world_tick=3, reason="Invalid actor",
                event_id="EV-2", idempotency_key="bp16-npc-ready-003",
                simulation_paused=False,
            )
        self.port.save.assert_not_called()



    def test_supervisor_freezes_without_calling_npc_director_when_paused_or_player_absent(self):
        calls = []
        class Assignment:
            def assign(self, *args, **kwargs):
                raise AssertionError("assignment must not run while frozen")
        def proposal(tick):
            calls.append(tick)
            return None
        supervisor = BP16NPCInvestigationSupervisor(Assignment(), proposal)
        paused = supervisor.run_cycle(world_tick=10, simulation_paused=True)
        absent = supervisor.run_cycle(world_tick=10, player_present=False)
        self.assertEqual(paused["status"], "FROZEN")
        self.assertEqual(absent["status"], "FROZEN")
        self.assertEqual(calls, [])

    def test_supervisor_uses_npc_director_proposal_provider_and_runs_one_assignment(self):
        class Assignment:
            def __init__(self): self.calls = []
            def assign(self, *args, **kwargs):
                self.calls.append((args, kwargs))
                return {"investigation_id": args[0], "task_id": args[1], "record_version": 3}
        assignment = Assignment()
        proposal = {
            "investigation_id": "INV-READY", "task_id": "TASK-READY",
            "npc_ref": "npc-director:one", "personnel_id": "00000000-0000-4000-8000-000000000101",
            "actor_ref": "player", "authority_ref": "AUTH",
            "reason": "Director assignment", "event_id": "EV-SUP",
            "idempotency_key": "bp16-supervisor-001", "simulation_paused": False,
        }
        supervisor = BP16NPCInvestigationSupervisor(assignment, lambda tick: proposal)
        result = supervisor.run_cycle(world_tick=5)
        self.assertEqual(result["status"], "ASSIGNED")
        self.assertEqual(result["world_tick"], 5)
        self.assertEqual(len(assignment.calls), 1)

    def test_supervisor_passes_explicit_asset_reservations_to_assignment_service(self):
        class Assignment:
            def __init__(self): self.calls = []
            def assign(self, *args, **kwargs):
                self.calls.append((args, kwargs))
                return {"investigation_id": args[0], "task_id": args[1], "record_version": 4}
        assignment = Assignment()
        reservations = ({
            "asset_ref": "ASSET-CAMERA-01",
            "reservation_id": "RES-CAMERA-01",
            "reserved_for_ref": "00000000-0000-4000-8000-000000000101",
            "expires_tick": 20,
            "authority_ref": "AUTH-CAMERA",
            "bp09_decision_id": "BP30:DECISION:CAMERA",
            "reason": "Reserve scene camera for task",
            "source_ref": "BP16:RES-CAMERA-01",
            "idempotency_key": "reserve-camera-001",
        },)
        proposal = {
            "investigation_id": "INV-READY", "task_id": "TASK-READY",
            "npc_ref": "npc-director:one",
            "personnel_id": "00000000-0000-4000-8000-000000000101",
            "actor_ref": "player", "authority_ref": "AUTH",
            "reason": "Director assignment", "event_id": "EV-SUP-ASSET",
            "idempotency_key": "bp16-supervisor-asset-001",
            "simulation_paused": False, "asset_reservations": reservations,
        }
        supervisor = BP16NPCInvestigationSupervisor(assignment, lambda tick: proposal)
        result = supervisor.run_cycle(world_tick=5)
        self.assertEqual(result["status"], "ASSIGNED")
        self.assertEqual(assignment.calls[0][1]["asset_reservations"], reservations)

    def test_supervisor_routes_start_and_result_proposals_to_durable_task_service(self):
        class Assignment:
            def assign(self, *args, **kwargs):
                raise AssertionError("task action should be selected when no assignment is proposed")
        class TaskService:
            def __init__(self): self.calls = []
            def start_task(self, *args, **kwargs):
                self.calls.append(("START_TASK", args, kwargs))
                return {"task_id": args[1], "record_version": 4}
            def record_result(self, *args, **kwargs):
                self.calls.append(("RECORD_RESULT", args, kwargs))
                return {"task_id": args[1], "record_version": 5}
        task_service = TaskService()
        proposals = [
            {
                "action": "START_TASK", "investigation_id": "INV-READY",
                "task_id": "TASK-READY", "npc_ref": "npc-director:one",
                "personnel_id": "00000000-0000-4000-8000-000000000101", "authority_ref": "AUTH",
                "reason": "NPC starts assigned work", "event_id": "EV-START",
                "idempotency_key": "bp16-start-cycle-1", "simulation_paused": False,
            },
            {
                "action": "RECORD_RESULT", "investigation_id": "INV-READY",
                "task_id": "TASK-READY", "npc_ref": "npc-director:one",
                "personnel_id": "00000000-0000-4000-8000-000000000101", "authority_ref": "AUTH",
                "reason": "NPC records outcome", "event_id": "EV-RESULT",
                "idempotency_key": "bp16-result-cycle-2", "simulation_paused": False,
                "result_category": "NO_HIT", "result_summary": "No match located.",
                "result_source_refs": ("BP19:RECORD-1",),
            },
        ]
        supervisor = BP16NPCInvestigationSupervisor(
            Assignment(), lambda tick: None, task_service=task_service,
            next_task_action=lambda tick: proposals.pop(0),
        )
        started = supervisor.run_cycle(world_tick=6)
        completed = supervisor.run_cycle(world_tick=7)
        self.assertEqual(started["status"], "STARTED")
        self.assertEqual(started["record_version"], 4)
        self.assertEqual(completed["status"], "RESULT_RECORDED")
        self.assertEqual(completed["record_version"], 5)
        self.assertEqual([call[0] for call in task_service.calls],
                         ["START_TASK", "RECORD_RESULT"])
        self.assertEqual(task_service.calls[0][2]["world_tick"], 6)
        self.assertEqual(task_service.calls[1][2]["result_source_refs"],
                         ("BP19:RECORD-1",))

    def test_supervisor_fails_closed_for_malformed_or_unsupported_task_actions(self):
        class Assignment:
            def assign(self, *args, **kwargs): raise AssertionError
        class TaskService:
            def start_task(self, *args, **kwargs): raise AssertionError
            def record_result(self, *args, **kwargs): raise AssertionError
        supervisor = BP16NPCInvestigationSupervisor(
            Assignment(), lambda tick: None, task_service=TaskService(),
            next_task_action=lambda tick: {"action": "DELETE_TASK"},
        )
        with self.assertRaises(ValueError):
            supervisor.run_cycle(world_tick=1)

    def test_supervisor_preserves_blocked_work_without_fallback_assignment(self):
        class Assignment:
            def assign(self, *args, **kwargs):
                raise PermissionError("BP08 roster is not ready")
        proposal = {
            "investigation_id": "INV-READY", "task_id": "TASK-READY",
            "npc_ref": "npc-director:one", "personnel_id": "00000000-0000-4000-8000-000000000101",
            "actor_ref": "player", "authority_ref": "AUTH",
            "reason": "Director assignment", "event_id": "EV-SUP",
            "idempotency_key": "bp16-supervisor-002", "simulation_paused": False,
        }
        supervisor = BP16NPCInvestigationSupervisor(Assignment(), lambda tick: proposal)
        result = supervisor.run_cycle(world_tick=5)
        self.assertEqual(result["status"], "BLOCKED")
        self.assertIn("BP08 roster is not ready", result["reason"])

    def test_director_identity_mismatch_and_unknown_pause_state_fail_closed(self):
        self.service._director_context = lambda *args: {
            "personnel_id": "PERS-OTHER", "capabilities": ("records",),
            "authorities": ("case-read",), "known_source_refs": (),
            "simulation_paused": False,
        }
        with self.assertRaises(BP16NPCAssignmentError):
            self.service.assign(
                "INV-READY", "TASK-READY", npc_ref="npc-director:one",
                personnel_id="00000000-0000-4000-8000-000000000101", actor_ref="player",
                authority_ref="AUTH", world_tick=3, reason="Mismatch",
                event_id="EV-3", idempotency_key="bp16-npc-ready-004",
                simulation_paused=False,
            )
        self.port.save.assert_not_called()


    def test_assignment_rejects_deceased_separated_and_unavailable_personnel_before_director_work(self):
        for state in ("deceased", "separated", "unavailable"):
            with self.subTest(personnel_state=state):
                self.readiness.read.return_value = SimpleNamespace(
                    eligible=False, personnel_id="00000000-0000-4000-8000-000000000101", world_tick=3,
                    personnel_state=state,
                    npc_career_active=False,
                    player_bound=False,
                    roster_state="no_verified_active_BP08_roster_assignment",
                )
                self.port.save.reset_mock()
                with self.assertRaises(PermissionError):
                    self.service.assign(
                        "INV-READY", "TASK-READY", npc_ref="npc-director:one",
                        personnel_id="00000000-0000-4000-8000-000000000101", actor_ref="player",
                        authority_ref="AUTH", world_tick=3, reason="Readiness rejection",
                        event_id=f"EV-{state.upper()}",
                        idempotency_key=f"bp16-reject-{state}",
                        simulation_paused=False,
                    )
                self.port.save.assert_not_called()


if __name__ == "__main__":
    unittest.main()
