import unittest

from runtime.bp28_court_store import BP28CourtStoreError, PostgresBP28CourtStore
from runtime.bp28_courts_outcomes import (
    issue_order, list_hearing, receive_filing, record_hearing, record_verdict,
)
from runtime.bp38_record_store import InMemoryRecordStore


def proceeding(proceeding_id="COURT-1", order_ref="ORDER-1"):
    record = receive_filing(
        proceeding_id=proceeding_id, court_ref="COURT-1",
        legal_filing_ref=f"FILING-{proceeding_id}", legal_status="FILED",
        charge_ref=f"CHARGE-{proceeding_id}", case_ref="CASE-1",
        person_ref="PERSON-1", actor_ref="npc-director:court-clerk",
        tick=1, event_id=f"{proceeding_id}:received",
        reason="BP27 filed referral received",
    )
    record = list_hearing(
        record, hearing_ref=f"HEARING-{proceeding_id}",
        actor_ref="npc-director:court-clerk", tick=2,
        event_id=f"{proceeding_id}:listed", reason="Hearing listed",
    )
    record = record_hearing(
        record, outcome="HELD", actor_ref="npc-director:judge", tick=3,
        event_id=f"{proceeding_id}:heard", reason="Hearing held",
    )
    record = record_verdict(
        record, verdict="NOT_GUILTY", judicial_decision_ref=f"JUDGMENT-{proceeding_id}",
        actor_ref="npc-director:judge", tick=4,
        event_id=f"{proceeding_id}:verdict", reason="Verdict recorded",
    )
    return issue_order(
        record, order_ref=order_ref, order_type="RELEASE",
        actor_ref="npc-director:judge", tick=5,
        event_id=f"{proceeding_id}:order", reason="Court ordered release",
    )


class BP28CourtStoreTests(unittest.TestCase):
    def setUp(self):
        self.records = InMemoryRecordStore()
        self.store = PostgresBP28CourtStore(
            self.records, actor_ref="npc-director:main",
        )

    def test_persists_and_resolves_issued_court_order(self):
        court = proceeding()
        self.store.save(court)

        loaded = self.store.get("COURT-1")
        self.assertEqual(loaded, court)
        self.assertEqual(self.store.resolve_order("ORDER-1"), court)
        self.assertEqual(self.store.resolve_order("NO-ORDER"), None)

    def test_proceeding_progression_preserves_event_history_and_order_lookup(self):
        court = proceeding()
        self.store.save(court)
        progressed = issue_order(
            court, order_ref="ORDER-2", order_type="BAIL",
            actor_ref="npc-director:judge", tick=6,
            event_id="COURT-1:second-order", reason="Second court order recorded",
        )
        self.store.save(progressed)

        loaded = self.store.get("COURT-1")
        self.assertEqual(loaded, progressed)
        self.assertEqual(
            [event.kind for event in loaded.events],
            ["FILING_RECEIVED", "HEARING_LISTED", "HEARING_HELD",
             "VERDICT_NOT_GUILTY", "COURT_ORDER_RELEASE", "HEARING_ADJOURNED"],
        )
        self.assertEqual(self.store.resolve_order("ORDER-1"), progressed)

    def test_duplicate_order_reference_across_proceedings_fails_closed(self):
        self.store.save(proceeding("COURT-1", "ORDER-DUP"))
        self.store.save(proceeding("COURT-2", "ORDER-DUP"))
        with self.assertRaises(BP28CourtStoreError):
            self.store.resolve_order("ORDER-DUP")


if __name__ == "__main__":
    unittest.main()
