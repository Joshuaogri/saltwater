import unittest
from types import SimpleNamespace
from uuid import uuid4

from runtime.npc_deployment_progression_scheduler import (
    NPCDeploymentProgressionScheduleHandler,
)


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


class Lifecycle:
    def __init__(self):
        self.calls = []

    def transition(self, credential, deployment_id, **kwargs):
        self.calls.append((credential, deployment_id, kwargs))
        return {"deployment_id": deployment_id, "status": {
            "issue": "issued", "acknowledge": "acknowledged",
            "mobilise": "mobilising",
        }[kwargs["command"]]}


class NPCDeploymentProgressionTests(unittest.TestCase):
    def test_advances_only_one_nonterminal_stage_for_each_due_deployment(self):
        deployment_id = uuid4()
        cursor = Cursor([
            (deployment_id, "issued", 10, 11, "dispatch:INC-1", "INC-1"),
            (uuid4(), "acknowledged", 12, 13, "dispatch:INC-2", "INC-2"),
        ])
        lifecycle = Lifecycle()
        handler = NPCDeploymentProgressionScheduleHandler(
            lambda: Connection(cursor), lifecycle, "trusted-npc-lifecycle"
        )
        result = handler(
            SimpleNamespace(owner_domain="police", subject_ref="npc-deployment-progression"),
            world_tick=14,
        )
        self.assertTrue(result.success)
        self.assertEqual([call[2]["command"] for call in lifecycle.calls],
                         ["acknowledge", "mobilise"])
        self.assertEqual(lifecycle.calls[0][2]["expected_status"], "issued")
        self.assertEqual(lifecycle.calls[1][2]["expected_status"], "acknowledged")
        self.assertEqual(lifecycle.calls[0][2]["effective_tick"], 14)
        self.assertTrue(all("npc-deployment:" in c[2]["idempotency_key"] for c in lifecycle.calls))
        self.assertIn("unit_deployment_event", cursor.query)
        self.assertEqual(cursor.params, (14, 20))

    def test_does_not_mark_arrival_or_completion(self):
        self.assertEqual(
            {"authorised", "issued", "acknowledged"},
            set(__import__("runtime.npc_deployment_progression_scheduler", fromlist=["_NEXT"])._NEXT),
        )
        self.assertNotIn("active", __import__(
            "runtime.npc_deployment_progression_scheduler", fromlist=["_NEXT"]
        )._NEXT)

    def test_wrong_subject_does_not_touch_database(self):
        cursor = Cursor([])
        handler = NPCDeploymentProgressionScheduleHandler(
            lambda: Connection(cursor), Lifecycle(), "trusted-npc-lifecycle"
        )
        result = handler(
            SimpleNamespace(owner_domain="police", subject_ref="other"),
            world_tick=14,
        )
        self.assertFalse(result.success)
        self.assertIsNone(cursor.query)


if __name__ == "__main__":
    unittest.main()
