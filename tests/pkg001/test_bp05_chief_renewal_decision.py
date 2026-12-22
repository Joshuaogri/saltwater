"""Player-bound BP05 Chief renewal offer and decision tests."""
import unittest
from uuid import uuid4

from runtime.bp05_chief_renewal_decision import (
    ChiefRenewalDecisionError, PostgresPlayerChiefRenewalService,
)


class FakeCursor:
    def __init__(self, offer_rows=None, event_id=88, fail=None):
        self.offer_rows = list(offer_rows or [])
        self.event_id = event_id
        self.fail = fail
        self.calls = []
        self.last = None

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def execute(self, query, params=None):
        self.calls.append((query, params))
        if "player_chief_renewal_offer" in query:
            self.last = self.offer_rows
        elif "respond_to_player_chief_renewal" in query:
            if self.fail:
                raise RuntimeError(self.fail)
            self.last = (self.event_id,)
        else:
            raise AssertionError("unexpected SQL")

    def fetchall(self):
        return self.last

    def fetchone(self):
        return self.last


class FakeConnection:
    def __init__(self, cursor):
        self.cursor_instance, self.closed = cursor, False

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def cursor(self):
        return self.cursor_instance

    def close(self):
        self.closed = True


class PlayerChiefRenewalTests(unittest.TestCase):
    def setUp(self):
        self.player_id, self.term_id = uuid4(), uuid4()

    def service(self, cursor):
        return PostgresPlayerChiefRenewalService(
            lambda: FakeConnection(cursor), str(self.player_id)
        )

    def test_player_offer_uses_purpose_scoped_database_reader(self):
        cursor = FakeCursor(offer_rows=[(self.term_id, 44, "renewal due")])
        offer = self.service(cursor).pending_offer()
        self.assertEqual(offer.term_id, self.term_id)
        self.assertEqual(offer.due_tick, 44)
        query = cursor.calls[0][0]
        self.assertIn("player_chief_renewal_offer", query)
        self.assertNotIn("JOIN sw_player.identity_binding", query)
        self.assertEqual(cursor.calls[0][1], (self.player_id,))

    def test_no_offer_returns_none(self):
        self.assertIsNone(self.service(FakeCursor()).pending_offer())

    def test_ambiguous_player_offers_fail_closed(self):
        cursor = FakeCursor(offer_rows=[(uuid4(), 44, "one"), (uuid4(), 44, "two")])
        with self.assertRaises(ChiefRenewalDecisionError):
            self.service(cursor).pending_offer()

    def test_accept_uses_player_scoped_command_writer(self):
        cursor = FakeCursor(event_id=101)
        self.assertEqual(self.service(cursor).respond("accept"), 101)
        query, params = cursor.calls[0]
        self.assertIn("respond_to_player_chief_renewal", query)
        self.assertEqual(params, (self.player_id, "accept"))

    def test_reject_uses_player_scoped_command_writer(self):
        cursor = FakeCursor(event_id=102)
        self.assertEqual(self.service(cursor).respond("reject"), 102)
        self.assertEqual(cursor.calls[0][1], (self.player_id, "reject"))

    def test_no_bound_player_is_not_allowed_to_decide(self):
        cursor = FakeCursor(fail="no active authenticated personnel binding")
        with self.assertRaisesRegex(ChiefRenewalDecisionError, "not the incumbent Chief"):
            self.service(cursor).respond("accept")

    def test_missing_offer_is_not_allowed_to_decide(self):
        cursor = FakeCursor(fail="no current Chief renewal offer is available")
        with self.assertRaisesRegex(ChiefRenewalDecisionError, "no Chief renewal offer"):
            self.service(cursor).respond("accept")

    def test_invalid_decision_does_not_write(self):
        cursor = FakeCursor()
        with self.assertRaises(ValueError):
            self.service(cursor).respond("maybe")
        self.assertEqual(cursor.calls, [])

    def test_database_failure_keeps_offer_available_for_retry(self):
        cursor = FakeCursor(fail="database unavailable")
        with self.assertRaisesRegex(ChiefRenewalDecisionError, "remains available for retry"):
            self.service(cursor).respond("accept")


if __name__ == "__main__":
    unittest.main()
