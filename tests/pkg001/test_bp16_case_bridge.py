import unittest

from runtime.bp15_case_management import create_case
from runtime.bp16_investigation import create_investigation, add_task, update_task
from runtime.bp16_case_bridge import BP16CaseBridgeError, route_case_transition, route_investigation_activity
from runtime.bp42_game_access import GameAccessPolicy, GameGrant, GameActorKind, InMemoryGameAccessAudit


class BP16CaseBridgeTests(unittest.TestCase):
    def setUp(self):
        self.case = create_case(case_id="CASE-BRIDGE-15", title="Case lifecycle bridge",
            creation_basis="Player registered case", actor_ref="player", tick=1,
            owner_ref="npc-director:case-owner")
        self.inv = create_investigation(investigation_id="INV-BRIDGE-15",
            case_id=self.case.case_id, title="Case-linked investigation",
            actor_ref="player", tick=1)
        self.inv = add_task(self.inv, task_id="TASK-OPEN", description="Preserve open work",
            actor_ref="player", tick=2, reason="Player instruction")
        self.inv = add_task(self.inv, task_id="TASK-COMPLETE", description="Preserve concluded work",
            actor_ref="player", tick=3, reason="Completed historical task")
        self.inv = update_task(
            self.inv, task_id="TASK-COMPLETE", new_status="ASSIGNED",
            owner_ref="npc-director:one", actor_ref="player", tick=4,
            reason="Assign", event_id="TASK-COMPLETE:ASSIGN")
        self.inv = __import__("runtime.bp16_investigation", fromlist=["update_task"]).update_task(
            self.inv, task_id="TASK-COMPLETE", new_status="IN_PROGRESS",
            actor_ref="npc-director:one", tick=5, reason="Start",
            event_id="TASK-COMPLETE:START")
        self.inv = __import__("runtime.bp16_investigation", fromlist=["update_task"]).update_task(
            self.inv, task_id="TASK-COMPLETE", new_status="COMPLETED",
            actor_ref="npc-director:one", tick=6, reason="Complete",
            event_id="TASK-COMPLETE:DONE", result_category="SUCCESS",
            result_summary="Historical task completed")
        self.policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "write", "investigation:INV-BRIDGE-15",
                "bp15_case_transition", True),
        ), InMemoryGameAccessAudit())

    def test_case_close_and_reopen_are_routed_to_bp15_without_mutating_bp16_work(self):
        inv, closed_case = route_case_transition(self.inv, self.case,
            new_state="CLOSED", actor_ref="player", tick=7,
            reason="Player closes the case", event_id="CASE-CLOSE",
            access_policy=self.policy)
        self.assertEqual(closed_case.state, "CLOSED")
        self.assertEqual(inv.status, self.inv.status)
        self.assertEqual(inv.tasks, self.inv.tasks)
        self.assertIn("BP15 case transition REGISTERED -> CLOSED", inv.events[-1].reason)

        reopened_inv, reopened_case = route_case_transition(inv, closed_case,
            new_state="ACTIVE", actor_ref="player", tick=8,
            reason="Player explicitly reopens the case", event_id="CASE-REOPEN",
            access_policy=self.policy)
        self.assertEqual(reopened_case.state, "ACTIVE")
        self.assertEqual(reopened_inv.tasks, self.inv.tasks)
        self.assertEqual(reopened_inv.events[-1].source_refs, (self.case.case_id,))

    def test_investigation_activity_is_appended_to_bp15_chronology_without_state_change(self):
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "write", "investigation:INV-BRIDGE-15",
                "bp15_case_chronology", True),
        ), InMemoryGameAccessAudit())
        inv, case = route_investigation_activity(self.inv, self.case,
            activity_ref="LEAD:LEAD-1", source_refs=("BP19:INTERVIEW-1",),
            actor_ref="player", tick=7, reason="Record investigative activity",
            event_id="CASE-CHRON-1", access_policy=policy)
        self.assertEqual(case.state, self.case.state)
        event = case.events[-1]
        self.assertEqual(event.event_type, "INVESTIGATION_ACTIVITY_RECORDED")
        self.assertIn(("investigation_id", "INV-BRIDGE-15"), event.details)
        self.assertEqual(inv.events[-1].source_refs,
            (self.case.case_id, "BP19:INTERVIEW-1"))

    def test_mismatched_parent_and_denied_actor_fail_closed(self):
        other = create_case(case_id="CASE-OTHER", title="Other", creation_basis="Other",
            actor_ref="player", tick=1)
        with self.assertRaises(BP16CaseBridgeError):
            route_case_transition(self.inv, other, new_state="CLOSED",
                actor_ref="player", tick=3, reason="Wrong case", event_id="WRONG",
                access_policy=self.policy)
        with self.assertRaises(BP16CaseBridgeError):
            route_case_transition(self.inv, self.case, new_state="CLOSED",
                actor_ref="player", tick=3, reason="No permission", event_id="DENIED",
                access_policy=GameAccessPolicy((), InMemoryGameAccessAudit()))


if __name__ == "__main__":
    unittest.main()
