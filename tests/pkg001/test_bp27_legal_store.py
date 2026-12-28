import unittest

from runtime.bp27_legal_processes import (
    create_referral, submit_referral, decide_referral,
    add_disclosure_reference, file_with_court,
)
from runtime.bp27_legal_store import BP27LegalStoreError, PostgresBP27LegalStore
from runtime.bp38_record_store import InMemoryRecordStore


def referral():
    return create_referral(
        referral_id="LR-STORE-1", case_ref="CASE-1", person_ref="PERSON-1",
        offence_ref="OFFENCE-1", source_refs=("BP15:CASE-SOURCE:V1",),
        actor_ref="player", tick=1, event_id="LR-STORE-1:created",
        reason="Refer for NPC legal review",
    )


class BP27LegalStoreTests(unittest.TestCase):
    def setUp(self):
        self.records = InMemoryRecordStore()
        self.store = PostgresBP27LegalStore(self.records)
        self.actor = "player:player-1"

    def test_referral_decision_disclosure_and_exact_filing_survive_reload(self):
        record = referral()
        self.store.save(record, actor_ref=self.actor)
        record = submit_referral(
            record, actor_ref="player", tick=2,
            event_id="LR-STORE-1:submitted", reason="Submit for review",
        )
        self.store.save(record, actor_ref=self.actor)
        record = decide_referral(
            record, decision="CHARGE", decision_ref="DEC-1",
            charge_ref="CHG-1", actor_ref="npc-director:legal-officer",
            tick=3, event_id="LR-STORE-1:decision",
            reason="NPC legal officer authorises charge",
        )
        self.store.save(record, actor_ref=self.actor)
        record = add_disclosure_reference(
            record, source_ref="BP24:REPORT-1:V2",
            actor_ref="npc-director:disclosure-clerk", tick=4,
            event_id="LR-STORE-1:disclosure", reason="Exact report version disclosed",
        )
        self.store.save(record, actor_ref=self.actor)
        record = file_with_court(
            record, court_ref="BP28:COURT-1", filing_ref="FILING-1",
            actor_ref="npc-director:prosecutor", tick=5,
            event_id="LR-STORE-1:filed", reason="File authorised charge",
        )
        self.store.save(record, actor_ref=self.actor)

        reloaded = self.store.get("LR-STORE-1", actor_ref=self.actor)
        self.assertEqual(reloaded, record)
        self.assertEqual(reloaded.filing_ref, "FILING-1")
        self.assertEqual(reloaded.status, "FILED")
        self.assertEqual(reloaded.charge_ref, "CHG-1")
        self.assertEqual(reloaded.disclosure_refs, ("BP24:REPORT-1:V2",))
        self.assertEqual(len(reloaded.events), 5)
        self.assertEqual(self.store.list(actor_ref=self.actor), (record,))
        stored = self.records.find_by_reference(
            "bp27:legal-referral:LR-STORE-1", actor_ref=self.actor,
        )
        self.assertEqual(len(stored), 1)
        self.assertEqual(stored[0].version, 5)
        self.assertIn("bp27:legal-filing:FILING-1", stored[0].references)

    def test_conflicting_referral_identity_is_rejected(self):
        record = referral()
        self.store.save(record, actor_ref=self.actor)
        other = create_referral(
            referral_id="LR-STORE-1", case_ref="CASE-OTHER",
            person_ref="PERSON-OTHER", offence_ref="OFFENCE-OTHER",
            source_refs=("BP15:SOURCE:2",), actor_ref="player",
            tick=2, event_id="OTHER:created", reason="Conflicting referral",
        )
        with self.assertRaises(BP27LegalStoreError):
            self.store.save(other, actor_ref=self.actor)


if __name__ == "__main__":
    unittest.main()
