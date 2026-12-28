import unittest
from runtime.bp26_custody_detention import (
    CustodyError, receive_handover, record_welfare_check, record_contact,
    release_person, begin_transfer, resolve_transfer,
    prepare_custody_output, BP26AccessError, record_corrections_admission,
)


def held():
    return receive_handover(custody_id="CU1", case_ref="CASE1", arrest_ref="AR1",
        person_ref="PERSON1", facility_ref="FAC1", cell_ref="CELL1",
        receiving_npc_ref="npc-director:detention-officer-1",
        arrest_status="COMPLETED", actor_ref="npc-director:booking-officer",
        tick=1, event_id="E1")


class BP26CustodyTests(unittest.TestCase):
    def test_custody_view_requires_bp42_record_source_and_field_grants(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActor, GameActorKind, GameGrant,
            InMemoryGameAccessAudit,
        )
        record = held()
        actor = GameActor("player:primary", GameActorKind.PLAYER)
        grants = [
            GameGrant(GameActorKind.PLAYER, "read", "custody:CU1", "custody_review"),
            GameGrant(GameActorKind.PLAYER, "custody.read_field",
                      "custody:CU1/field/status", "custody_review"),
        ]
        for source in ("CASE1", "AR1", "PERSON1", "FAC1", "CELL1",
                       "npc-director:detention-officer-1"):
            grants.append(GameGrant(
                GameActorKind.PLAYER, "read", f"source:{source}",
                "custody_review:source",
            ))
        policy = GameAccessPolicy(tuple(grants), InMemoryGameAccessAudit(),
                                  "bp26-output-test")
        visible = prepare_custody_output(
            policy, actor=actor, record=record, action="read",
            purpose="custody_review", fields=("status", "person_ref"),
        )
        self.assertEqual(visible, {"status": "HELD"})
        with self.assertRaises(BP26AccessError):
            prepare_custody_output(
                policy, actor=actor, record=record, action="export",
                purpose="custody_review", fields=("status",),
            )

    def test_intake_requires_completed_arrest(self):
        with self.assertRaises(CustodyError):
            receive_handover(custody_id="CU1", case_ref="C1", arrest_ref="A1",
                person_ref="P1", facility_ref="F1", cell_ref="CELL1",
                receiving_npc_ref="npc-director:officer",
                arrest_status="AUTHORISED", actor_ref="player", tick=1, event_id="E1")

    def test_intake_requires_npc_custodian(self):
        with self.assertRaises(CustodyError):
            receive_handover(custody_id="CU1", case_ref="C1", arrest_ref="A1",
                person_ref="P1", facility_ref="F1", cell_ref="CELL1",
                receiving_npc_ref="player", arrest_status="COMPLETED",
                actor_ref="player", tick=1, event_id="E1")

    def test_handover_creates_simple_held_record(self):
        r = held()
        self.assertEqual(r.status, "HELD")
        self.assertEqual(r.receiving_npc_ref, "npc-director:detention-officer-1")
        self.assertEqual(r.events[0].kind, "CUSTODY_RECEIVED")

    def test_welfare_check_is_logged_not_medical_record(self):
        r = record_welfare_check(held(), check_id="W1", status="COMPLETED",
            actor_ref="npc-director:officer", tick=2, event_id="E2", note="Routine check completed")
        self.assertEqual(r.checks[0].status, "COMPLETED")
        self.assertEqual(r.status, "HELD")

    def test_declined_check_is_preserved(self):
        r = record_welfare_check(held(), check_id="W1", status="DECLINED",
            actor_ref="npc-director:officer", tick=2, event_id="E2", note="NPC declined")
        self.assertEqual(r.checks[0].status, "DECLINED")

    def test_contact_is_reference_only_and_unique(self):
        r = record_contact(held(), contact_ref="CONTACT-REF-1",
            actor_ref="npc-director:officer", tick=2, event_id="E2", outcome="allowed")
        self.assertEqual(r.contact_refs, ("CONTACT-REF-1",))
        with self.assertRaises(CustodyError):
            record_contact(r, contact_ref="CONTACT-REF-1",
                actor_ref="npc-director:officer", tick=3, event_id="E3", outcome="repeat")

    def test_release_requires_authority_and_held_status(self):
        r = release_person(held(), authority_ref="RELEASE-RULE-1",
            actor_ref="npc-director:supervisor", tick=2, event_id="E2", reason="Release approved")
        self.assertEqual(r.status, "RELEASED")
        with self.assertRaises(CustodyError):
            release_person(r, authority_ref="RULE-1", actor_ref="player",
                tick=3, event_id="E3", reason="Duplicate release")

    def test_corrections_transfer_requires_matching_bp29_admission(self):
        from runtime.bp29_corrections import receive_sentence, admit_custodial_sentence
        execution = receive_sentence(
            execution_id="EXEC-CU1", person_ref="PERSON1",
            proceeding_ref="COURT-P1", court_sentence_ref="SENTENCE-1",
            court_verdict="GUILTY", sentence_type="CUSTODIAL",
            institution_ref="CORR-FAC-1",
            actor_ref="npc-director:corrections-officer", tick=2,
            event_id="CORR-E1", reason="Sentence received",
        )
        execution = admit_custodial_sentence(
            execution, admission_ref="ADMISSION-1",
            receiving_acknowledged=True,
            actor_ref="npc-director:corrections-officer", tick=3,
            event_id="CORR-E2", reason="Receiving institution accepted",
        )
        transferred = record_corrections_admission(
            held(), execution, actor_ref="npc-director:detention-supervisor",
            tick=4, event_id="CU-CORR-1",
        )
        self.assertEqual(transferred.status, "TRANSFERRED")
        self.assertEqual(transferred.external_destination_ref, "CORR-FAC-1")
        self.assertEqual(transferred.events[-1].kind, "CORRECTIONS_ADMISSION_ACCEPTED")
        self.assertEqual(transferred.control_records[-1]["kind"], "CORRECTIONS_ADMISSION")

    def test_corrections_transfer_rejects_wrong_person_or_unaccepted_sentence(self):
        from runtime.bp29_corrections import receive_sentence
        execution = receive_sentence(
            execution_id="EXEC-CU2", person_ref="PERSON-OTHER",
            proceeding_ref="COURT-P2", court_sentence_ref="SENTENCE-2",
            court_verdict="GUILTY", sentence_type="CUSTODIAL",
            institution_ref="CORR-FAC-2",
            actor_ref="npc-director:corrections-officer", tick=2,
            event_id="CORR-E3", reason="Sentence received",
        )
        with self.assertRaisesRegex(CustodyError, "different person"):
            record_corrections_admission(
                held(), execution, actor_ref="npc-director:detention-supervisor",
                tick=3, event_id="CU-CORR-2",
            )

    def test_transfer_only_completes_on_receiving_acknowledgement(self):
        r = begin_transfer(held(), destination_ref="FAC2", authority_ref="TRANSFER-RULE",
            actor_ref="npc-director:supervisor", tick=2, event_id="E2", reason="Move")
        self.assertEqual(r.status, "TRANSFER_PENDING")
        r = resolve_transfer(r, accepted=True, receiving_facility_ref="FAC2",
            receiving_cell_ref="CELL9", authority_ref="TRANSFER-RULE",
            actor_ref="npc-director:receiving-officer", tick=3, event_id="E3",
            reason="Received")
        self.assertEqual((r.status, r.facility_ref, r.cell_ref), ("TRANSFERRED", "FAC2", "CELL9"))

    def test_rejected_transfer_returns_to_held(self):
        r = begin_transfer(held(), destination_ref="FAC2", authority_ref="RULE",
            actor_ref="npc-director:supervisor", tick=2, event_id="E2", reason="Move")
        r = resolve_transfer(r, accepted=False, receiving_facility_ref=None,
            receiving_cell_ref=None, authority_ref="RULE",
            actor_ref="npc-director:receiving-officer", tick=3, event_id="E3",
            reason="Not accepted")
        self.assertEqual(r.status, "HELD")
        self.assertEqual(r.facility_ref, "FAC1")

    def test_monotonic_ticks_and_unique_events(self):
        r = held()
        with self.assertRaises(CustodyError):
            record_welfare_check(r, check_id="W1", status="COMPLETED",
                actor_ref="player", tick=0, event_id="E2", note="Earlier")
        with self.assertRaises(CustodyError):
            record_welfare_check(r, check_id="W1", status="COMPLETED",
                actor_ref="player", tick=2, event_id="E1", note="Duplicate event")


if __name__ == "__main__":
    unittest.main()
