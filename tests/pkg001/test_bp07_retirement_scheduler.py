"""BP07 automatic retirement scheduling and exact-tick coordination tests."""
import unittest
from uuid import uuid4

from runtime.bp07_retirement_scheduler import (
    MandatoryRetirementScheduleHandler,
    PostgresRetirementScheduleRegistrar,
    RetirementTickCoordinator,
)
from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.scheduling import DueSchedule, InMemoryScheduleStore, ScheduleExecutionResult, TickScheduler
from runtime.bp07_retirement import PostgresMandatoryRetirementService
from types import SimpleNamespace
from unittest.mock import patch


class FakeCursor:
    def __init__(self, rows, *, engagement_schema=True, active_non_recruit=0):
        self.rows = rows
        self.query = None
        self.params = None
        self.engagement_schema = engagement_schema
        self.active_non_recruit = active_non_recruit
        self.one = None

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def execute(self, query, params=None):
        self.query, self.params = query, params
        if "to_regclass('sw_police.personnel_service_engagement')" in query:
            self.one = (self.engagement_schema,)
        elif "SELECT count(*)" in query and "career_stage<>'recruit'" in query:
            self.one = (self.active_non_recruit,)

    def fetchall(self):
        return self.rows

    def fetchone(self):
        return self.one if self.one is not None else (self.rows[0] if self.rows else None)


class FakeConnection:
    def __init__(self, rows):
        self.cursor_instance = FakeCursor(rows)

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def cursor(self):
        return self.cursor_instance

    def close(self):
        pass


class FakeReader:
    def __init__(self, readings):
        self.readings = readings
        self.calls = []

    def read(self, personnel_id, tick):
        self.calls.append((personnel_id, tick))
        return self.readings[personnel_id]


def make_reading(personnel_id, due_tick, *, state="active", status="resolved", config_version=1):
    from runtime.bp07_service_year import ServiceYearProjection, ServiceYearReading
    projection = None if status != "resolved" else ServiceYearProjection(
        status="resolved", service_start_tick=0, evaluation_tick=0,
        service_start_date=None, evaluation_date=None, completed_service_years=34,
        thirty_fifth_anniversary_tick=due_tick, retirement_due=False,
    )
    return ServiceYearReading(
        status=status, personnel_id=personnel_id, appointment_id=uuid4(),
        service_state=state, projection=projection,
        configuration_id="saltwater-calendar", configuration_version=config_version,
        appointment_source_ref="BP06:test",
        reason="fixture unresolved" if status != "resolved" else None,
    )


class RetirementScheduleTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.kernel.transition(Lifecycle.RUNNING, player_present=True)
        self.store = InMemoryScheduleStore()
        self.scheduler = TickScheduler(self.kernel, self.store, {"police": lambda *_args, **_kwargs: ScheduleExecutionResult(True)})

    def test_workforce_is_scheduled_at_each_verified_35_year_anniversary(self):
        person_a, person_b, person_c = uuid4(), uuid4(), uuid4()
        reader = FakeReader({
            person_a: make_reading(person_a, 12),
            person_b: make_reading(person_b, -1),
            person_c: make_reading(person_c, 20, status="unresolved"),
        })
        connection = FakeConnection([(person_a,), (person_b,), (person_c,)])
        registrar = PostgresRetirementScheduleRegistrar(lambda: connection, reader, self.scheduler)

        report = registrar.schedule_active_workforce()

        self.assertEqual(report.examined, 3)
        self.assertEqual(report.scheduled, 1)
        self.assertEqual(report.unresolved, 1)
        self.assertEqual(report.already_due_or_missed, 1)
        self.assertEqual(reader.calls, [(person_a, 0), (person_b, 0), (person_c, 0)])
        schedule = self.store.inspect(report.schedule_ids[0])["definition"]
        self.assertEqual(schedule.subject_ref, str(person_a))
        self.assertEqual(schedule.due_tick, 12)
        self.assertEqual(schedule.expires_at_tick, 12)
        self.assertEqual(schedule.priority, 1000)

    def test_missing_service_schema_is_nonblocking_for_recruit_only_runtime(self):
        reader = FakeReader({})
        connection = FakeConnection([])
        connection.cursor_instance.engagement_schema = False
        registrar = PostgresRetirementScheduleRegistrar(
            lambda: connection, reader, self.scheduler
        )
        report = registrar.schedule_active_workforce()
        self.assertEqual((report.examined, report.scheduled, report.unresolved), (0, 0, 0))
        self.assertEqual(reader.calls, [])

    def test_missing_service_schema_fails_closed_when_active_non_recruit_exists(self):
        connection = FakeConnection([])
        connection.cursor_instance.engagement_schema = False
        connection.cursor_instance.active_non_recruit = 1
        registrar = PostgresRetirementScheduleRegistrar(
            lambda: connection, FakeReader({}), self.scheduler
        )
        with self.assertRaisesRegex(RuntimeError, "retirement cannot be evaluated safely"):
            registrar.schedule_active_workforce()

    def test_handler_invokes_retirement_only_at_exact_scheduled_tick(self):
        person_id = uuid4()
        reader = FakeReader({person_id: make_reading(person_id, 5)})
        service = PostgresMandatoryRetirementService(
            lambda: None, reader, SimpleNamespace(status=lambda: SimpleNamespace(world_tick=5))
        )
        registrar = PostgresRetirementScheduleRegistrar(
            lambda: FakeConnection([]), reader, self.scheduler
        )
        handler = MandatoryRetirementScheduleHandler(service, reader, registrar)
        schedule = DueSchedule(
            schedule_id=7, owner_domain="police", subject_ref=str(person_id),
            due_tick=5, interval_ticks=None, priority=1000, attempt_count=1,
            claim_token=uuid4(), idempotency_key="retirement-test",
        )
        with patch.object(service, "retire", return_value=SimpleNamespace(event_id=88)) as retire:
            result = handler(schedule, world_tick=5)
        self.assertTrue(result.success)
        self.assertEqual(handler.last_retired_personnel_id, person_id)
        self.assertEqual(handler.last_event_id, 88)
        retire.assert_called_once_with(person_id)

    def test_chief_retirement_records_term_end_and_opens_succession_cycle(self):
        person_id,term_id=uuid4(),uuid4()
        reader=FakeReader({person_id:make_reading(person_id,5)})
        service=PostgresMandatoryRetirementService(
            lambda:None,reader,SimpleNamespace(status=lambda:SimpleNamespace(world_tick=5))
        )
        registrar=PostgresRetirementScheduleRegistrar(lambda:FakeConnection([]),reader,self.scheduler)
        conn=FakeConnection([(term_id,)])
        opened=[]
        class CycleService:
            def open_for_current_outgoing_term(self):
                opened.append(True)
                return uuid4()
        handler=MandatoryRetirementScheduleHandler(
            service,reader,registrar,connect=lambda:conn,
            chief_selection_cycle_service=CycleService(),
        )
        schedule=DueSchedule(
            schedule_id=12,owner_domain="police",subject_ref=str(person_id),
            due_tick=5,interval_ticks=None,priority=1000,attempt_count=1,
            claim_token=uuid4(),idempotency_key="chief-retirement",
        )
        with patch.object(service,"retire",return_value=SimpleNamespace(event_id=88)):
            result=handler(schedule,world_tick=5)
        self.assertTrue(result.success)
        self.assertEqual(opened,[True])
        self.assertIn("record_chief_term_event",conn.cursor_instance.query)
        self.assertEqual(conn.cursor_instance.params[0],term_id)
        self.assertEqual(conn.cursor_instance.params[1],"system:bp07-retirement")

    def test_handler_does_not_retire_on_a_stale_or_unresolved_reading(self):
        person_id = uuid4()
        reader = FakeReader({person_id: make_reading(person_id, 10, status="unresolved")})
        service = PostgresMandatoryRetirementService(
            lambda: None, reader, SimpleNamespace(status=lambda: SimpleNamespace(world_tick=5))
        )
        registrar = PostgresRetirementScheduleRegistrar(
            lambda: FakeConnection([]), reader, self.scheduler
        )
        handler = MandatoryRetirementScheduleHandler(service, reader, registrar)
        schedule = DueSchedule(
            schedule_id=8, owner_domain="police", subject_ref=str(person_id),
            due_tick=5, interval_ticks=None, priority=1000, attempt_count=1,
            claim_token=uuid4(), idempotency_key="retirement-unresolved",
        )
        with patch.object(service, "retire") as retire:
            result = handler(schedule, world_tick=5)
        self.assertTrue(result.success)
        retire.assert_not_called()

    def test_schedule_registration_is_idempotent(self):
        person_id = uuid4()
        reader = FakeReader({person_id: make_reading(person_id, 12)})
        registrar = PostgresRetirementScheduleRegistrar(
            lambda: FakeConnection([]), reader, self.scheduler
        )
        first = registrar.schedule_personnel(person_id)
        second = registrar.schedule_personnel(person_id)
        self.assertEqual(first, second)
        self.assertEqual(len(self.store._rows), 1)

    def test_tick_coordinator_runs_due_retirement_work_before_returning_at_tick(self):
        calls = []
        def handler(schedule, *, world_tick):
            calls.append((schedule.subject_ref, world_tick))
            return ScheduleExecutionResult(True)
        self.scheduler.handlers["police"] = handler
        from runtime.scheduling import ScheduleDefinition
        self.scheduler.register(ScheduleDefinition(
            "police", str(uuid4()), 1, "retire-at-one", expires_at_tick=1, priority=1000
        ))
        class Registrar:
            def schedule_active_workforce(self):
                return None
        coordinator = RetirementTickCoordinator(self.kernel, self.scheduler, Registrar())
        from runtime.simulation_director import SimulationDirector
        self.assertIsInstance(coordinator.director, SimulationDirector)

        state = coordinator.advance_one_tick()

        self.assertEqual(state.world_tick, 1)
        self.assertEqual(calls[0][1], 1)
        self.assertEqual(self.store.inspect(1)["status"], "completed")

    def test_coordinator_reruns_idempotent_registrars_after_npc_decision_handlers(self):
        calls=[]
        class Registrar:
            def schedule_due_terms(self):
                calls.append("register")
        class RetirementRegistrar:
            def schedule_active_workforce(self): pass
        coordinator=RetirementTickCoordinator(
            self.kernel,self.scheduler,RetirementRegistrar(),
            additional_registrars=(Registrar(),),
        )
        coordinator.advance_one_tick()
        self.assertEqual(calls,["register","register"])

    def test_failed_noncritical_npc_schedule_does_not_hold_player_clock(self):
        calls = []
        def handler(schedule, *, world_tick):
            calls.append((schedule.subject_ref, world_tick))
            if schedule.subject_ref == "npc-patrol-decision":
                return ScheduleExecutionResult(
                    False, "npc_task_failed", world_tick + 1
                )
            return ScheduleExecutionResult(True)
        self.scheduler.handlers["police"] = handler
        from runtime.scheduling import ScheduleDefinition
        self.scheduler.register(ScheduleDefinition(
            "police", "npc-patrol-decision", 1, "npc-patrol:tick-1",
            priority=80,
        ))
        self.scheduler.register(ScheduleDefinition(
            "police", "bp08-roster-planner", 1, "bp08-roster:tick-1",
            priority=70,
        ))
        class Registrar:
            def schedule_active_workforce(self):
                return None
        coordinator = RetirementTickCoordinator(
            self.kernel, self.scheduler, Registrar()
        )

        state = coordinator.advance_one_tick()

        self.assertEqual(state.world_tick, 1)
        self.assertEqual(
            calls,
            [("npc-patrol-decision", 1), ("bp08-roster-planner", 1)],
        )
        self.assertEqual(self.store.inspect(1)["status"], "failed")
        self.assertEqual(self.store.inspect(2)["status"], "completed")

    def test_failed_retirement_holds_world_tick_for_same_tick_retry(self):
        calls = []
        def handler(schedule, *, world_tick):
            calls.append(world_tick)
            if len(calls) == 1:
                return ScheduleExecutionResult(False, "retirement_execution_failed", world_tick)
            return ScheduleExecutionResult(True)
        self.scheduler.handlers["police"] = handler
        from runtime.scheduling import ScheduleDefinition
        self.scheduler.register(ScheduleDefinition(
            "police", str(uuid4()), 1, "retry-retirement", expires_at_tick=1, priority=1000
        ))
        class Registrar:
            def schedule_active_workforce(self):
                return None
        coordinator = RetirementTickCoordinator(self.kernel, self.scheduler, Registrar())

        with self.assertRaisesRegex(RuntimeError, "world time is held"):
            coordinator.advance_one_tick()
        self.assertEqual(self.kernel.status().world_tick, 1)
        state = coordinator.advance_one_tick()
        self.assertEqual(state.world_tick, 2)
        self.assertEqual(calls, [1, 1])


if __name__ == "__main__":
    unittest.main()
