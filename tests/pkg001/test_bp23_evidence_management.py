import unittest
from dataclasses import FrozenInstanceError
from runtime.bp23_evidence_management import (
    EvidenceError, register_exhibit, accept_initial_custody, dispatch_transfer,
    resolve_transfer, record_condition, set_package_and_seal,
    submit_for_forensics, return_from_forensics, quarantine_exhibit,
    make_source_version_reader, prepare_exhibit_output, BP23AccessError
)


class BP23EvidenceTests(unittest.TestCase):
    def exhibit(self):
        return register_exhibit(exhibit_id="EX-001", description="Metal fragment",
            category="PHYSICAL", source_refs=("bp22:recovery-1",),
            scene_refs=("scene-1",), case_refs=("case-1",),
            actor_ref="player", tick=1, event_id="e1")

    def held(self):
        return accept_initial_custody(self.exhibit(), custodian_ref="officer-1",
            location_ref="store-1", actor_ref="npc-director:handler",
            tick=2, event_id="e2")

    def test_registration_links_sources_without_copying(self):
        e = self.exhibit()
        self.assertEqual(e.source_refs, ("bp22:recovery-1",))
        self.assertEqual(e.scene_refs, ("scene-1",))
        self.assertEqual(e.case_refs, ("case-1",))

    def test_bp23_source_version_reader_fingerprints_owned_exhibit_record(self):
        exhibit = self.exhibit()
        lookup = lambda exhibit_id: exhibit if exhibit_id == exhibit.exhibit_id else None
        reader = make_source_version_reader(lookup)
        first = reader("BP23:EXHIBIT-EX-001")
        self.assertTrue(first.startswith("BP23-SHA256:"))
        self.assertEqual(first, reader("BP23:EXHIBIT-EX-001"))
        self.assertIsNone(reader("BP23:EXHIBIT-MISSING"))
        self.assertIsNone(reader("BP22:EXHIBIT-EX-001"))
        updated = accept_initial_custody(exhibit, custodian_ref="officer-1",
            location_ref="store-1", actor_ref="npc-director:handler",
            tick=2, event_id="e2")
        updated_reader = make_source_version_reader(
            lambda exhibit_id: updated if exhibit_id == updated.exhibit_id else None)
        self.assertNotEqual(first, updated_reader("BP23:EXHIBIT-EX-001"))

    def test_provisional_intake_requires_explicit_gap(self):
        with self.assertRaises(EvidenceError):
            register_exhibit(exhibit_id="x", description="Unknown item",
                category="OTHER", source_refs=("source:x",), actor_ref="player",
                tick=0, event_id="e", provisional=True)
        e = register_exhibit(exhibit_id="x", description="Unknown item",
            category="OTHER", source_refs=("source:x",), actor_ref="player",
            tick=0, event_id="e", provisional=True, unresolved_gaps=("Finder unknown",))
        self.assertEqual(e.state, "PROVISIONAL")

    def test_initial_custody_is_explicit(self):
        e = self.held()
        self.assertEqual(e.current_custodian_ref, "officer-1")
        self.assertEqual(e.current_location_ref, "store-1")

    def test_transfer_requires_receiver_acknowledgement(self):
        e = dispatch_transfer(self.held(), transfer_id="T1", from_ref="officer-1",
            to_ref="lab-1", actor_ref="player", tick=3, event_id="e3", purpose="Examination")
        self.assertEqual(e.current_custodian_ref, "officer-1")
        with self.assertRaises(EvidenceError):
            dispatch_transfer(e, transfer_id="T2", from_ref="officer-1",
                to_ref="other", actor_ref="player", tick=4, event_id="e4", purpose="Move")
        e = resolve_transfer(e, transfer_id="T1", accepted=True,
            actor_ref="npc-director:lab", tick=4, event_id="e4",
            receiving_location_ref="lab-store", reason="Received and checked")
        self.assertEqual(e.current_custodian_ref, "lab-1")

    def test_rejected_transfer_does_not_change_custodian(self):
        e = dispatch_transfer(self.held(), transfer_id="T1", from_ref="officer-1",
            to_ref="lab-1", actor_ref="player", tick=3, event_id="e3", purpose="Move")
        e = resolve_transfer(e, transfer_id="T1", accepted=False,
            actor_ref="npc-director:lab", tick=4, event_id="e4", reason="Manifest mismatch")
        self.assertEqual(e.current_custodian_ref, "officer-1")

    def test_condition_and_packaging_are_additive(self):
        e = record_condition(self.held(), condition_id="C1",
            description="Packaging intact", assessor_ref="officer-1", tick=3,
            event_id="e3", limitation="Visual check only", actor_ref="player")
        e = set_package_and_seal(e, package_ref="P1", seal_ref="S1",
            actor_ref="player", tick=4, event_id="e4", purpose="Secure storage")
        self.assertEqual(e.conditions[0].limitation, "Visual check only")
        self.assertEqual(e.seal_ref, "S1")

    def test_forensic_submission_and_return_are_separate(self):
        e = submit_for_forensics(self.held(), submission_ref="BP24-S1",
            lab_ref="bp24:lab-1", actor_ref="player", tick=3,
            event_id="e3", purpose="Specialist examination")
        self.assertEqual(e.state, "IN_FORENSICS")
        e = return_from_forensics(e, lab_ref="bp24:lab-1",
            custodian_ref="officer-2", location_ref="store-2",
            actor_ref="npc-director:lab", tick=4, event_id="e4",
            reason="Examination complete; item returned")
        self.assertEqual(e.current_location_ref, "store-2")
        self.assertEqual(e.state, "STORED")

    def test_quarantine_preserves_history(self):
        e = quarantine_exhibit(self.held(), actor_ref="player", tick=3,
            event_id="e3", reason="Seal discrepancy requires review")
        self.assertEqual(e.state, "QUARANTINED")
        self.assertEqual(len(e.custody), 3)

    def test_invalid_actor_and_duplicate_event_rejected(self):
        with self.assertRaises(PermissionError):
            register_exhibit(exhibit_id="x", description="x", category="x",
                source_refs=("s",), actor_ref="unauthorised", tick=0, event_id="e")
        with self.assertRaises(EvidenceError):
            record_condition(self.held(), condition_id="C1",
                description="x", assessor_ref="x", tick=2, event_id="e2",
                limitation="x", actor_ref="player")

    def test_evidence_output_requires_record_source_and_field_grants(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActorKind, GameGrant, InMemoryGameAccessAudit,
        )
        exhibit = self.exhibit()
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read", "exhibit:EX-001", "evidence_view"),
            GameGrant(GameActorKind.PLAYER, "read", "source:bp22:recovery-1",
                      "evidence_view:source"),
            GameGrant(GameActorKind.PLAYER, "read", "source:scene-1", "evidence_view:source"),
            GameGrant(GameActorKind.PLAYER, "read", "source:case-1", "evidence_view:source"),
            GameGrant(GameActorKind.PLAYER, "read_field",
                      "exhibit:EX-001/field/description", "evidence_view"),
        ), InMemoryGameAccessAudit(), "bp23-output-test")
        visible = prepare_exhibit_output(
            policy, actor_ref="player", exhibit=exhibit, action="read",
            purpose="evidence_view", fields=("description",),
        )
        self.assertEqual(visible, {"description": "Metal fragment"})
        with self.assertRaises(BP23AccessError):
            prepare_exhibit_output(
                policy, actor_ref="player", exhibit=exhibit, action="export",
                purpose="evidence_view", fields=("description",),
            )

    def test_evidence_output_denies_source_or_field_without_individual_grant(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActorKind, GameGrant, InMemoryGameAccessAudit,
        )
        exhibit = self.exhibit()
        record_only = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read", "exhibit:EX-001", "evidence_view"),
        ), InMemoryGameAccessAudit(), "bp23-source-denial")
        with self.assertRaises(BP23AccessError):
            prepare_exhibit_output(
                record_only, actor_ref="player", exhibit=exhibit, action="read",
                purpose="evidence_view", fields=("description",),
            )

        no_field = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read", "exhibit:EX-001", "evidence_view"),
            GameGrant(GameActorKind.PLAYER, "read", "source:bp22:recovery-1",
                      "evidence_view:source"),
            GameGrant(GameActorKind.PLAYER, "read", "source:scene-1", "evidence_view:source"),
            GameGrant(GameActorKind.PLAYER, "read", "source:case-1", "evidence_view:source"),
        ), InMemoryGameAccessAudit(), "bp23-field-denial")
        self.assertEqual(
            prepare_exhibit_output(
                no_field, actor_ref="player", exhibit=exhibit, action="read",
                purpose="evidence_view", fields=("description",),
            ),
            {},
        )

    def test_immutable_exhibit(self):
        e = self.exhibit()
        with self.assertRaises(FrozenInstanceError):
            e.state = "DISPOSED"


if __name__ == "__main__":
    unittest.main()
