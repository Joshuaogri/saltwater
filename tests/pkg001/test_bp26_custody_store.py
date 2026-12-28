import unittest

from runtime.bp26_custody_controls import HandoverDecision

from runtime.bp26_custody_detention import (
    receive_handover, record_welfare_check, record_contact, record_control,
    begin_transfer, resolve_transfer, release_person,
)
from runtime.bp26_custody_store import (
    PostgresBP26CustodyStore, BP26StoreError, validate_bp26_checkpoint_records,
)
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
        episode_rows = self.records.list_records(
            "custody", "custody.episode", actor_ref=self.actor,
        )
        self.assertEqual(len(episode_rows), 1)
        self.assertEqual(episode_rows[0].actor_ref, self.actor)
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

    def test_structured_controls_round_trip_through_bp38(self):
        from runtime.bp26_custody_detention import record_control
        record = self.store.save(held("CU-CONTROL-STORE"), actor_ref=self.actor)
        record = record_control(
            record, control_kind="SAFEGUARDING",
            payload={"event_ref":"RISK-1","kind":"OBSERVATION",
                     "actor_ref":"npc-director:custody-controller","tick":2,
                     "basis_ref":"basis-1","action_ref":"measure-1",
                     "review_due_tick":5},
            actor_ref="npc-director:custody-controller", tick=2,
            event_id="CU-CONTROL-STORE:control:2",
        )
        self.store.save(record, actor_ref=self.actor)
        restored = PostgresBP26CustodyStore(self.records).get(
            "CU-CONTROL-STORE", actor_ref=self.actor
        )
        self.assertEqual(restored, record)
        self.assertEqual(restored.control_records[0]["kind"], "SAFEGUARDING")
        self.assertEqual(restored.control_records[0]["reference"], "RISK-1")


    def test_bp39_restore_owner_gate_validates_custody_episode_and_clock(self):
        record = held("CU-BP39-RESTORE")
        record = record_control(
            record, control_kind="CLOCK",
            payload={"start_tick": 1},
            actor_ref="npc-director:booking-officer", tick=1,
            event_id="CU-BP39-RESTORE:clock-start",
        )
        self.store.save(record, actor_ref=self.actor)
        rejected_offer = HandoverDecision(
            offer_ref="OFFER-BP39-REJECT", arrest_ref="AR-BP39-REJECT",
            status="OFFERED", offered_tick=1,
        ).arrive(2).resolve(
            outcome="REJECTED", tick=2,
            officer_ref="npc-director:shift-custody-officer",
            reason="Receiver declined the offer",
        )
        self.store.save_handover_offer(
            rejected_offer, person_ref="PERSON-BP39-REJECT",
            facility_ref="FAC-1", cell_ref="CELL-1", actor_ref=self.actor,
        )
        report = {"gates": {"domain_record_manifest": {"status": "pass"}}}
        result = validate_bp26_checkpoint_records(
            self.records, report, actor_ref="npc-director:bp26-recovery-validator"
        )
        self.assertEqual(result["status"], "pass")
        self.assertEqual(result["custody_episode_count"], 1)
        self.assertEqual(result["handover_offer_count"], 1)
        self.assertEqual(result["control_snapshot_count"], 1)
        blocked = validate_bp26_checkpoint_records(
            self.records, {"gates": {"domain_record_manifest": {"status": "fail"}}},
            actor_ref="npc-director:bp26-recovery-validator",
        )
        self.assertEqual(blocked["status"], "fail")

    def test_rejected_and_redirected_handover_offers_are_durable_without_custody(self):
        rejected = HandoverDecision(
            offer_ref="OFFER-REJECT", arrest_ref="AR-REJECT",
            status="OFFERED", offered_tick=1,
        ).arrive(2).resolve(
            outcome="REJECTED", tick=3,
            officer_ref="npc-director:shift-custody-officer",
            reason="No available custody place",
        )
        payload = self.store.save_handover_offer(
            rejected, person_ref="PERSON-REJECT",
            facility_ref="FAC-1", cell_ref="CELL-1", actor_ref=self.actor,
        )
        self.assertEqual(payload["status"], "REJECTED")
        self.assertEqual(payload["decision_actor_ref"], "npc-director:shift-custody-officer")
        self.assertEqual(self.store.list(actor_ref=self.actor), ())
        rows = self.records.list_records(
            "custody", "custody.handover_offer", actor_ref=self.actor,
        )
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0].actor_ref, self.actor)
        self.assertEqual(rows[0].payload()["reason"], "No available custody place")

        # Retrying the same decision is idempotent; changing the final outcome is forbidden.
        self.store.save_handover_offer(
            rejected, person_ref="PERSON-REJECT",
            facility_ref="FAC-1", cell_ref="CELL-1", actor_ref=self.actor,
        )
        changed = HandoverDecision(
            offer_ref="OFFER-REJECT", arrest_ref="AR-REJECT",
            status="OFFERED", offered_tick=1,
        ).arrive(2).resolve(
            outcome="ACCEPTED", tick=3,
            officer_ref="npc-director:shift-custody-officer",
            reason="Conflicting second decision",
        )
        with self.assertRaises(BP26StoreError):
            self.store.save_handover_offer(
                changed, person_ref="PERSON-REJECT",
                facility_ref="FAC-1", cell_ref="CELL-1", actor_ref=self.actor,
            )

        redirected = HandoverDecision(
            offer_ref="OFFER-REDIRECT", arrest_ref="AR-REDIRECT",
            status="OFFERED", offered_tick=4,
        ).arrive(5).resolve(
            outcome="REDIRECTED", tick=6,
            officer_ref="npc-director:shift-custody-officer",
            reason="Alternative receiving facility selected",
            redirect_to_ref="FAC-2/CELL-2",
        )
        redirected_payload = self.store.save_handover_offer(
            redirected, person_ref="PERSON-REDIRECT",
            facility_ref="FAC-1", cell_ref="CELL-1", actor_ref=self.actor,
        )
        self.assertEqual(redirected_payload["redirect_to_ref"], "FAC-2/CELL-2")
        self.assertEqual(len(self.records.list_records(
            "custody", "custody.handover_offer", actor_ref=self.actor,
        )), 2)

    def test_missing_and_wrong_type(self):
        self.assertIsNone(self.store.get("MISSING", actor_ref=self.actor))
        with self.assertRaises(BP26StoreError):
            self.store.save(object(), actor_ref=self.actor)


if __name__ == "__main__":
    unittest.main()
