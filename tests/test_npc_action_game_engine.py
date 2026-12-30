import unittest

from runtime.npc_action_catalogue import NPC_ACTIONS
from runtime.npc_action_extension_catalogue import NPC_ACTION_EXTENSIONS
from runtime.npc_action_game_engine import (
    InMemoryNPCActionGameStateStore, NPCActionGameExecutor,
    build_npc_action_game_domain_handlers, build_npc_action_game_supervisor,
    validate_all_npc_game_action_ids,
)
from runtime.npc_action_supervisor import NPCActionSubject
from runtime.event_engine import EventEngine, HandlerReceipt, InMemoryEventWorkStore
from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel


class NPCActionGameEngineTests(unittest.TestCase):
    def setUp(self):
        self.store = InMemoryNPCActionGameStateStore(max_history_per_npc=20)
        self.executor = NPCActionGameExecutor(self.store)

    def test_four_thousand_catalogue_is_unique_and_extension_activation_is_truthful(self):
        validate_all_npc_game_action_ids()
        self.assertEqual(len(NPC_ACTIONS) + len(NPC_ACTION_EXTENSIONS), 4000)
        self.assertEqual(sum(a.runtime_status == "implemented" for a in NPC_ACTION_EXTENSIONS), 120)
        self.assertEqual(sum(a.runtime_status == "not_implemented" for a in NPC_ACTION_EXTENSIONS), 1880)
        for index, action in enumerate(NPC_ACTIONS, 1):
            receipt = self.executor.execute("person:game-test", action, index)
            self.assertTrue(receipt.success, action.action_id)
        state = self.store.snapshot("person:game-test")
        self.assertEqual(state["total_actions"], 2000)
        self.assertEqual(state["last_action"], "NPC-ACT-2000")

    def test_action_execution_is_idempotent_per_npc_action_and_tick(self):
        action = NPC_ACTIONS[0]
        first = self.executor.execute("person:7", action, 12)
        second = self.executor.execute("person:7", action, 12)
        self.assertTrue(first.success)
        self.assertTrue(second.success)
        self.assertEqual(first.outcome_ref, second.outcome_ref)
        self.assertEqual(self.store.snapshot("person:7")["total_actions"], 1)

    def test_disabled_npc_cannot_execute_actions(self):
        self.store.set_actor_enabled("person:8", False)
        receipt = self.executor.execute("person:8", NPC_ACTIONS[0], 1)
        self.assertFalse(receipt.success)
        self.assertEqual(receipt.error_code, "npc_game_actor_disabled")
        state = self.store.snapshot("person:8")
        self.assertEqual(state["total_actions"], 0)
        self.assertFalse(state["enabled"])

    def test_extension_actions_without_specialist_owners_fail_closed(self):
        handlers = build_npc_action_game_domain_handlers(self.store)
        self.assertEqual(len(handlers), 20)
        for action in NPC_ACTION_EXTENSIONS:
            handler = handlers[action.domain]
            subject = NPCActionSubject("person:9", action.eligible_roles[0])
            self.assertFalse(handler.check(subject, 1, action.prerequisites[0]))
            self.assertFalse(handler.check(
                subject, 1, f"action:{action.domain}:{action.base_action}"
            ))
            receipt = handler.execute("person:9", action, 1)
            self.assertFalse(receipt.success, action.action_id)
            self.assertEqual(receipt.error_code, "npc_action_canonical_owner_unavailable")
        self.assertIsNone(self.store.snapshot("person:9"))

    def test_supported_actions_delegate_to_their_existing_domain_owner(self):
        action = next(item for item in NPC_ACTION_EXTENSIONS
                      if item.domain == "police_patrol"
                      and item.base_action == "Conduct a directed patrol")
        class Specialist:
            outcome_handler = "saltwater_police_patrol_outcome"
            ACTIVITY_TYPES = {"Conduct a directed patrol": "directed_patrol"}
            def __init__(self):
                self.checked = []
                self.executed = []
            def check(self, subject, tick, requirement):
                self.checked.append(requirement)
                return True
            def execute(self, npc_ref, action, tick):
                self.executed.append((npc_ref, action.action_id, tick))
                from runtime.event_engine import HandlerReceipt
                return HandlerReceipt(True, outcome_ref="bp10-existing-activity:1")
        specialist = Specialist()
        handlers = build_npc_action_game_domain_handlers(
            self.store, specialists={"police_patrol": specialist}
        )
        handler = handlers["police_patrol"]
        subject = NPCActionSubject("person:12", "police_officer")
        self.assertTrue(handler.check(subject, 4, action.prerequisites[0]))
        self.assertTrue(handler.check(
            subject, 4, f"action:police_patrol:{action.base_action}"
        ))
        receipt = handler.execute(subject.npc_ref, action, 4)
        self.assertTrue(receipt.success)
        self.assertEqual(receipt.outcome_ref, "bp10-existing-activity:1")
        self.assertEqual(specialist.executed, [(subject.npc_ref, action.action_id, 4)])
        self.assertIsNone(self.store.snapshot(subject.npc_ref))

    def test_unsupported_actions_do_not_use_generic_game_state_fallback(self):
        action = next(item for item in NPC_ACTION_EXTENSIONS
                      if item.domain == "police_patrol"
                      and item.base_action != "Conduct a directed patrol")
        class Specialist:
            outcome_handler = "saltwater_police_patrol_outcome"
            ACTIVITY_TYPES = {"Conduct a directed patrol": "directed_patrol"}
            def check(self, subject, tick, requirement):
                return False
            def execute(self, npc_ref, action, tick):
                raise AssertionError("unsupported action must not reach specialist")
        handler = build_npc_action_game_domain_handlers(
            self.store, specialists={"police_patrol": Specialist()}
        )["police_patrol"]
        receipt = handler.execute("person:13", action, 5)
        self.assertFalse(receipt.success)
        self.assertEqual(receipt.error_code, "npc_action_canonical_owner_unavailable")
        self.assertIsNone(self.store.snapshot("person:13"))

    def test_factory_fails_closed_for_base_actions_without_owner_callbacks(self):
        kernel = RuntimeKernel(InMemoryRuntimeStore())
        kernel.transition(Lifecycle.READY)
        kernel.close_bootstrap()
        kernel.transition(Lifecycle.RUNNING, player_present=True)
        event_store = InMemoryEventWorkStore()
        engine = EventEngine(kernel, event_store, lambda work, spec: True)
        subjects = (NPCActionSubject("person:factory-test", "resident"),)
        supervisor = build_npc_action_game_supervisor(
            engine, lambda tick: subjects, self.store,
        )
        queued = supervisor.run_cycle(world_tick=0)
        self.assertEqual(queued.actions_queued, 0)
        self.assertIsNone(self.store.snapshot("person:factory-test"))
        self.assertIsNone(engine.dispatch_one())

    def test_factory_uses_only_injected_owner_callbacks_for_base_actions(self):
        kernel = RuntimeKernel(InMemoryRuntimeStore())
        kernel.transition(Lifecycle.READY)
        kernel.close_bootstrap()
        kernel.transition(Lifecycle.RUNNING, player_present=True)
        event_store = InMemoryEventWorkStore()
        engine = EventEngine(kernel, event_store, lambda work, spec: True)
        subject = NPCActionSubject("person:factory-owner-test", "resident")
        executed = []

        def owner_prerequisite(candidate, tick, requirement):
            return candidate.npc_ref == subject.npc_ref and requirement == "has_sleep_period"

        def owner_executor(npc_ref, action, tick):
            executed.append((npc_ref, action.action_id, tick))
            return HandlerReceipt(True, outcome_ref=f"bp03-owner-outcome:{npc_ref}:{action.action_id}:{tick}")

        supervisor = build_npc_action_game_supervisor(
            engine, lambda tick: (subject,), self.store,
            base_action_prerequisite_check=owner_prerequisite,
            base_action_executor=owner_executor,
        )
        queued = supervisor.run_cycle(world_tick=0)
        self.assertEqual(queued.actions_queued, 1)
        work = event_store._rows[queued.event_ids[0]]["definition"]
        for _ in range(work.due_tick - kernel.status().world_tick):
            kernel.advance_tick()
        result = engine.dispatch_one()
        self.assertEqual(result.status, "completed")
        self.assertEqual(len(executed), 1)
        self.assertIsNone(self.store.snapshot(subject.npc_ref))

    def test_unknown_action_domain_is_rejected(self):
        with self.assertRaises(ValueError):
            from runtime.npc_action_game_engine import NPCActionGameDomainHandler
            NPCActionGameDomainHandler("not_a_domain", self.store)


if __name__ == "__main__":
    unittest.main()
