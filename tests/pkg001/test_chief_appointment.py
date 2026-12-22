"""Tests for atomic BP05 NPC Chief appointment."""
import unittest
from types import SimpleNamespace
from uuid import uuid4

from runtime.bp07_service_year import ServiceYearProjection, ServiceYearReading
from runtime.chief_appointment import PostgresChiefAppointmentService, ChiefAppointmentError
from runtime.police_chief_selection import ChiefSelection


def selection(person_id):
    return ChiefSelection(
        selected_personnel_id=str(person_id),
        selected_service_number="SW-009",
        selected_service_year=35,
        selection_route="service_year_interview",
        cohort_year=35,
        shortlist_personnel_ids=(str(person_id),),
        interview_scores=((str(person_id), 90.0),),
    )


def reading(person_id):
    return ServiceYearReading(
        status="resolved", personnel_id=person_id, appointment_id=uuid4(),
        service_state="active",
        projection=ServiceYearProjection(
            status="resolved", service_start_tick=0, evaluation_tick=55,
            service_start_date=None, evaluation_date=None,
            completed_service_years=34, thirty_fifth_anniversary_tick=100,
            retirement_due=False,
        ),
        configuration_id="test-calendar", configuration_version=1,
        appointment_source_ref="BP06:test",
    )


class FakeTemporalConfiguration:
    configuration_id = "test-calendar"
    version = 1

    def anniversary_tick(self, tick, years):
        return tick + 100


class FakeTemporalStore:
    def load_active(self):
        return SimpleNamespace(configuration=FakeTemporalConfiguration())


class FakeCursor:
    def __init__(self, runtime_row=(55, 2, True), service_row=("sworn_officer", "active"),
                 careers=None, posts=None, occupancy="vacant", event_type=(17,),
                 existing_event=None, existing_appointment=None, prior_term_rows=None):
        self.runtime_row = runtime_row
        self.service_row = service_row
        self.careers = careers or []
        self.posts = posts or []
        self.occupancy = occupancy
        self.event_type = event_type
        self.existing_event = existing_event
        self.existing_appointment = existing_appointment
        self.prior_term_rows = prior_term_rows or []
        self.calls = []
        self.last = None

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def execute(self, query, params=None):
        self.calls.append((query, params))
        if "FROM sw_police.chief_term t" in query and "renewal_accepted" in query:
            self.last = self.prior_term_rows
        elif "FROM sw_runtime.state" in query:
            self.last = self.runtime_row
        elif "FROM sw_runtime.active_temporal_configuration" in query:
            self.last = ("test-calendar", 1)
        elif "SELECT COALESCE(max(term_number)" in query:
            self.last = (1,)
        elif "WHERE idempotency_key=%s" in query:
            self.last = self.existing_event
        elif "personnel_service_at_tick" in query:
            self.last = self.service_row
        elif "FROM sw_police.career_episode" in query:
            self.last = self.careers
        elif "FROM sw_police.authorised_post" in query:
            self.last = self.posts
        elif "authorised_post_occupancy_at_tick" in query:
            self.last = (self.occupancy,)
        elif "event_code='CAREER_POST_APPOINTED'" in query:
            self.last = self.event_type
        elif "INSERT INTO sw_core.simulation_event" in query:
            self.last = (1001,)
        elif "FROM sw_police.career_post_appointment" in query:
            self.last = self.existing_appointment
        else:
            self.last = None

    def fetchone(self):
        return self.last

    def fetchall(self):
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


class FakeSelectionStore:
    def __init__(self, result):
        self.result = result
        self.cycles = []

    def select(self, cycle_id):
        self.cycles.append(cycle_id)
        return self.result

    def select_opening(self):
        return ChiefSelection(
            selected_personnel_id=self.result.selected_personnel_id,
            selected_service_number=self.result.selected_service_number,
            selected_service_year=1,
            selection_route="highest_rank_below_30_years",
            cohort_year=None,
            shortlist_personnel_ids=(self.result.selected_personnel_id,),
            interview_scores=(),
        )


class FakeServiceReader:
    def __init__(self, result):
        self.result = result
        self.calls = []

    def read(self, personnel_id, tick):
        self.calls.append((personnel_id, tick))
        return self.result


class ChiefAppointmentTests(unittest.TestCase):
    def make_service(self, cursor, person_id):
        selected = selection(person_id)
        store = FakeSelectionStore(selected)
        service_reader = FakeServiceReader(reading(person_id))
        service = PostgresChiefAppointmentService(
            lambda: FakeConnection(cursor), store, service_reader,
            SimpleNamespace(status=lambda: SimpleNamespace(world_tick=55)),
            FakeTemporalStore(),
        )
        return service, store, service_reader, selected

    def test_opening_initialisation_appoints_rank_compatible_officer_at_tick_zero(self):
        person_id = uuid4()
        cursor = FakeCursor(
            runtime_row=(0, 1, False),
            careers=[(uuid4(), 1, 1, 9)],
            posts=[("chief-post", "SWPS-POS-CHIEF", "vacant")],
        )
        service, store, service_reader, _ = self.make_service(cursor, person_id)
        service_reader.result = ServiceYearReading(
            status="resolved", personnel_id=person_id, appointment_id=uuid4(),
            service_state="active",
            projection=ServiceYearProjection(
                status="resolved", service_start_tick=0, evaluation_tick=0,
                service_start_date=None, evaluation_date=None,
                completed_service_years=0, thirty_fifth_anniversary_tick=350,
                retirement_due=False,
            ),
            configuration_id="test-calendar", configuration_version=1,
            appointment_source_ref="BP06:opening",
        )

        result = service.appoint(opening_initialisation=True)

        self.assertIsNone(result.selection_cycle_id)
        self.assertEqual(result.effective_tick, 0)
        self.assertEqual(result.selection.selection_route, "highest_rank_below_30_years")
        self.assertEqual(store.cycles, [])
        self.assertTrue(any("BP05:chief-opening-initialisation:v1" in str(params)
                            for query, params in cursor.calls
                            if "INSERT INTO sw_core.simulation_event" in query))
        term_call = next((q, p) for q, p in cursor.calls if "INSERT INTO sw_police.chief_term(" in q)
        self.assertIsNone(term_call[1][5])
        self.assertEqual(term_call[1][6], 0)

    def test_opening_initialisation_rejects_player_present_or_nonzero_tick(self):
        person_id = uuid4()
        for runtime_row in ((0, 2, True), (1, 1, False)):
            cursor = FakeCursor(runtime_row=runtime_row)
            service, _, service_reader, _ = self.make_service(cursor, person_id)
            service_reader.result = ServiceYearReading(
                status="resolved", personnel_id=person_id, appointment_id=uuid4(),
                service_state="active",
                projection=ServiceYearProjection(
                    status="resolved", service_start_tick=0, evaluation_tick=0,
                    service_start_date=None, evaluation_date=None,
                    completed_service_years=0, thirty_fifth_anniversary_tick=350,
                    retirement_due=False,
                ),
                configuration_id="test-calendar", configuration_version=1,
                appointment_source_ref="BP06:opening",
            )
            with self.assertRaises(ChiefAppointmentError):
                service.appoint(opening_initialisation=True)
            self.assertFalse(any("INSERT INTO sw_core.simulation_event" in q
                                 for q, _ in cursor.calls))

    def test_selected_officer_is_appointed_to_the_canonical_vacant_post(self):
        person_id = uuid4()
        cursor = FakeCursor(
            careers=[(uuid4(), 9, 1, 9)],
            posts=[("SWPS-POST-SWPS-DIV-EXEC-SWPS-POS-CHIEF-001",
                    "SWPS-POS-CHIEF", "vacant")],
        )
        service, store, service_reader, selected = self.make_service(cursor, person_id)
        cycle = uuid4()

        result = service.appoint(cycle)

        self.assertEqual(result.selection, selected)
        self.assertEqual(result.selection_cycle_id, cycle)
        self.assertEqual(result.effective_tick, 55)
        self.assertEqual(result.event_id, 1001)
        self.assertEqual(store.cycles, [cycle])
        self.assertEqual(service_reader.calls, [(person_id, 55)])
        self.assertTrue(any("INSERT INTO sw_core.simulation_event" in q for q, _ in cursor.calls))
        appointment_call = next((q, p) for q, p in cursor.calls if "INSERT INTO sw_police.career_post_appointment" in q)
        self.assertEqual(appointment_call[1][2], person_id)
        self.assertEqual(appointment_call[1][5], 55)
        self.assertEqual(appointment_call[1][6], 99)
        term_call = next((q, p) for q, p in cursor.calls if "INSERT INTO sw_police.chief_term(" in q)
        self.assertEqual(term_call[1][1], person_id)
        self.assertIsNone(term_call[1][5])
        self.assertEqual(term_call[1][6], 55)
        self.assertEqual(term_call[1][7], 100)
        self.assertEqual(term_call[1][8], "test-calendar")
        self.assertEqual(term_call[1][9], 1)

    def test_accepted_renewal_retains_incumbent_and_links_prior_term(self):
        person_id,prior_term_id=uuid4(),uuid4()
        cursor=FakeCursor(
            runtime_row=(56,2,True),
            careers=[(uuid4(),9,1,9)],
            posts=[("chief-post","SWPS-POS-CHIEF","vacant")],
            prior_term_rows=[(person_id,"chief-post",1,56,"SW-009")],
        )
        service,store,service_reader,selected=self.make_service(cursor,person_id)
        service._runtime=SimpleNamespace(status=lambda:SimpleNamespace(world_tick=56))
        result=service.renew(prior_term_id)
        self.assertEqual(result.selection.selected_personnel_id,str(person_id))
        self.assertIsNone(result.selection_cycle_id)
        self.assertEqual(result.renewal_of_term_id,prior_term_id)
        self.assertEqual(result.effective_tick,56)
        self.assertEqual(store.cycles,[])
        self.assertEqual(service_reader.calls,[(person_id,56)])
        term_call=next((q,p) for q,p in cursor.calls if "INSERT INTO sw_police.chief_term(" in q)
        self.assertEqual(term_call[1][1],person_id)
        self.assertEqual(term_call[1][5],prior_term_id)
        self.assertEqual(term_call[1][6],56)
        self.assertEqual(term_call[1][7],100)
        self.assertEqual(term_call[1][10],1001)

    def test_stale_world_tick_aborts_before_writing(self):
        person_id = uuid4()
        cursor = FakeCursor(runtime_row=(56, 2, True))
        service, _, _, _ = self.make_service(cursor, person_id)
        with self.assertRaises(ChiefAppointmentError):
            service.appoint(uuid4())
        self.assertFalse(any("INSERT INTO sw_core.simulation_event" in q for q, _ in cursor.calls))

    def test_occupied_chief_post_requires_handover_first(self):
        person_id = uuid4()
        cursor = FakeCursor(
            careers=[(uuid4(), 9, 1, 9)],
            posts=[("chief-post", "SWPS-POS-CHIEF", "filled")],
            occupancy="filled",
        )
        service, _, _, _ = self.make_service(cursor, person_id)
        with self.assertRaisesRegex(ChiefAppointmentError, "handover"):
            service.appoint(uuid4())

    def test_non_serving_candidate_is_rejected_inside_appointment_transaction(self):
        person_id = uuid4()
        cursor = FakeCursor(service_row=("sworn_officer", "suspended"))
        service, _, _, _ = self.make_service(cursor, person_id)
        with self.assertRaisesRegex(ChiefAppointmentError, "service state changed"):
            service.appoint(uuid4())


    def test_service_year_and_term_calendars_must_match(self):
        person_id = uuid4()
        cursor = FakeCursor()
        service, _, service_reader, _ = self.make_service(cursor, person_id)
        service_reader.result = ServiceYearReading(
            status="resolved", personnel_id=person_id, appointment_id=uuid4(),
            service_state="active",
            projection=ServiceYearProjection(
                status="resolved", service_start_tick=0, evaluation_tick=55,
                service_start_date=None, evaluation_date=None,
                completed_service_years=34, thirty_fifth_anniversary_tick=100,
                retirement_due=False,
            ),
            configuration_id="different-calendar", configuration_version=2,
            appointment_source_ref="BP06:test",
        )
        with self.assertRaisesRegex(ChiefAppointmentError, "different BP37 calendar"):
            service.appoint(uuid4())
        self.assertFalse(any("INSERT INTO sw_core.simulation_event" in q for q, _ in cursor.calls))

    def test_five_year_term_is_shortened_by_earlier_retirement_boundary(self):
        person_id = uuid4()
        service = self.make_service(
            FakeCursor(
                careers=[(uuid4(), 9, 1, 9)],
                posts=[("chief-post", "SWPS-POS-CHIEF", "vacant")],
            ),
            person_id,
        )[0]
        service._service_year_reader.result = ServiceYearReading(
            status="resolved", personnel_id=person_id, appointment_id=uuid4(),
            service_state="active",
            projection=ServiceYearProjection(
                status="resolved", service_start_tick=0, evaluation_tick=55,
                service_start_date=None, evaluation_date=None,
                completed_service_years=20, thirty_fifth_anniversary_tick=200,
                retirement_due=False,
            ),
            configuration_id="test-calendar", configuration_version=1,
            appointment_source_ref="BP06:test",
        )
        result_cursor = service._connect()._cursor
        service.appoint(uuid4())
        appointment_call = next((q, p) for q, p in result_cursor.calls if "INSERT INTO sw_police.career_post_appointment" in q)
        self.assertEqual(appointment_call[1][6], 154)

if __name__ == "__main__":
    unittest.main()
