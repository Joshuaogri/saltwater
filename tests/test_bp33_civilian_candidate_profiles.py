import unittest
from decimal import Decimal
from contextlib import contextmanager

from runtime.bp33_civilian_candidate_profiles import (
    BP33CandidateProfileError,
    PostgresBP33CandidateProfileProvider,
)


class Cursor:
    def __init__(self, claim_rows, evidence_rows=()):
        self.claim_rows = claim_rows
        self.evidence_rows = evidence_rows
        self.query = None
        self.params = None
        self.calls = []

    def execute(self, query, params):
        self.query, self.params = query, params
        self.calls.append((query, params))

    def fetchall(self):
        if "civilian_candidate_evidence" in self.query:
            return self.evidence_rows
        return self.claim_rows


class Connection:
    def __init__(self, claim_rows, evidence_rows=()):
        self.cursor_value = Cursor(claim_rows, evidence_rows)

    @contextmanager
    def cursor(self):
        yield self.cursor_value

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


class BP33CandidateProfileProviderTests(unittest.TestCase):
    def test_reads_bp03_claims_and_verified_bp33_experience_and_qualifications(self):
        conn = Connection([
            (12, "occupation_ref", "OCC-RET-001", "confirmed", Decimal("0.99")),
            (12, "skill_ref", "communication", "confirmed", Decimal("0.95")),
            (12, "skill_ref", {"skill_id": "customer_service"}, "confirmed", Decimal("0.90")),
            (13, "occupation_ref", "OCC-HEA-001", "confirmed", 1.0),
            (14, "occupation_ref", "OCC-RET-001", "reported", 1.0),
            (15, "occupation_ref", "OCC-RET-001", "confirmed", 0.4),
        ], [
            (12, "OCC-RET-001", "experience", Decimal("4.50"), None),
            (12, "OCC-RET-001", "experience", Decimal("2.00"), None),
            (12, "OCC-RET-001", "qualification", None, "CERT-FOOD-SAFETY-L2"),
            (12, "OCC-RET-001", "qualification", None, "CERT-RETAIL-OPS"),
        ])
        provider = PostgresBP33CandidateProfileProvider(lambda: conn)
        result = provider.candidates_for(requisition_id="REQ-1", occupation_id="OCC-RET-001", world_tick=50)
        self.assertEqual(len(result), 1)
        self.assertEqual(result[0]["person_ref"], "12")
        self.assertEqual(result[0]["skill_ids"], ("communication", "customer_service"))
        self.assertEqual(result[0]["years_experience"], 4.5)
        self.assertEqual(result[0]["qualification_refs"], ("CERT-FOOD-SAFETY-L2", "CERT-RETAIL-OPS"))
        self.assertEqual(len(conn.cursor_value.calls), 2)
        self.assertIn("sw_people.person_attribute_claim_current", conn.cursor_value.calls[0][0])
        self.assertIn("JOIN sw_people.population_state", conn.cursor_value.calls[0][0])
        self.assertIn("JOIN sw_people.person_residence_current", conn.cursor_value.calls[0][0])
        self.assertIn("population.life_status = 1", conn.cursor_value.calls[0][0])
        self.assertEqual(conn.cursor_value.calls[0][1], (0.8, 50))
        self.assertIn("sw_hr.civilian_candidate_evidence", conn.cursor_value.calls[1][0])
        self.assertIn("verification_status = 'verified'", conn.cursor_value.calls[1][0])
        self.assertIn("successor.supersedes_evidence_id = evidence.evidence_id", conn.cursor_value.calls[1][0])
        self.assertIn("successor.recorded_tick <= %s", conn.cursor_value.calls[1][0])
        self.assertEqual(conn.cursor_value.calls[1][1], ("OCC-RET-001", 50, 50))

    def test_conflicting_current_confirmed_occupations_exclude_candidate(self):
        conn = Connection([
            (12, "occupation_ref", "OCC-RET-001", "confirmed", 0.99),
            (12, "occupation_ref", "OCC-HEA-001", "confirmed", 0.98),
            (12, "skill_ref", "communication", "confirmed", 0.95),
        ], [
            (12, "OCC-RET-001", "experience", Decimal("4.50"), None),
        ])
        result = PostgresBP33CandidateProfileProvider(lambda: conn).candidates_for(
            requisition_id="REQ-1", occupation_id="OCC-RET-001", world_tick=50
        )
        self.assertEqual(result, ())

    def test_no_verified_experience_or_qualification_remains_unknown_or_empty(self):
        conn = Connection([(12, "occupation_ref", "OCC-RET-001", "confirmed", 0.9)])
        result = PostgresBP33CandidateProfileProvider(lambda: conn).candidates_for(
            requisition_id="REQ-1", occupation_id="OCC-RET-001", world_tick=1
        )
        self.assertIsNone(result[0]["years_experience"])
        self.assertEqual(result[0]["qualification_refs"], ())

    def test_rejects_malformed_bp03_rows(self):
        provider = PostgresBP33CandidateProfileProvider(
            lambda: Connection([("12", "occupation_ref", "OCC-RET-001", "confirmed", 0.9)])
        )
        with self.assertRaises(BP33CandidateProfileError):
            provider.candidates_for(requisition_id="REQ-1", occupation_id="OCC-RET-001", world_tick=1)

    def test_rejects_malformed_bp33_evidence(self):
        provider = PostgresBP33CandidateProfileProvider(
            lambda: Connection([], [( "12", "OCC-RET-001", "experience", Decimal("2"), None)])
        )
        with self.assertRaises(BP33CandidateProfileError):
            provider.candidates_for(requisition_id="REQ-1", occupation_id="OCC-RET-001", world_tick=1)

    def test_rejects_invalid_tick(self):
        provider = PostgresBP33CandidateProfileProvider(lambda: Connection([]))
        with self.assertRaises(BP33CandidateProfileError):
            provider.candidates_for(requisition_id="REQ-1", occupation_id="OCC-RET-001", world_tick=-1)

    def test_database_failure_fails_closed(self):
        def fail():
            raise RuntimeError("offline")
        provider = PostgresBP33CandidateProfileProvider(fail)
        with self.assertRaises(BP33CandidateProfileError):
            provider.candidates_for(requisition_id="REQ-1", occupation_id="OCC-RET-001", world_tick=1)


if __name__ == "__main__":
    unittest.main()
