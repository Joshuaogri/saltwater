"""Tests for BP07 exact-boundary mandatory retirement."""
import unittest
from types import SimpleNamespace
from uuid import uuid4

from runtime.bp07_service_year import ServiceYearProjection, ServiceYearReading
from runtime.bp07_retirement import (
    PostgresMandatoryRetirementService,
    RetirementBoundaryMissedError,
    RetirementNotDueError,
)
from runtime.police_chief_selection import ChiefSelectionError


def service_reading(person_id, anniversary=100, tick=100, due=True,
                   status="resolved", state="active", config="saltwater-test", version=2):
    projection = None if status != "resolved" else ServiceYearProjection(
        status="resolved", service_start_tick=0, evaluation_tick=tick,
        service_start_date=None, evaluation_date=None,
        completed_service_years=35, thirty_fifth_anniversary_tick=anniversary,
        retirement_due=due,
    )
    return ServiceYearReading(
        status=status, personnel_id=person_id, appointment_id=uuid4(),
        service_state=state, projection=projection,
        configuration_id=config, configuration_version=version,
        appointment_source_ref="BP06:test",
        reason="fixture unresolved" if status != "resolved" else None,
    )


class FakeCursor:
    def __init__(self, lookup=None, function_result=(9001,)):
        self.lookup = lookup
        self.function_result = function_result
        self.calls = []
        self.last = None

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def execute(self, query, params=None):
        self.calls.append((query, params))
        if "FROM sw_core.simulation_event" in query:
            self.last = self.lookup
        elif "retire_career_at_tick" in query:
            self.last = self.function_result
        else:
            self.last = None

    def fetchone(self):
        return self.last


class FakeConnection:
    def __init__(self, cursor):
        self._cursor = cursor

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def cursor(self):
        return self._cursor

    def close(self):
        pass


class FakeReader:
    def __init__(self, result):
        self.result = result
        self.calls = []

    def read(self, personnel_id, tick):
        self.calls.append((personnel_id, tick))
        return self.result


class MandatoryRetirementTests(unittest.TestCase):
    def make_service(self, person_id, tick, reading, cursors):
        reader = FakeReader(reading)
        cursor_iter = iter(cursors)
        service = PostgresMandatoryRetirementService(
            lambda: FakeConnection(next(cursor_iter)),
            reader,
            SimpleNamespace(status=lambda: SimpleNamespace(world_tick=tick)),
        )
        return service, reader

    def test_exact_35_year_tick_runs_atomic_bp06_bp07_writer(self):
        person_id = uuid4()
        lookup = FakeCursor(lookup=None)
        writer = FakeCursor(function_result=(9001,))
        service, reader = self.make_service(
            person_id, 100, service_reading(person_id), [lookup, writer]
        )

        result = service.retire(person_id)

        self.assertEqual(result.personnel_id, person_id)
        self.assertEqual(result.event_id, 9001)
        self.assertEqual(result.retirement_tick, 100)
        self.assertEqual(result.temporal_configuration_id, "saltwater-test")
        self.assertEqual(reader.calls, [(person_id, 100)])
        self.assertEqual(writer.calls[0][1][0:4], (person_id, 100, "saltwater-test", 2))
        self.assertIn("retire_career_at_tick", writer.calls[0][0])

    def test_before_anniversary_does_not_write(self):
        person_id = uuid4()
        service, _ = self.make_service(
            person_id, 99, service_reading(person_id, anniversary=100, tick=99, due=False),
            [FakeCursor(lookup=None)],
        )
        with self.assertRaises(RetirementNotDueError):
            service.retire(person_id)

    def test_after_anniversary_refuses_late_or_backdated_retirement(self):
        person_id = uuid4()
        service, _ = self.make_service(
            person_id, 101, service_reading(person_id, anniversary=100, tick=101, due=True),
            [FakeCursor(lookup=None)],
        )
        with self.assertRaises(RetirementBoundaryMissedError):
            service.retire(person_id)

    def test_unresolved_service_history_fails_closed(self):
        person_id = uuid4()
        service, _ = self.make_service(
            person_id, 100, service_reading(person_id, status="unresolved"),
            [FakeCursor(lookup=None)],
        )
        with self.assertRaisesRegex(ChiefSelectionError, "unresolved"):
            service.retire(person_id)

    def test_suspended_service_does_not_retire_without_credit_rule(self):
        person_id = uuid4()
        service, _ = self.make_service(
            person_id, 100, service_reading(person_id, state="suspended"),
            [FakeCursor(lookup=None)],
        )
        with self.assertRaisesRegex(ChiefSelectionError, "serving sworn officer"):
            service.retire(person_id)

    def test_completed_retirement_is_idempotently_read_without_reprojection(self):
        person_id = uuid4()
        attributes = {
            "personnel_id": str(person_id),
            "retirement_tick": 100,
            "temporal_configuration_id": "saltwater-test",
            "temporal_configuration_version": 2,
        }
        lookup = FakeCursor(lookup=(9001, 100, attributes))
        service, reader = self.make_service(person_id, 100, None, [lookup])

        result = service.retire(person_id)

        self.assertEqual(result.event_id, 9001)
        self.assertEqual(result.temporal_configuration_id, "saltwater-test")
        self.assertEqual(reader.calls, [])


if __name__ == "__main__":
    unittest.main()
