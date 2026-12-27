import unittest

from runtime.bp26_custody_detention import (
    receive_handover, record_welfare_check, record_contact,
    begin_transfer, resolve_transfer, release_person,
)
from runtime.bp26_custody_store import PostgresBP26CustodyStore, BP26StoreError
from runtime.bp38_record_store import InMemoryRecordStore


def held(custody_id="CU-STORE"):
    return receive_handover(
        custody_id=custody_id, case_ref="CASE-1", arrest_ref="AR-1",
        person_ref="PERSON-1", facility_ref="FAC-1", cell_ref="CELL-1",
        receiving_npc_ref="npc-director:detention-officer",
        arrest_status="COMPLETED", actor_ref="npc-director:booking-officer",
        tick=1, event_id=f"{custody_id}:received",
    )


class BP26CanonicalStoreTests(unittest.TestCase):
    def setUp(self):
        self.records = InMemoryRecordStore()
        self.store = PostgresBP26CustodyStore(self.records)
        self.actor = "player:bp26-test"

    def test_round_trip_and_append_only_progression(self):
        record = held()
        self.store.save(record, actor_ref=self.actor)
        restored = self.store.get(record.custody_id, actor_ref=self.actor)
        self.assertEqual(restored, record)
        updated = record_welfare_check(
            restored, check_id="WC-1", status="COMPLETED",
            actor_ref="npc-director:detention-officer", tick=2,
            event_id="CU-STORE:check:2", note="Routine check completed",
        )
        updated = record_contact(
            updated, contact_ref="CONTACT-1",
            actor_ref="npc-director:detention-officer", tick=3,
            event_id="CU-STORE:contact:3", outcome="ALLOWED",
        )
        self.store.save(updated, actor_ref=self.actor)
        restarted = PostgresBP26CustodyStore(self.records)
        self.assertEqual(restarted.get("CU-STORE", actor_ref=self.actor), updated)
        self.assertEqual(restarted.list(actor_ref=self.actor), (updated,))

    def test_transfer_and_release_lifecycle_round_trip(self):
        record = self.store.save(held("CU-MOVE"), actor_ref=self.actor)
        record = begin_transfer(
            record, destination_ref="FAC-2", authority_ref="AUTH-TRANSFER",
            actor_ref="npc-director:supervisor", tick=2,
            event_id="CU-MOVE:transfer", reason="Transfer requested",
        )
        self.store.save(record, actor_ref=self.actor)
        record = resolve_transfer(
            self.store.get("CU-MOVE", actor_ref=self.actor), accepted=True,
            receiving_facility_ref="FAC-2", receiving_cell_ref="CELL-2",
            authority_ref="AUTH-TRANSFER", actor_ref="npc-director:receiving-officer",
            tick=3, event_id="CU-MOVE:accepted", reason="Receiving NPC accepted",
        )
        self.store.save(record, actor_ref=self.actor)
        self.assertEqual(self.store.get("CU-MOVE", actor_ref=self.actor), record)

        other = self.store.save(held("CU-RELEASE"), actor_ref=self.actor)
        released = release_person(
            other, authority_ref="AUTH-RELEASE",
            actor_ref="npc-director:supervisor", tick=2,
            event_id="CU-RELEASE:released", reason="Release authorised",
        )
        self.store.save(released, actor_ref=self.actor)
        self.assertEqual(self.store.get("CU-RELEASE", actor_ref=self.actor).status, "RELEASED")

    def test_missing_and_wrong_type(self):
        self.assertIsNone(self.store.get("MISSING", actor_ref=self.actor))
        with self.assertRaises(BP26StoreError):
            self.store.save(object(), actor_ref=self.actor)


if __name__ == "__main__":
    unittest.main()
