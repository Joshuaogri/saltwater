import unittest
from types import SimpleNamespace
from unittest.mock import Mock

from runtime.bp10_npc_patrol import PatrolOpportunity
from runtime.bp10_npc_patrol_scheduler import (
    NPCPatrolDecisionScheduleHandler, NPCPatrolScheduleError,
)


class NPCPatrolSchedulerTests(unittest.TestCase):
    def snapshot(self):
        return {
            "opportunities":[PatrolOpportunity("beat-a",2,0.5,0.1,0.1)],
            "officer_present":True,"officer_qualified":True,
            "unit_available":True,"resources_ready":True,
            "known_information_refs":(),
        }

    def test_decision_is_delegated_to_idempotent_durable_executor(self):
        reader=Mock(return_value=self.snapshot())
        executor=Mock(return_value={"accepted":True,"field_activity_id":"activity-1"})
        handler=NPCPatrolDecisionScheduleHandler(reader,executor)
        result=handler(SimpleNamespace(owner_domain="police",subject_ref="npc-patrol-decision"),world_tick=12)
        self.assertTrue(result.success)
        self.assertEqual(handler.last_decision.beat_ref,"beat-a")
        self.assertEqual(executor.call_args.kwargs["idempotency_key"],
                         "saltwater:bp10:npc-patrol:beat-a:12")

    def test_no_feasible_work_keeps_npc_available_without_write(self):
        data=self.snapshot()
        data["officer_present"]=False
        executor=Mock()
        handler=NPCPatrolDecisionScheduleHandler(lambda tick:data,executor)
        result=handler(SimpleNamespace(owner_domain="police",subject_ref="npc-patrol-decision"),world_tick=4)
        self.assertTrue(result.success)
        executor.assert_not_called()

    def test_wrong_schedule_subject_fails_closed(self):
        executor=Mock()
        handler=NPCPatrolDecisionScheduleHandler(lambda tick:self.snapshot(),executor)
        result=handler(SimpleNamespace(owner_domain="police",subject_ref="other"),world_tick=4)
        self.assertFalse(result.success)
        executor.assert_not_called()

    def test_executor_must_confirm_durable_acceptance(self):
        handler=NPCPatrolDecisionScheduleHandler(
            lambda tick:self.snapshot(),lambda *args,**kwargs:{"accepted":False}
        )
        with self.assertRaises(NPCPatrolScheduleError):
            handler(SimpleNamespace(owner_domain="police",subject_ref="npc-patrol-decision"),world_tick=2)


if __name__=="__main__":
    unittest.main()
