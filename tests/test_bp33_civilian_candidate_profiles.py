import unittest
from decimal import Decimal
from contextlib import contextmanager

from runtime.bp33_civilian_candidate_profiles import (
    BP33CandidateProfileError,
    PostgresBP33CandidateProfileProvider,
)


class Cursor:
    def __init__(self, rows):
        self.rows = rows
        self.query = None
        self.params = None

    def execute(self, query, params):
        self.query, self.params = query, params

    def fetchall(self):
        return self.rows


class Connection:
    def __init__(self, rows):
        self.cursor_value = Cursor(rows)

    @contextmanager
    def cursor(self):
        yield self.cursor_value

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


class BP33CandidateProfileProviderTests(unittest.TestCase):
    def test_reads_confirmed_occupation_and_skill_claims_without_inventing_experience(self):
        conn = Connection([
            (12, "occupation_ref", "OCC-RET-001", "confirmed", Decimal("0.99")),
            (12, "skill_ref", "communication", "confirmed", Decimal("0.95")),
            (12, "skill_ref", {"skill_id": "customer_service"}, "confirmed", Decimal("0.90")),
            (13, "occupation_ref", "OCC-HEA-001", "confirmed", 1.0),
            (14, "occupation_ref", "OCC-RET-001", "reported", 1.0),
            (15, "occupation_ref", "OCC-RET-001", "confirmed", 0.4),
        ])
        provider = PostgresBP33CandidateProfileProvider(lambda: conn)
        result = provider.candidates_for(
            requisition_id="REQ-1", occupation_id="OCC-RET-001", world_tick=50
        )
        self.assertEqual(len(result), 1)
        self.assertEqual(result[0]["person_ref"], "12")
        self.assertEqual(result[0]["skill_ids"], ("communication", "customer_service"))
        self.assertIsNone(result[0]["years_experience"])
        self.assertIn("sw_people.person_attribute_claim_current", conn.cursor_value.query)
        self.assertEqual(conn.cursor_value.params, (0.8, 50))

    def test_rejects_malformed_bp03_rows(self):
        conn = Connection([("12", "occupation_ref", "OCC-RET-001", "confirmed", 0.9)])
        provider = PostgresBP33CandidateProfileProvider(lambda: conn)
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
