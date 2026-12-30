import unittest
from types import SimpleNamespace

from runtime.bp03_npc_wake_up import PostgresBP03SleepCycleActivityHandler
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


class BP03SleepCycleActivityTests(unittest.TestCase):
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
        return PostgresBP03SleepCycleActivityHandler(
            lambda: self.connection,
            temporal or FakeTemporalProvider(),
            lambda npc_ref, tick, local_day_index=None: evidence if evidence is not None else self.evidence,
        )

    def test_sleep_start_check_requires_current_scheduled_sleep_window(self):
        handler = self.build_handler(FakeTemporalProvider(tick_of_day=10, ticks_per_day=720))
        self.assertTrue(handler.check(self.subject, 1, "sleep_schedule_start_due"))
        self.assertFalse(handler.check(self.subject, 1, "sleep_need_high"))

    def test_sleep_start_check_fails_closed_after_end_or_on_wrong_weekday(self):
        after_end = self.build_handler(FakeTemporalProvider(tick_of_day=300, ticks_per_day=720))
        wrong_day = self.build_handler(
            FakeTemporalProvider(weekday="Saturday", tick_of_day=10, ticks_per_day=720)
        )
        self.assertFalse(after_end.check(self.subject, 1, "sleep_schedule_start_due"))
        self.assertFalse(wrong_day.check(self.subject, 1, "sleep_schedule_start_due"))

    def test_wake_up_requires_recorded_sleep_start_and_scheduled_end(self):
        no_sleep_start = self.build_handler()
        self.assertFalse(no_sleep_start.check(self.subject, 20, "has_sleep_period"))

        slept = SimpleNamespace(
            routines=self.evidence.routines,
            latest_movement=None,
            activities=((54, "sleep_start", 7, 2, 0, "mon", 20),),
            activity_store_available=True,
        )
        wake_ready = self.build_handler(evidence=slept)
        self.assertTrue(wake_ready.check(self.subject, 20, "has_sleep_period"))

    def test_wake_up_fails_before_end_or_on_wrong_weekday(self):
        slept = SimpleNamespace(
            routines=self.evidence.routines,
            latest_movement=None,
            activities=((54, "sleep_start", 7, 2, 0, "mon", 20),),
            activity_store_available=True,
        )
        early = self.build_handler(FakeTemporalProvider(tick_of_day=239), slept)
        wrong_day = self.build_handler(FakeTemporalProvider(weekday="Saturday"), slept)
        self.assertFalse(early.check(self.subject, 20, "has_sleep_period"))
        self.assertFalse(wrong_day.check(self.subject, 20, "has_sleep_period"))

    def test_wake_up_does_not_repeat_after_same_day_activity(self):
        evidence = SimpleNamespace(
            routines=self.evidence.routines,
            latest_movement=None,
            activities=(
                (54, "sleep_start", 7, 2, 0, "mon", 20),
                (55, "wake_up", 7, 20, 0, "mon", 960),
            ),
            activity_store_available=True,
        )
        handler = self.build_handler(evidence=evidence)
        self.assertFalse(handler.check(self.subject, 30, "has_sleep_period"))

    def test_wake_up_check_fails_closed_without_persistent_activity_store(self):
        evidence = SimpleNamespace(
            routines=self.evidence.routines,
            latest_movement=None,
            activity_store_available=False,
        )
        handler = self.build_handler(evidence=evidence)
        self.assertFalse(handler.check(self.subject, 20, "has_sleep_period"))

    def test_sleep_start_execution_writes_bp03_owner_function(self):
        handler = self.build_handler(FakeTemporalProvider(tick_of_day=10, ticks_per_day=720))
        action = SimpleNamespace(
            action_id=PostgresBP03SleepCycleActivityHandler.SLEEP_START_ACTION_ID
        )
        receipt = handler.execute(self.subject.npc_ref, action, 1)
        self.assertTrue(receipt.success)
        self.assertEqual(receipt.outcome_ref, "bp03:person-activity:55")
        self.assertEqual(
            self.connection.cursor_instance.statement,
            "SELECT sw_people.record_person_activity(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)",
        )
        self.assertEqual(
            self.connection.cursor_instance.params,
            (42, "sleep_start", 7, 1, 0, "mon", 20,
             "bp03:npc-sleep_start:42:7:0:1", "npc-director",
             "BP35 dispatched sleep start; BP03 validated scheduled sleep window"),
        )

    def test_wake_up_execution_writes_bp03_owner_function(self):
        slept = SimpleNamespace(
            routines=self.evidence.routines,
            latest_movement=None,
            activities=((54, "sleep_start", 7, 2, 0, "mon", 20),),
            activity_store_available=True,
        )
        handler = self.build_handler(evidence=slept)
        action = SimpleNamespace(
            action_id=PostgresBP03SleepCycleActivityHandler.WAKE_UP_ACTION_ID
        )
        receipt = handler.execute(self.subject.npc_ref, action, 20)
        self.assertTrue(receipt.success)
        self.assertEqual(receipt.outcome_ref, "bp03:person-activity:55")
        self.assertEqual(
            self.connection.cursor_instance.params,
            (42, "wake_up", 7, 20, 0, "mon", 960,
             "bp03:npc-wake_up:42:7:0:20", "npc-director",
             "BP35 dispatched wake-up; BP03 validated recorded sleep start and active routine"),
        )

    def test_replayed_sleep_cycle_action_returns_existing_bp03_activity(self):
        for activity_kind, action_id, minute in (
            ("sleep_start", PostgresBP03SleepCycleActivityHandler.SLEEP_START_ACTION_ID, 20),
            ("wake_up", PostgresBP03SleepCycleActivityHandler.WAKE_UP_ACTION_ID, 960),
        ):
            activities = [(55, activity_kind, 7, 20, 0, "mon", minute)]
            if activity_kind == "wake_up":
                activities.insert(0, (54, "sleep_start", 7, 2, 0, "mon", 20))
            evidence = SimpleNamespace(
                routines=self.evidence.routines, latest_movement=None,
                activities=tuple(activities), activity_store_available=True,
            )
            temporal = FakeTemporalProvider(
                tick_of_day=10 if activity_kind == "sleep_start" else 480,
                ticks_per_day=720,
            )
            handler = self.build_handler(temporal, evidence)
            receipt = handler.execute(self.subject.npc_ref, SimpleNamespace(action_id=action_id), 30)
            self.assertTrue(receipt.success)
            self.assertEqual(receipt.outcome_ref, "bp03:person-activity:55")
            self.assertIsNone(self.connection.cursor_instance.statement)

    def test_noncanonical_player_or_other_action_cannot_write_activity(self):
        handler = self.build_handler()
        for npc_ref, action_id in (
            ("player:42", PostgresBP03SleepCycleActivityHandler.WAKE_UP_ACTION_ID),
            ("person:42", "NPC-ACT-9999"),
        ):
            receipt = handler.execute(npc_ref, SimpleNamespace(action_id=action_id), 20)
            self.assertFalse(receipt.success)
        self.assertIsNone(self.connection.cursor_instance.statement)

    def test_bp35_dispatch_persists_sleep_start_and_wake_up_outcomes(self):
        kernel = RuntimeKernel(InMemoryRuntimeStore())
        kernel.transition(Lifecycle.READY)
        kernel.close_bootstrap()
        kernel.transition(Lifecycle.RUNNING, player_present=True)
        event_store = InMemoryEventWorkStore()
        engine = EventEngine(kernel, event_store, lambda work, spec: True)
        state_store = InMemoryNPCActionGameStateStore()

        # First cycle: the schedule window opens and BP35 dispatches sleep-start.
        sleep_handler = self.build_handler(FakeTemporalProvider(tick_of_day=10, ticks_per_day=720))
        sleep_supervisor = build_npc_action_game_supervisor(
            engine, lambda tick: (self.subject,), state_store,
            bp03_sleep_cycle_handler=sleep_handler,
        )
        queued_sleep = sleep_supervisor.run_cycle(world_tick=0)
        self.assertEqual(queued_sleep.actions_queued, 1)
        due = event_store._rows[queued_sleep.event_ids[0]]["definition"].due_tick
        while kernel.status().world_tick < due:
            kernel.advance_tick()
        sleep_result = engine.dispatch_one()
        self.assertEqual(sleep_result.status, "completed")
        self.assertIn("record_person_activity", self.connection.cursor_instance.statement)
        self.assertEqual(self.connection.cursor_instance.params[1], "sleep_start")

        # Second cycle: persisted sleep-start evidence permits BP35 to dispatch wake-up.
        self.evidence.activities = ((55, "sleep_start", 7, kernel.status().world_tick, 0, "mon", 20),)
        wake_handler = self.build_handler(FakeTemporalProvider(tick_of_day=480, ticks_per_day=720))
        wake_supervisor = build_npc_action_game_supervisor(
            engine, lambda tick: (self.subject,), state_store,
            bp03_sleep_cycle_handler=wake_handler,
        )
        queued_wake = wake_supervisor.run_cycle(world_tick=kernel.status().world_tick)
        self.assertEqual(queued_wake.actions_queued, 1)
        due = event_store._rows[queued_wake.event_ids[0]]["definition"].due_tick
        while kernel.status().world_tick < due:
            kernel.advance_tick()
        wake_result = engine.dispatch_one()
        self.assertEqual(wake_result.status, "completed")
        self.assertEqual(self.connection.cursor_instance.params[1], "wake_up")


if __name__ == "__main__":
    unittest.main()
