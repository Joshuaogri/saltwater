import unittest

from runtime.event_engine import EventEngine, HandlerReceipt, InMemoryEventWorkStore
from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.npc_action_supervisor import NPCActionSubject, NPCActionSupervisor
from runtime.npc_action_catalogue import NPC_ACTION_BY_ID
from runtime.npc_action_extension_catalogue import (
    NPC_ACTION_EXTENSIONS, NPC_ACTION_EXTENSION_BY_ID, validate_extension_catalogue,
)
from runtime.scheduling import InMemoryScheduleStore, TickScheduler
from runtime.simulation_director import SimulationDirector


class NPCActionSupervisorTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.kernel.transition(Lifecycle.RUNNING, player_present=True)
        self.store = InMemoryEventWorkStore()
        self.engine = EventEngine(self.kernel, self.store, lambda work, spec: True)
        self.subjects = (
            NPCActionSubject("person:1001", "police_officer"),
            NPCActionSubject("person:1002", "resident"),
        )
        self.executed = []

    def supervisor(self, *, allowed=True, limit=25, resolver=None):
        def execute(npc_ref, action, tick):
            self.executed.append((npc_ref, action.action_id, tick))
            return HandlerReceipt(True, outcome_ref=f"npc-action:{npc_ref}:{action.action_id}")
        return NPCActionSupervisor(
            self.engine,
            lambda tick: self.subjects,
            lambda subject, tick, prerequisite: allowed,
            execute,
            max_npcs_per_cycle=limit,
            subject_resolver=resolver,
        )

    def test_one_action_is_queued_per_eligible_npc(self):
        supervisor = self.supervisor()
        result = supervisor.run_cycle(world_tick=0)
        self.assertEqual(result.considered_npcs, 2)
        self.assertEqual(result.eligible_npcs, 2)
        self.assertEqual(result.actions_queued, 2)
        self.assertEqual(len(set(result.event_ids)), 2)

    def test_action_execution_waits_for_catalogue_duration(self):
        supervisor = self.supervisor()
        queued = supervisor.run_cycle(world_tick=0)
        definition = self.store._rows[queued.event_ids[0]]["definition"]
        action = NPC_ACTION_BY_ID[definition.source_ref]
        self.assertEqual(definition.due_tick, action.duration_ticks)
        for _ in range(action.duration_ticks - 1):
            self.kernel.advance_tick()
        self.assertIsNone(self.engine.dispatch_one())
        self.kernel.advance_tick()
        first = self.engine.dispatch_one()
        self.assertEqual(first.event_id, queued.event_ids[0])
        self.assertEqual(first.status, "completed")
        self.assertEqual(len(self.executed), 1)
        self.assertTrue(self.executed[0][1].startswith("NPC-ACT-"))

    def test_delayed_action_rehydrates_subject_after_process_cache_is_lost(self):
        subject = self.subjects[0]
        supervisor = self.supervisor(
            resolver=lambda npc_ref, tick: subject if npc_ref == subject.npc_ref else None
        )
        queued = supervisor.run_cycle(world_tick=0)
        supervisor._subjects_by_ref.clear()
        definition = self.store._rows[queued.event_ids[0]]["definition"]
        action = NPC_ACTION_BY_ID[definition.source_ref]
        for _ in range(action.duration_ticks):
            self.kernel.advance_tick()
        result = self.engine.dispatch_one()
        self.assertEqual(result.status, "completed")
        self.assertEqual(len(self.executed), 1)

    def test_delayed_action_is_cancelled_if_canonical_role_changes(self):
        subject = self.subjects[0]
        supervisor = self.supervisor(
            resolver=lambda npc_ref, tick: NPCActionSubject(npc_ref, "resident")
        )
        queued = supervisor.run_cycle(world_tick=0)
        definition = self.store._rows[queued.event_ids[0]]["definition"]
        action = NPC_ACTION_BY_ID[definition.source_ref]
        for _ in range(action.duration_ticks):
            self.kernel.advance_tick()
        result = self.engine.dispatch_one()
        self.assertEqual(result.status, "quarantined")
        self.assertEqual(self.store.inspect(queued.event_ids[0])["error_code"], "npc_action_role_changed")
        self.assertEqual(self.executed, [])

    def test_failed_prerequisite_prevents_action_intake(self):
        result = self.supervisor(allowed=False).run_cycle(world_tick=0)
        self.assertEqual(result.eligible_npcs, 0)
        self.assertEqual(result.actions_queued, 0)
        self.assertIsNone(self.engine.dispatch_one())

    def test_prerequisites_are_rechecked_before_execution(self):
        current = {"allowed": True}
        def execute(npc_ref, action, tick):
            self.executed.append((npc_ref, action.action_id, tick))
            return HandlerReceipt(True, outcome_ref=f"npc-action:{npc_ref}:{action.action_id}")
        supervisor = NPCActionSupervisor(
            self.engine, lambda tick: (self.subjects[0],),
            lambda subject, tick, requirement: current["allowed"],
            execute,
        )
        queued = supervisor.run_cycle(world_tick=0)
        self.assertEqual(queued.actions_queued, 1)
        definition = self.store._rows[queued.event_ids[0]]["definition"]
        action = NPC_ACTION_BY_ID[definition.source_ref]
        current["allowed"] = False
        for _ in range(action.duration_ticks):
            self.kernel.advance_tick()
        result = self.engine.dispatch_one()
        self.assertEqual(result.status, "quarantined")
        self.assertEqual(self.store.inspect(queued.event_ids[0])["error_code"], "npc_action_prerequisite_changed")
        self.assertEqual(self.executed, [])

    def test_per_cycle_npc_budget_is_enforced(self):
        result = self.supervisor(limit=1).run_cycle(world_tick=0)
        self.assertEqual(result.considered_npcs, 1)
        self.assertEqual(result.actions_queued, 1)

    def test_repeated_same_tick_intake_is_idempotent(self):
        supervisor = self.supervisor()
        first = supervisor.run_cycle(world_tick=0)
        second = supervisor.run_cycle(world_tick=0)
        self.assertEqual(first.event_ids, second.event_ids)
        self.assertEqual(second.actions_queued, 2)

    def test_shared_simulation_director_selects_and_dispatches_npc_action(self):
        self.subjects = (NPCActionSubject("person:2001", "police_officer"),)
        supervisor = self.supervisor()
        scheduler = TickScheduler(self.kernel, InMemoryScheduleStore(), {})
        director = SimulationDirector(
            self.kernel, scheduler, self.engine,
            npc_action_supervisor=supervisor,
        )
        result = director.run_cycle()
        self.assertEqual(result.npc_action_supervision_result.actions_queued, 1)
        self.assertEqual(result.event_results, ())
        self.assertEqual(self.executed, [])
        queued_id = result.npc_action_supervision_result.event_ids[0]
        definition = self.store._rows[queued_id]["definition"]
        action = NPC_ACTION_BY_ID[definition.source_ref]
        for _ in range(action.duration_ticks):
            self.kernel.advance_tick()
        completed = director.run_cycle()
        self.assertEqual(len(completed.event_results), 1)
        self.assertEqual(completed.event_results[0].status, "completed")
        self.assertEqual(len(self.executed), 1)

    def test_additional_roles_expand_eligible_actions(self):
        self.subjects = (NPCActionSubject("person:1004", "unknown_role", ("police_officer",)),)
        result = self.supervisor().run_cycle(world_tick=0)
        self.assertEqual(result.actions_queued, 1)

    def test_bounded_cycle_rotates_through_later_npcs(self):
        self.subjects = tuple(NPCActionSubject(f"person:{i}", "resident") for i in range(3))
        supervisor = self.supervisor(limit=1)
        first = supervisor.run_cycle(world_tick=0)
        second = supervisor.run_cycle(world_tick=1)
        self.assertNotEqual(first.event_ids, second.event_ids)
        self.assertEqual(first.considered_npcs, 1)
        self.assertEqual(second.considered_npcs, 1)

    def test_additional_catalogue_has_two_thousand_unique_domain_actions(self):
        validate_extension_catalogue()
        self.assertEqual(len(NPC_ACTION_EXTENSIONS), 2000)
        self.assertEqual(len(NPC_ACTION_EXTENSION_BY_ID), 2000)
        self.assertEqual(NPC_ACTION_EXTENSIONS[0].action_id, "NPC-ACT-2001")
        self.assertEqual(NPC_ACTION_EXTENSIONS[-1].action_id, "NPC-ACT-4000")
        self.assertEqual(len({item.domain for item in NPC_ACTION_EXTENSIONS}), 20)
        self.assertEqual(sum(item.runtime_status == "implemented" for item in NPC_ACTION_EXTENSIONS), 20)
        self.assertEqual(sum(item.runtime_status == "not_implemented" for item in NPC_ACTION_EXTENSIONS), 1980)

    def test_extension_actions_use_separate_domain_checker_and_executor(self):
        subject = NPCActionSubject("person:officer-1", "police_officer")
        self.subjects = (subject,)
        executed = []
        def extension_execute(npc_ref, action, tick):
            executed.append((npc_ref, action.action_id, action.domain, tick))
            return HandlerReceipt(True, outcome_ref=f"extension:{action.action_id}")
        supervisor = NPCActionSupervisor(
            self.engine, lambda tick: self.subjects,
            lambda subject, tick, requirement: False,
            lambda npc_ref, action, tick: HandlerReceipt(False, error_code="wrong_executor"),
            extension_action_catalogue=NPC_ACTION_EXTENSIONS,
            extension_prerequisite_check=lambda subject, tick, requirement: True,
            extension_action_executor=extension_execute,
        )
        queued = supervisor.run_cycle(world_tick=0)
        self.assertEqual(queued.actions_queued, 1)
        work = self.store._rows[queued.event_ids[0]]["definition"]
        action = NPC_ACTION_EXTENSION_BY_ID[work.source_ref]
        self.assertIn(action.domain, {"police_patrol", "police_response"})
        self.assertEqual(action.runtime_status, "implemented")
        self.assertEqual(work.due_tick, 1)
        self.kernel.advance_tick()
        result = self.engine.dispatch_one()
        self.assertEqual(result.status, "completed")
        self.assertEqual(len(executed), 1)
        self.assertEqual(executed[0][1], action.action_id)

    def test_extension_actions_can_run_without_legacy_catalogue_callbacks(self):
        self.subjects = (NPCActionSubject("person:officer-2", "police_officer"),)
        executed = []
        supervisor = NPCActionSupervisor(
            self.engine, lambda tick: self.subjects, None, None,
            extension_action_catalogue=NPC_ACTION_EXTENSIONS,
            extension_prerequisite_check=lambda subject, tick, requirement: True,
            extension_action_executor=lambda npc_ref, action, tick: (
                executed.append(action.action_id)
                or HandlerReceipt(True, outcome_ref=f"extension:{action.action_id}")
            ),
        )
        queued = supervisor.run_cycle(world_tick=0)
        self.assertEqual(queued.actions_queued, 1)
        self.kernel.advance_tick()
        result = self.engine.dispatch_one()
        self.assertEqual(result.status, "completed")
        self.assertEqual(len(executed), 1)

    def test_extension_catalogue_requires_separate_trusted_execution_callbacks(self):
        with self.assertRaisesRegex(TypeError, "own trusted prerequisite checker and executor"):
            NPCActionSupervisor(
                self.engine, lambda tick: self.subjects,
                lambda subject, tick, requirement: True,
                lambda npc_ref, action, tick: HandlerReceipt(True),
                extension_action_catalogue=NPC_ACTION_EXTENSIONS,
            )


    def test_unimplemented_extension_proposals_are_never_scheduled(self):
        self.subjects = (NPCActionSubject("person:teacher-3", "teacher"),)
        supervisor = NPCActionSupervisor(
            self.engine, lambda tick: self.subjects, None, None,
            extension_action_catalogue=NPC_ACTION_EXTENSIONS,
            extension_prerequisite_check=lambda subject, tick, requirement: True,
            extension_action_executor=lambda npc_ref, action, tick: HandlerReceipt(
                True, outcome_ref=f"extension:{action.action_id}"
            ),
        )
        result = supervisor.run_cycle(world_tick=0)
        self.assertEqual(result.eligible_npcs, 0)
        self.assertEqual(result.actions_queued, 0)
        self.assertEqual(self.store._rows, {})

    def test_manually_queued_unimplemented_extension_is_rejected(self):
        from runtime.event_engine import EventWork
        supervisor = NPCActionSupervisor(
            self.engine, lambda tick: self.subjects, None, None,
            extension_action_catalogue=NPC_ACTION_EXTENSIONS,
            extension_prerequisite_check=lambda subject, tick, requirement: True,
            extension_action_executor=lambda npc_ref, action, tick: HandlerReceipt(
                True, outcome_ref=f"extension:{action.action_id}"
            ),
        )
        self.subjects = (NPCActionSubject("person:teacher-4", "teacher"),)
        action = next(item for item in NPC_ACTION_EXTENSIONS
                      if item.runtime_status == "not_implemented")
        work = EventWork(
            event_id=999, event_code=supervisor.EVENT_CODE,
            owner_domain=supervisor.OWNER_DOMAIN,
            handler_key=supervisor.HANDLER_KEY, handler_version=1,
            schema_version=1, due_tick=0, idempotency_key="manual-unimplemented",
            actor_ref="person:teacher-4", source_division="test",
            source_ref=action.action_id, priority=0, max_attempts=1,
        )
        receipt = supervisor._handle_action(work, 0)
        self.assertFalse(receipt.success)
        self.assertEqual(receipt.error_code, "npc_action_not_implemented")

    def test_unknown_role_has_no_actions(self):
        self.subjects = (NPCActionSubject("person:1003", "unknown_role"),)
        result = self.supervisor().run_cycle(world_tick=0)
        self.assertEqual(result.eligible_npcs, 0)
        self.assertEqual(result.actions_queued, 0)


if __name__ == "__main__":
    unittest.main()
