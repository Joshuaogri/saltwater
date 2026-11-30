"""Player-bound BP05 Chief renewal offer and decision tests."""
import unittest
from uuid import uuid4

from runtime.bp05_chief_renewal_decision import (
    ChiefRenewalDecisionError, PostgresPlayerChiefRenewalService,
)


class FakeCursor:
    def __init__(self, offer_rows=None, actor_row=None, event_id=88, fail=False):
        self.offer_rows = list(offer_rows or [])
        self.actor_row, self.event_id, self.fail = actor_row, event_id, fail
        self.calls, self.last = [], None

    def __enter__(self): return self
    def __exit__(self, *_): return False
    def execute(self, query, params=None):
        self.calls.append((query, params))
        if "JOIN sw_police.chief_term_event e" in query:
            self.last = self.offer_rows
        elif "SELECT binding.principal_id::text" in query:
            self.last = self.actor_row
        elif "record_chief_term_event" in query:
            if self.fail: raise RuntimeError("database unavailable")
            self.last = (self.event_id,)
        else:
            raise AssertionError("unexpected SQL")
    def fetchall(self): return self.last
    def fetchone(self): return self.last


class FakeConnection:
    def __init__(self, cursor): self.cursor_instance, self.closed = cursor, False
    def __enter__(self): return self
    def __exit__(self, *_): return False
    def cursor(self): return self.cursor_instance
    def close(self): self.closed = True


class PlayerChiefRenewalTests(unittest.TestCase):
    def setUp(self):
        self.player_id, self.term_id, self.principal_id = uuid4(), uuid4(), uuid4()

    def service(self, cursors):
        return PostgresPlayerChiefRenewalService(
            lambda: FakeConnection(cursors.pop(0)), str(self.player_id)
        )

    def test_player_sees_only_offer_bound_to_their_character(self):
        cursor = FakeCursor(offer_rows=[(self.term_id, 44, "renewal due")])
        offer = self.service([cursor]).pending_offer()
        self.assertEqual(offer.term_id, self.term_id)
        self.assertEqual(offer.due_tick, 44)
        self.assertTrue(cursor.closed)
        query = cursor.calls[0][0]
        self.assertIn("binding.player_id=%s", query)
        self.assertIn("principal.status='active'", query)
        self.assertIn("runtime.world_tick=e.effective_tick", query)

    def test_no_offer_returns_none(self):
        self.assertIsNone(self.service([FakeCursor()]).pending_offer())

    def test_ambiguous_player_offers_fail_closed(self):
        cursor = FakeCursor(offer_rows=[(uuid4(), 44, "one"), (uuid4(), 44, "two")])
        with self.assertRaises(ChiefRenewalDecisionError):
            self.service([cursor]).pending_offer()

    def test_accept_uses_bound_principal_and_canonical_event(self):
        read = FakeCursor(offer_rows=[(self.term_id, 44, "renewal due")])
        write = FakeCursor(actor_row=(str(self.principal_id),), event_id=101)
        self.assertEqual(self.service([read, write]).respond("accept"), 101)
        params = next(p for q, p in write.calls if "record_chief_term_event" in q)
        self.assertEqual(params[0], self.term_id)
        self.assertEqual(params[1], "renewal_accepted")
        self.assertEqual(params[2], str(self.principal_id))
        self.assertEqual(params[3], params[5])

    def test_reject_records_rejection_without_inventing_successor(self):
        read = FakeCursor(offer_rows=[(self.term_id, 44, "renewal due")])
        write = FakeCursor(actor_row=(str(self.principal_id),), event_id=102)
        self.assertEqual(self.service([read, write]).respond("reject"), 102)
        params = next(p for q, p in write.calls if "record_chief_term_event" in q)
        self.assertEqual(params[1], "renewal_rejected")
        self.assertIn("rejected", params[4])

    def test_missing_offer_and_invalid_decision_do_not_write(self):
        with self.assertRaises(ChiefRenewalDecisionError):
            self.service([FakeCursor()]).respond("accept")
        with self.assertRaises(ValueError):
            self.service([]).respond("maybe")

    def test_database_failure_keeps_offer_available_for_retry(self):
        read = FakeCursor(offer_rows=[(self.term_id, 44, "renewal due")])
        write = FakeCursor(actor_row=(str(self.principal_id),), fail=True)
        with self.assertRaisesRegex(ChiefRenewalDecisionError, "remains available for retry"):
            self.service([read, write]).respond("accept")


if __name__ == "__main__":
    unittest.main()
