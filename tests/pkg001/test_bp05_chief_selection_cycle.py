"""BP05 Chief selection-cycle opening tests."""
import json
import unittest
from types import SimpleNamespace
from uuid import uuid4, uuid5, NAMESPACE_URL
from runtime.bp05_chief_selection_cycle import ChiefSelectionCycleError, PostgresChiefSelectionCycleService
from runtime.bp07_service_year import ServiceYearProjection, ServiceYearReading

def reading(person, years, state="active", retirement_due=False):
    return ServiceYearReading(
        status="resolved", personnel_id=person, appointment_id=uuid4(), service_state=state,
        projection=ServiceYearProjection(
            status="resolved", service_start_tick=0, evaluation_tick=99,
            service_start_date=None, evaluation_date=None, completed_service_years=years,
            thirty_fifth_anniversary_tick=120, retirement_due=retirement_due,
        ),
        configuration_id="calendar", configuration_version=1, appointment_source_ref="BP06:test",
    )

class Cursor:
    def __init__(self, term_rows, candidate_rows, writer_id=None):
        self.term_rows=term_rows; self.candidate_rows=candidate_rows
        self.writer_id=writer_id or uuid4(); self.result=None; self.calls=[]
    def __enter__(self): return self
    def __exit__(self,*_): return False
    def execute(self, query, params=None):
        self.calls.append((query,params))
        if "FROM sw_police.chief_term t" in query: self.result=self.term_rows
        elif "FROM sw_police.career_rank_assignment ra" in query:
            self.result=[row for row in self.candidate_rows if 6 <= row[2] <= 8] if "rd.rank_order BETWEEN 6 AND 8" in query else self.candidate_rows
        elif "record_chief_selection_cycle" in query: self.result=(params[0],)
        else: raise AssertionError(query)
    def fetchall(self): return self.result
    def fetchone(self): return self.result

class Connection:
    def __init__(self,cursor): self.c=cursor
    def __enter__(self): return self
    def __exit__(self,*_): return False
    def cursor(self): return self.c
    def close(self): pass

class Reader:
    def __init__(self,readings): self.readings=readings
    def read(self,person,tick): return self.readings[person]

class ChiefSelectionCycleTests(unittest.TestCase):
    def make_service(self, rows, readings):
        term=uuid4(); cycle=uuid5(NAMESPACE_URL, f"bp05:chief-selection-cycle:{term}")
        cursor=Cursor([(term,99,None,None,"renewal_rejected")],rows,writer_id=cycle)
        service=PostgresChiefSelectionCycleService(
            lambda:Connection(cursor),Reader(readings),
            SimpleNamespace(status=lambda:SimpleNamespace(world_tick=99)),"player:test",
        )
        return service,cursor,cycle

    def test_freezes_top_three_from_first_nonempty_cohort(self):
        people=[uuid4() for _ in range(4)]
        rows=[(people[0],"SW-1",7),(people[1],"SW-2",9),(people[2],"SW-3",8),(people[3],"SW-4",6)]
        service,cursor,cycle=self.make_service(rows,{p:reading(p,34) for p in people})
        self.assertEqual(service.open_for_current_outgoing_term(),cycle)
        args=next(params for query,params in cursor.calls if "record_chief_selection_cycle" in query)
        self.assertEqual((args[2],args[3]),("service_year_interview",35))
        shortlist=json.loads(args[4])
        expected = [str(people[2]), str(people[0]), str(people[3])]
        self.assertEqual([r["personnel_id"] for r in shortlist],expected)
        self.assertNotIn(str(people[1]),[r["personnel_id"] for r in shortlist])

    def test_cycle_identity_is_stable_across_same_tick_retries(self):
        person=uuid4()
        service,cursor,cycle=self.make_service(
            [(person,"SW-RETRY",8)],{person:reading(person,34)}
        )
        first=service.open_for_current_outgoing_term()
        second=service.open_for_current_outgoing_term()
        self.assertEqual(first,second)
        writer_params=[params for query,params in cursor.calls if "record_chief_selection_cycle" in query]
        self.assertEqual(writer_params[0][0],writer_params[1][0])
        self.assertEqual(first,writer_params[0][0])

    def test_below_thirty_fallback_uses_highest_ranked_single_officer(self):
        people=[uuid4(),uuid4()]
        service,cursor,cycle=self.make_service(
            [(people[0],"SW-1",7),(people[1],"SW-2",8)],{p:reading(p,20) for p in people})
        self.assertEqual(service.open_for_current_outgoing_term(),cycle)
        args=next(params for query,params in cursor.calls if "record_chief_selection_cycle" in query)
        self.assertEqual((args[2],args[3]),("highest_rank_below_30_years",None))
        self.assertEqual(json.loads(args[4])[0]["personnel_id"],str(people[1]))

    def test_mandatory_retirement_opens_cycle_at_exclusive_boundary(self):
        person=uuid4()
        service, cursor, cycle=self.make_service(
            [(person,"SW-RET-1",8)],
            {person:reading(person,34)},
        )
        term=cursor.term_rows[0][0]
        cursor.term_rows=[(term,99,None,None,"term_ended_retirement")]
        self.assertEqual(service.open_for_current_outgoing_term(),cycle)
        term_call=cursor.calls[0]
        self.assertIn("term_ended_retirement",term_call[0])
        self.assertEqual(term_call[1],(99,))

    def test_requires_exact_current_outgoing_term(self):
        service,_,_=self.make_service([], {})
        service._connect=lambda:Connection(Cursor([],[]))
        with self.assertRaises(ChiefSelectionCycleError): service.open_for_current_outgoing_term()

    def test_excludes_nonserving_and_retirement_due_candidates(self):
        people=[uuid4(),uuid4(),uuid4()]
        rows=[(people[0],"SW-1",9),(people[1],"SW-2",8),(people[2],"SW-3",7)]
        readings={people[0]:reading(people[0],34,state="suspended"),
                  people[1]:reading(people[1],34,retirement_due=True),
                  people[2]:reading(people[2],34)}
        service,cursor,cycle=self.make_service(rows,readings)
        self.assertEqual(service.open_for_current_outgoing_term(),cycle)
        args=next(params for query,params in cursor.calls if "record_chief_selection_cycle" in query)
        self.assertEqual([r["personnel_id"] for r in json.loads(args[4])],[str(people[2])])
        candidate_query=next(query for query,_ in cursor.calls if "FROM sw_police.career_rank_assignment ra" in query)
        self.assertIn("rd.rank_order BETWEEN 6 AND 8",candidate_query)

if __name__ == "__main__": unittest.main()
