import unittest
from unittest.mock import patch
from runtime.bp14_crime_candidate_provider import PostgresBP14CrimeCandidateProvider
class FakeCursor:
    def __init__(self,existing=False): self.existing=existing; self.one=None; self.many=[]
    def __enter__(self): return self
    def __exit__(self,*args): return False
    def execute(self,sql,params=None):
        if "sw_crime.player_occurrence" in sql: self.one=("SWBP14-T000000000240",) if self.existing else None
        elif "SELECT DISTINCT" in sql: self.many=[("SW-D01-N1",),("SW-D02-N1",)]
        elif "resolve_bp02_location" in sql: self.one=(79,)
        elif "SELECT count(*)" in sql: self.one=(12,)
        elif "SELECT p.person_id" in sql: self.many=[(9001,"A Resident"),(9002,"B Resident"),(9003,"C Resident")]
    def fetchone(self): return self.one
    def fetchall(self): return self.many
class FakeConnection:
    def __init__(self,cursor): self._cursor=cursor
    def __enter__(self): return self
    def __exit__(self,*args): return False
    def cursor(self): return self._cursor
class BP14CandidateProviderTests(unittest.TestCase):
    def test_schedule_skips_tick_zero_and_non_due_ticks_without_database_access(self):
        calls=[]; provider=PostgresBP14CrimeCandidateProvider(lambda: calls.append(True))
        self.assertEqual(provider(0),()); self.assertEqual(provider(239),()); self.assertEqual(calls,[])
    def test_existing_occurrence_makes_same_tick_retry_idempotent(self):
        cursor=FakeCursor(existing=True); provider=PostgresBP14CrimeCandidateProvider(lambda:FakeConnection(cursor))
        self.assertEqual(provider(240),())
    def test_candidate_uses_canonical_bp03_people_and_bp02_location(self):
        cursor=FakeCursor(); provider=PostgresBP14CrimeCandidateProvider(lambda:FakeConnection(cursor)); expanded=object()
        with patch("runtime.bp14_crime_candidate_provider.generate_expanded_occurrence",return_value=expanded) as generate:
            candidates=provider(240)
        self.assertEqual(len(candidates),1); candidate=candidates[0]; self.assertIs(candidate["occurrence"],expanded)
        self.assertEqual(candidate["person_id_map"],{"bp03-person-9001":9001,"bp03-person-9002":9002,"bp03-person-9003":9003})
        self.assertEqual(candidate["location_identity"],{"location_ref":"bp02:bp02_neighbourhood:SW-D01-N1","spatial_id":79})
        self.assertEqual(generate.call_args.kwargs["occurred_tick"],240)
        self.assertEqual([p.person_id for p in generate.call_args.kwargs["people"]],["bp03-person-9001","bp03-person-9002","bp03-person-9003"])
if __name__=="__main__": unittest.main()
