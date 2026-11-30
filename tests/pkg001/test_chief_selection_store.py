"""Tests for the PostgreSQL-backed BP05 frozen Chief selection snapshot."""
import unittest
from types import SimpleNamespace
from uuid import uuid4

from runtime.bp07_service_year import ServiceYearProjection, ServiceYearReading
from runtime.chief_selection_store import PostgresChiefSelectionStore
from runtime.police_chief_selection import ChiefSelectionError, INTERVIEW_METRICS


def metrics(score):
    return {key: score for key in INTERVIEW_METRICS}


def service_reading(personnel_id, completed=34):
    return ServiceYearReading(
        status="resolved",
        personnel_id=personnel_id,
        appointment_id=uuid4(),
        service_state="active",
        projection=ServiceYearProjection(
            status="resolved", service_start_tick=0, evaluation_tick=55,
            service_start_date=None, evaluation_date=None,
            completed_service_years=completed,
            thirty_fifth_anniversary_tick=100,
            retirement_due=False,
        ),
        configuration_id="test-calendar",
        configuration_version=1,
        appointment_source_ref="BP06:test",
    )


class FakeCursor:
    def __init__(self, cycle_row, assessment_rows):
        self.cycle_row = cycle_row
        self.assessment_rows = assessment_rows
        self.calls = []
        self.current = []
        self.last = None
        self.population_states = {}

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def execute(self, query, params):
        self.calls.append((query, params))
        if "population_state_at_tick" in query:
            self.last = self.population_states.get(params[1], (1, 1, 1, 55))
        elif "chief_selection_cycle" in query:
            self.last = self.cycle_row
        elif "chief_interview_assessment" in query:
            self.current = self.assessment_rows

    def fetchone(self):
        return self.last

    def fetchall(self):
        return self.current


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


class FakeServiceReader:
    def __init__(self, readings):
        self.readings = readings
        self.calls = []

    def read(self, personnel_id, tick):
        self.calls.append((personnel_id, tick))
        return self.readings[personnel_id]


class ChiefSelectionStoreTests(unittest.TestCase):
    def make_store(self, candidates, assessments, readings, route="service_year_interview", cohort=35):
        shortlist = [
            {
                "personnel_id": str(person),
                "service_number": service_number,
                "rank_order": rank_order,
                "service_year": service_year,
            }
            for person, service_number, rank_order, service_year in candidates
        ]
        cursor = FakeCursor((shortlist, route, cohort, 55), assessments)
        cursor.population_states = {
            person: (index + 1, 1, 1, 55)
            for index, (person, _, _, _) in enumerate(candidates)
        }
        reader = FakeServiceReader(readings)
        store = PostgresChiefSelectionStore(
            lambda: FakeConnection(cursor),
            reader,
            SimpleNamespace(status=lambda: SimpleNamespace(world_tick=55)),
        )
        return store, cursor, reader

    def test_reads_frozen_candidate_rank_and_cycle_assessments(self):
        person = uuid4()
        store, cursor, reader = self.make_store(
            [(person, "SW-001", 9, 35)],
            [(person, metrics(88))],
            {person: service_reading(person)},
        )
        result = store.select(uuid4())
        self.assertEqual(result.selected_personnel_id, str(person))
        self.assertEqual(result.cohort_year, 35)
        self.assertEqual(reader.calls, [(person, 55)])
        self.assertIn("chief_selection_cycle", cursor.calls[0][0])
        self.assertIn("population_state_at_tick", cursor.calls[1][0])
        self.assertEqual(cursor.calls[2][1][1], 55)

    def test_missing_shortlisted_interview_fails_closed(self):
        person = uuid4()
        store, _, _ = self.make_store(
            [(person, "SW-002", 8, 35)], [], {person: service_reading(person)}
        )
        with self.assertRaises(ChiefSelectionError):
            store.select(uuid4())

    def test_duplicate_frozen_candidate_identity_fails_closed(self):
        person = uuid4()
        store, _, _ = self.make_store(
            [(person, "SW-003", 8, 35), (person, "SW-003", 8, 35)],
            [(person, metrics(80))],
            {person: service_reading(person)},
        )
        with self.assertRaises(ChiefSelectionError):
            store.select(uuid4())

    def test_nonexistent_cycle_fails_closed(self):
        cursor = FakeCursor(None, [])
        store = PostgresChiefSelectionStore(
            lambda: FakeConnection(cursor),
            FakeServiceReader({}),
            SimpleNamespace(status=lambda: SimpleNamespace(world_tick=55)),
        )
        with self.assertRaises(ChiefSelectionError):
            store.select(uuid4())

    def test_cycle_tick_must_match_current_tick(self):
        person = uuid4()
        store, cursor, _ = self.make_store(
            [(person, "SW-004", 8, 35)],
            [(person, metrics(80))],
            {person: service_reading(person)},
        )
        cursor.cycle_row = (cursor.cycle_row[0], "service_year_interview", 35, 54)
        with self.assertRaises(ChiefSelectionError):
            store.select(uuid4())

    def test_interview_assessment_outside_frozen_shortlist_fails_closed(self):
        person = uuid4()
        outsider = uuid4()
        store, _, _ = self.make_store(
            [(person, "SW-005", 8, 35)],
            [(outsider, metrics(80))],
            {person: service_reading(person)},
        )
        with self.assertRaises(ChiefSelectionError):
            store.select(uuid4())

    def test_non_living_candidate_fails_closed(self):
        person = uuid4()
        store, cursor, _ = self.make_store(
            [(person, "SW-006", 8, 35)],
            [(person, metrics(80))],
            {person: service_reading(person)},
        )
        cursor.population_states[person] = (101, 2, 2, 55)
        with self.assertRaisesRegex(ChiefSelectionError, "not living and included"):
            store.select(uuid4())

    def test_out_of_scope_candidate_fails_closed(self):
        person = uuid4()
        store, cursor, _ = self.make_store(
            [(person, "SW-007", 8, 35)],
            [(person, metrics(80))],
            {person: service_reading(person)},
        )
        cursor.population_states[person] = (102, 1, 2, 55)
        with self.assertRaisesRegex(ChiefSelectionError, "not living and included"):
            store.select(uuid4())

    def test_missing_historical_population_state_fails_closed(self):
        person = uuid4()
        store, cursor, _ = self.make_store(
            [(person, "SW-008", 8, 35)],
            [(person, metrics(80))],
            {person: service_reading(person)},
        )
        cursor.population_states[person] = None
        with self.assertRaisesRegex(ChiefSelectionError, "no historical BP03"):
            store.select(uuid4())

    def test_cycle_id_must_be_uuid(self):
        cursor = FakeCursor(([], "service_year_interview", 35, 55), [])
        store = PostgresChiefSelectionStore(
            lambda: FakeConnection(cursor),
            FakeServiceReader({}),
            SimpleNamespace(status=lambda: SimpleNamespace(world_tick=55)),
        )
        with self.assertRaises(TypeError):
            store.select("not-a-uuid")


if __name__ == "__main__":
    unittest.main()
