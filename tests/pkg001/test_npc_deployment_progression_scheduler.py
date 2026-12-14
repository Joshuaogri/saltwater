import unittest

from runtime.kernel import InMemoryRuntimeStore, Lifecycle as RuntimeLifecycle, RuntimeKernel
from runtime.scheduling import InMemoryScheduleStore, TickScheduler
from runtime.simulation_director import SimulationDirector
from runtime.npc_deployment_progression_scheduler import register_npc_deployment_progression_schedule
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

    def test_shared_director_dispatches_deployment_progression_on_authoritative_tick(self):
        kernel = RuntimeKernel(InMemoryRuntimeStore())
        kernel.transition(RuntimeLifecycle.READY)
        kernel.close_bootstrap()
        kernel.transition(RuntimeLifecycle.RUNNING, player_present=True)
        deployment_id = uuid4()
        cursor = Cursor([(deployment_id, "authorised", 4, 5, "dispatch:INC-9", "INC-9")])
        class DomainLifecycle:
            def __init__(self):
                self.calls = []
            def transition(self, credential, target, **kwargs):
                self.calls.append((credential, target, kwargs))
                return {"deployment_id": target, "status": "issued"}
        domain_lifecycle = DomainLifecycle()
        scheduler = TickScheduler(kernel, InMemoryScheduleStore(), {})
        schedule_id, handler = register_npc_deployment_progression_schedule(
            scheduler, lambda: Connection(cursor), domain_lifecycle,
            "trusted-npc-lifecycle",
        )
        director = SimulationDirector(kernel, scheduler, max_schedules_per_cycle=1)
        kernel.advance_tick()
        result = director.run_cycle()
        self.assertEqual(result.schedules_dispatched, 1)
        self.assertEqual(result.schedule_results, (True,))
        self.assertEqual(handler.last_transitions[0]["status"], "issued")
        self.assertEqual(domain_lifecycle.calls[0][2]["command"], "issue")
        self.assertGreater(schedule_id, 0)

    def test_shared_director_freezes_deployment_progression_when_paused(self):
        kernel = RuntimeKernel(InMemoryRuntimeStore())
        kernel.transition(RuntimeLifecycle.READY)
        kernel.close_bootstrap()
        kernel.transition(RuntimeLifecycle.RUNNING, player_present=True)
        class DomainLifecycle:
            def __init__(self):
                self.calls = []
            def transition(self, *args, **kwargs):
                self.calls.append((args, kwargs))
                return {}
        domain_lifecycle = DomainLifecycle()
        cursor = Cursor([])
        scheduler = TickScheduler(kernel, InMemoryScheduleStore(), {})
        register_npc_deployment_progression_schedule(
            scheduler, lambda: Connection(cursor), domain_lifecycle,
            "trusted-npc-lifecycle",
        )
        director = SimulationDirector(kernel, scheduler, max_schedules_per_cycle=1)
        kernel.transition(RuntimeLifecycle.PAUSED)
        result = director.run_cycle()
        self.assertEqual(result.schedules_dispatched, 0)
        self.assertIsNone(cursor.query)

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
