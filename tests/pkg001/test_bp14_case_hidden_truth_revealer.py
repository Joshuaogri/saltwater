"""Contract tests for the trusted BP14 case-scoped reveal adapter."""
import unittest
from uuid import uuid4

from runtime.bp14_case_hidden_truth_revealer import (
    CaseHiddenTruthRevealError,
    PostgresCaseHiddenTruthRevealer,
)


class Cursor:
    def __init__(self, rows=None, error=None):
        self.rows = list(rows or [])
        self.error = error
        self.query = None
        self.params = None

    def execute(self, query, params):
        self.query, self.params = query, params
        if self.error:
            raise self.error

    def fetchall(self):
        return self.rows

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False


class Connection:
    def __init__(self, cursor):
        self.value = cursor

    def cursor(self):
        return self.value

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False


class PostgresCaseHiddenTruthRevealerTests(unittest.TestCase):
    def test_reads_only_the_case_scoped_security_definer_function(self):
        cursor = Cursor(rows=[(
            "OCC-001", 17, 21, "personal grievance", "METHOD-A",
            [{"event": "offence", "tick": 4}, {"event": "departure", "tick": 5}],
            4,
        )])
        revealer = PostgresCaseHiddenTruthRevealer(lambda: Connection(cursor))
        session_id = uuid4()
        result = revealer("PLAYER-1", "SW-CASE-1", session_id)
        self.assertIn("Hidden truth — case SW-CASE-1", result)
        self.assertIn("Perpetrator person ID: 17", result)
        self.assertIn("Victim person ID: 21", result)
        self.assertIn("Motive: personal grievance", result)
        self.assertIn("- offence (tick 4)", result)
        self.assertEqual(cursor.params, (session_id, "PLAYER-1", "SW-CASE-1"))
        self.assertIn("sw_crime.reveal_case_truth(%s, %s, %s)", cursor.query)
        self.assertNotIn("FROM sw_crime.hidden_truth", cursor.query)

    def test_returns_all_occurrences_linked_to_the_selected_case(self):
        cursor = Cursor(rows=[
            ("OCC-001", 17, 21, "motive one", "METHOD-A", [], 4),
            ("OCC-002", 18, 22, "motive two", "METHOD-B", [], 9),
        ])
        result = PostgresCaseHiddenTruthRevealer(
            lambda: Connection(cursor)
        )("PLAYER-1", "SW-CASE-1", uuid4())
        self.assertIn("OCC-001", result)
        self.assertIn("OCC-002", result)
        self.assertIn("motive two", result)

    def test_no_linked_occurrence_returns_no_revealable_truth(self):
        revealer = PostgresCaseHiddenTruthRevealer(lambda: Connection(Cursor()))
        self.assertEqual(revealer("PLAYER-1", "SW-CASE-1", uuid4()), "")

    def test_invalid_hidden_payload_fails_closed(self):
        cursor = Cursor(rows=[(
            "OCC-001", 17, 17, "motive", "METHOD-A", [], 4,
        )])
        revealer = PostgresCaseHiddenTruthRevealer(lambda: Connection(cursor))
        with self.assertRaises(CaseHiddenTruthRevealError):
            revealer("PLAYER-1", "SW-CASE-1", uuid4())

    def test_database_error_is_wrapped_without_disclosing_provider_details(self):
        cursor = Cursor(error=RuntimeError("restricted truth and database password"))
        revealer = PostgresCaseHiddenTruthRevealer(lambda: Connection(cursor))
        with self.assertRaises(CaseHiddenTruthRevealError) as raised:
            revealer("PLAYER-1", "SW-CASE-1", uuid4())
        self.assertNotIn("database password", str(raised.exception))
        self.assertNotIn("restricted truth", str(raised.exception))

    def test_invalid_player_or_case_is_rejected_before_database_access(self):
        cursor = Cursor()
        revealer = PostgresCaseHiddenTruthRevealer(lambda: Connection(cursor))
        with self.assertRaises(ValueError):
            revealer("", "SW-CASE-1", uuid4())
        with self.assertRaises(ValueError):
            revealer("PLAYER-1", "", uuid4())
        with self.assertRaises(ValueError):
            revealer("PLAYER-1", "SW-CASE-1", None)
        self.assertIsNone(cursor.query)


if __name__ == "__main__":
    unittest.main()
