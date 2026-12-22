import unittest
from types import SimpleNamespace

from runtime.npc_dispatch_assignment_scheduler import NPCDispatchAssignmentScheduleHandler


class Cursor:
    def __init__(self, rows):
        self.rows = rows
        self.query = None
        self.params = None

    def execute(self, query, params):
        self.query, self.params = query, params

    def fetchall(self):
        return self.rows

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False


class Connection:
    def __init__(self, cursor):
        self._cursor = cursor

    def cursor(self):
        return self._cursor

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False


class Assignment:
    @staticmethod
    def supported_category_codes():
        return ("burglary", "traffic")

    def __init__(self, failures=()):
        self.calls = []
        self.failures = set(failures)

    def assign(self, credential, incident_id, *, assignment_slot=1, excluded_unit_ids=()):
        self.calls.append((credential, incident_id, assignment_slot, excluded_unit_ids))
        if incident_id in self.failures:
            from runtime.bp11_dispatch_assignment import DispatchAssignmentError
            raise DispatchAssignmentError(
                "No available, staffed, supervised and equipped unit can respond."
            )
        return {"incident_id": incident_id, "status": "authorised"}


class NPCDispatchAssignmentScheduleTests(unittest.TestCase):
    def test_reads_assessed_queue_and_creates_durable_assignments(self):
        cursor = Cursor([(12, 1, []), (13, 2, ["SWPS-UNIT-A"])])
        assignment = Assignment()
        handler = NPCDispatchAssignmentScheduleHandler(
            lambda: Connection(cursor), assignment, "trusted-npc-dispatcher"
        )
        result = handler(
            SimpleNamespace(owner_domain="police", subject_ref="npc-dispatch-assignment"),
            world_tick=44,
        )
        self.assertTrue(result.success)
        self.assertEqual(assignment.calls, [
            ("trusted-npc-dispatcher", 12, 1, ()),
            ("trusted-npc-dispatcher", 13, 2, ("SWPS-UNIT-A",))
        ])
        self.assertIn("sw_incident.incident_current", cursor.query)
        self.assertIn("sw_police.unit_deployment", cursor.query)
        self.assertIn("history.latest_status='rejected'", cursor.query)
        self.assertIn("history.excluded_unit_ids", cursor.query)
        self.assertEqual(cursor.params, (["burglary", "traffic"], 10))
        self.assertEqual(len(handler.last_assigned), 2)

    def test_unavailable_unit_leaves_incident_queued_without_blocking_other_work(self):
        cursor = Cursor([(12, 2, ["SWPS-UNIT-A"]), (13, 1, [])])
        assignment = Assignment(failures=(12,))
        handler = NPCDispatchAssignmentScheduleHandler(
            lambda: Connection(cursor), assignment, "trusted-npc-dispatcher"
        )
        result = handler(
            SimpleNamespace(owner_domain="police", subject_ref="npc-dispatch-assignment"),
            world_tick=45,
        )
        self.assertTrue(result.success)
        self.assertEqual(len(handler.last_assigned), 1)
        self.assertEqual(handler.last_assigned[0]["incident_id"], 13)
        self.assertEqual(assignment.calls, [
            ("trusted-npc-dispatcher", 12, 2, ("SWPS-UNIT-A",)),
            ("trusted-npc-dispatcher", 13, 1, ()),
        ])

    def test_refusal_retry_uses_latest_assignment_slot_and_rejected_outcome_only(self):
        cursor = Cursor([])
        assignment = Assignment()
        handler = NPCDispatchAssignmentScheduleHandler(
            lambda: Connection(cursor), assignment, "trusted-npc-dispatcher"
        )
        result = handler(
            SimpleNamespace(owner_domain="police", subject_ref="npc-dispatch-assignment"),
            world_tick=46,
        )
        self.assertTrue(result.success)
        self.assertEqual(assignment.calls, [])
        self.assertIn("COALESCE(max(", cursor.query)
        self.assertIn("dispatch:'||i.incident_ref||':additional:", cursor.query)
        self.assertIn("array_agg(", cursor.query)
        self.assertIn("ORDER BY", cursor.query)
        self.assertIn("history.latest_status='rejected'", cursor.query)
        self.assertIn("history.next_slot<=10", cursor.query)
        self.assertEqual(handler.last_assigned, ())

    def test_rejected_deployment_retries_on_next_slot_excluding_refusing_unit(self):
        # The query returns only incidents whose latest deployment outcome is
        # rejected; the scheduler must carry the next slot and refusal history
        # into the durable assignment service.
        cursor = Cursor([(21, 2, ["SWPS-UNIT-REFUSED"])])
        assignment = Assignment()
        handler = NPCDispatchAssignmentScheduleHandler(
            lambda: Connection(cursor), assignment, "trusted-npc-dispatcher"
        )
        result = handler(
            SimpleNamespace(owner_domain="police", subject_ref="npc-dispatch-assignment"),
            world_tick=47,
        )
        self.assertTrue(result.success)
        self.assertEqual(assignment.calls, [
            ("trusted-npc-dispatcher", 21, 2, ("SWPS-UNIT-REFUSED",))
        ])
        self.assertEqual(handler.last_assigned, ({
            "incident_id": 21, "status": "authorised"
        },))

    def test_wrong_schedule_subject_fails_without_database_access(self):
        cursor = Cursor([])
        handler = NPCDispatchAssignmentScheduleHandler(
            lambda: Connection(cursor), Assignment(), "trusted-npc-dispatcher"
        )
        result = handler(
            SimpleNamespace(owner_domain="police", subject_ref="other"),
            world_tick=45,
        )
        self.assertFalse(result.success)
        self.assertIsNone(cursor.query)


if __name__ == "__main__":
    unittest.main()