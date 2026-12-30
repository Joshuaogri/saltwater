import unittest
from types import SimpleNamespace

from runtime.bp03_npc_wake_up import PostgresBP03WakeUpActivityHandler
from runtime.event_engine import EventEngine, InMemoryEventWorkStore
from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.npc_action_game_engine import (
    InMemoryNPCActionGameStateStore, build_npc_action_game_supervisor,
)
from runtime.npc_action_supervisor import NPCActionSubject


class FakeCursor:
    def __init__(self, row=(55,)):
        self.row = row
        self.statement = None
        self.params = None

    def execute(self, statement, params):
        self.statement = statement
        self.params = params

    def fetchone(self):
        return self.row

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


class FakeConnection:
    def __init__(self):
        self.cursor_instance = FakeCursor()

    def cursor(self):
        return self.cursor_instance

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


class FakeTemporalProvider:
    def __init__(self, *, weekday="Monday", tick_of_day=480, ticks_per_day=720):
        self.configuration = SimpleNamespace(
            ticks_per_day=ticks_per_day,
            to_local=lambda tick: SimpleNamespace(date="configured-date", tick_of_day=tick_of_day),
            calendar=SimpleNamespace(
                weekday_names=("Monday", "Tuesday", "Wednesday", "Thursday",
                               "Friday", "Saturday", "Sunday"),
                date_to_day_index=lambda date: 0,
                weekday_for_day_index=lambda index: weekday,
            ),
        )

    def load_active(self):
        return SimpleNamespace(configuration=self.configuration)


class BP03WakeUpActivityTests(unittest.TestCase):
    def setUp(self):
        self.subject = NPCActionSubject("person:42", "resident")
        self.connection = FakeConnection()
        self.evidence = SimpleNamespace(routines=(
            (7, "sleep", "bp02:home", {
                "timezone": "simulation", "days": ["mon", "tue", "wed", "thu", "fri"],
                "start": "00:00", "end": "08:00",
            }, 0, None),
        ), latest_movement=None, activity_store_available=True)

    def build_handler(self, temporal=None, evidence=None):
        return PostgresBP03WakeUpActivityHandler(
            lambda: self.connection,
            temporal or FakeTemporalProvider(),
            lambda npc_ref, tick, local_day_index=None: evidence if evidence is not None else self.evidence,
        )

    def test_wake_up_check_requires_current_scheduled_sleep_period(self):
        handler = self.build_handler()
        self.assertTrue(handler.check(self.subject, 20, "has_sleep_period"))
        self.assertFalse(handler.check(self.subject, 20, "food_available"))

    def test_wake_up_check_fails_closed_before_end_or_on_wrong_weekday(self):
        early = self.build_handler(FakeTemporalProvider(tick_of_day=239))
        wrong_day = self.build_handler(FakeTemporalProvider(weekday="Saturday"))
        self.assertFalse(early.check(self.subject, 20, "has_sleep_period"))
        self.assertFalse(wrong_day.check(self.subject, 20, "has_sleep_period"))

    def test_wake_up_check_fails_closed_without_persistent_activity_store(self):
        evidence = SimpleNamespace(
            routines=self.evidence.routines,
            latest_movement=None,
            activity_store_available=False,
        )
        handler = self.build_handler(evidence=evidence)
        self.assertFalse(handler.check(self.subject, 20, "has_sleep_period"))

    def test_wake_up_check_does_not_repeat_after_same_day_activity(self):
        evidence = SimpleNamespace(
            routines=self.evidence.routines,
            latest_movement=None,
            activities=((55, "wake_up", 7, 20, 0, "mon", 960),),
            activity_store_available=True,
        )
        handler = self.build_handler(evidence=evidence)
        self.assertFalse(handler.check(self.subject, 30, "has_sleep_period"))

    def test_wake_up_check_scales_bp37_ticks_to_local_minutes(self):
        # 240 of 720 ticks is 08:00, not 04:00.
        handler = self.build_handler(FakeTemporalProvider(tick_of_day=240, ticks_per_day=720))
        self.assertTrue(handler.check(self.subject, 20, "has_sleep_period"))

    def test_replayed_bp35_wake_up_returns_existing_bp03_activity(self):
        evidence = SimpleNamespace(
            routines=self.evidence.routines,
            latest_movement=None,
            activities=((55, "wake_up", 7, 20, 0, "mon", 960),),
            activity_store_available=True,
        )
        handler = self.build_handler(evidence=evidence)
        receipt = handler.execute(
            self.subject.npc_ref, SimpleNamespace(action_id="NPC-ACT-0001"), 30
        )
        self.assertTrue(receipt.success)
        self.assertEqual(receipt.outcome_ref, "bp03:person-activity:55")
        self.assertIsNone(self.connection.cursor_instance.statement)

    def test_wake_up_execution_writes_only_the_bp03_owner_function(self):
        handler = self.build_handler()
        receipt = handler.execute(self.subject.npc_ref, SimpleNamespace(action_id=PostgresBP03WakeUpActivityHandler.WAKE_UP_ACTION_ID), 20)
        self.assertTrue(receipt.success)
        self.assertEqual(receipt.outcome_ref, "bp03:person-activity:55")
        self.assertEqual(
            self.connection.cursor_instance.statement,
            "SELECT sw_people.record_person_activity(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)",
        )
        self.assertEqual(
            self.connection.cursor_instance.params,
            (42, "wake_up", 7, 20, 0, "mon", 960,
             "bp03:npc-wake-up:42:7:0:20", "npc-director",
             "BP35 dispatched wake-up; BP03 validated active sleep routine"),
        )

    def test_noncanonical_player_or_other_action_cannot_write_activity(self):
        handler = self.build_handler()
        for npc_ref, action_id in (
            ("player:42", PostgresBP03WakeUpActivityHandler.WAKE_UP_ACTION_ID),
            ("person:42", "NPC-ACT-0002"),
        ):
            receipt = handler.execute(npc_ref, SimpleNamespace(action_id=action_id), 20)
            self.assertFalse(receipt.success)
        self.assertIsNone(self.connection.cursor_instance.statement)

    def test_bp35_dispatch_invokes_bp03_owner_handler_and_persists_outcome(self):
        kernel = RuntimeKernel(InMemoryRuntimeStore())
        kernel.transition(Lifecycle.READY)
        kernel.close_bootstrap()
        kernel.transition(Lifecycle.RUNNING, player_present=True)
        event_store = InMemoryEventWorkStore()
        engine = EventEngine(kernel, event_store, lambda work, spec: True)
        handler = self.build_handler()
        state_store = InMemoryNPCActionGameStateStore()
        supervisor = build_npc_action_game_supervisor(
            engine, lambda tick: (self.subject,), state_store,
            bp03_wake_up_handler=handler,
        )
        queued = supervisor.run_cycle(world_tick=0)
        self.assertEqual(queued.actions_queued, 1)
        self.assertEqual(state_store.snapshot(self.subject.npc_ref), None)
        due = event_store._rows[queued.event_ids[0]]["definition"].due_tick
        while kernel.status().world_tick < due:
            kernel.advance_tick()
        result = engine.dispatch_one()
        self.assertEqual(result.status, "completed")
        self.assertEqual(event_store.inspect(queued.event_ids[0])["outcome_ref"], "bp03:person-activity:55")
        self.assertIn("record_person_activity", self.connection.cursor_instance.statement)


if __name__ == "__main__":
    unittest.main()
