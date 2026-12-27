import unittest
from dataclasses import FrozenInstanceError
from runtime.bp23_evidence_management import (
    EvidenceError, register_exhibit, accept_initial_custody, dispatch_transfer,
    resolve_transfer, record_condition, set_package_and_seal,
    submit_for_forensics, return_from_forensics, quarantine_exhibit,
    make_source_version_reader, prepare_exhibit_output, BP23AccessError,
    record_recovery_context, record_digital_acquisition, record_exhibit_access,
    record_disclosure, record_court_production, set_retention, dispose_exhibit,
    record_exception, resolve_exception, correct_exhibit,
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
            lab_ref="bp24:lab-1", authority_ref="BP27:AUTH-1", actor_ref="player", tick=3,
            event_id="e3", purpose="Specialist examination")
        self.assertEqual(e.state, "IN_FORENSICS")
        e = return_from_forensics(e, lab_ref="bp24:lab-1",
            custodian_ref="officer-2", location_ref="store-2",
            report_ref="BP24:REPORT-1", actor_ref="npc-director:lab", tick=4, event_id="e4",
            reason="Examination complete; item returned")
        self.assertEqual(e.current_location_ref, "store-2")
        self.assertEqual(e.state, "STORED")
        self.assertEqual(e.forensic_links[0].report_ref, "BP24:REPORT-1")
        self.assertEqual(e.forensic_links[0].status, "RETURNED")
        self.assertIn("BP24:REPORT-1", e.forensic_refs)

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


    def test_recovery_context_and_digital_acquisition_are_source_pinned(self):
        e = record_recovery_context(
            self.exhibit(), recovery_id="REC-1", source_ref="bp22:recovery-1",
            scene_ref="scene-1", location_ref="location-1", method="Photograph and bag",
            collector_ref="person:1", tick=2, condition="Intact",
            limitation="No laboratory assessment", actor_ref="player",
            package_ref="package:1",
        )
        self.assertEqual(e.recovery_contexts[0].scene_ref, "scene-1")
        e = record_digital_acquisition(
            e, acquisition_id="DIG-1", source_ref="bp22:recovery-1",
            original_sha256="a" * 64, acquired_sha256="a" * 64,
            acquired_by="person:1", tick=3, format_ref="application/pdf",
            byte_length=1024, limitation="Hash values supplied by acquiring operator",
            actor_ref="player",
        )
        self.assertEqual(e.digital_acquisitions[0].algorithm, "SHA-256")
        self.assertEqual(
            e.digital_acquisitions[0].integrity_status,
            "HASHES_MATCH_RECORDED_CONTENT_NOT_STORED_OR_VERIFIED",
        )
        with self.assertRaises(EvidenceError):
            record_digital_acquisition(
                e, acquisition_id="DIG-BAD", source_ref="bp22:recovery-1",
                original_sha256="bad", acquired_sha256="a" * 64,
                acquired_by="person:1", tick=4, format_ref="application/pdf",
                byte_length=1, limitation="invalid", actor_ref="player",
            )

    def test_opening_seal_records_prior_packaging_and_access(self):
        e = set_package_and_seal(
            self.held(), package_ref="package:1", seal_ref="seal:1",
            actor_ref="player", tick=3, event_id="package-1", purpose="Secure storage",
        )
        e = record_exhibit_access(
            e, access_id="ACCESS-1", action="OPEN", authority_ref="BP27:AUTH-1",
            purpose="Authorised examination", condition_before="Sealed",
            condition_after="Opened; contents intact", limitation="Visual examination only",
            actor_ref="player", tick=4,
        )
        self.assertIsNone(e.seal_ref)
        self.assertEqual(e.packaging_history[0].seal_ref, "seal:1")
        self.assertEqual(e.packaging_history[-1].action, "OPENED")
        self.assertEqual(e.access_log[0].authority_ref, "BP27:AUTH-1")

    def test_disclosure_court_production_and_retention_holds(self):
        e = self.exhibit()
        e = record_disclosure(
            e, disclosure_id="DISC-1", recipient_ref="recipient:prosecutor",
            authority_ref="BP27:AUTH-1", fields=("description", "category"),
            tick=2, actor_ref="player", purpose="Authorised disclosure",
            source_version_ref="BP23-SHA256:" + "b" * 64,
        )
        e = record_court_production(
            e, production_id="COURT-1", court_ref="BP28:COURT-1",
            authority_ref="BP28:ORDER-1", fields=("description",),
            tick=3, actor_ref="player", purpose="Court production",
            source_version_ref="BP23-SHA256:" + "b" * 64,
        )
        e = set_retention(
            e, schedule_ref="BP27:RETENTION-1", review_tick=4,
            hold_refs=("BP27:HOLD-1",), authority_ref="BP27:AUTH-1",
            decision_ref="BP27:DECISION-1", actor_ref="player", tick=4,
            reason="Active disclosure hold",
        )
        with self.assertRaises(EvidenceError):
            dispose_exhibit(
                e, authority_ref="BP27:AUTH-1", decision_ref="BP27:DECISION-1",
                actor_ref="player", tick=5, event_id="dispose-blocked",
                reason="Attempted disposal while held",
            )
        e = set_retention(
            e, schedule_ref="BP27:RETENTION-1", review_tick=6,
            hold_refs=(), authority_ref="BP27:AUTH-2",
            decision_ref="BP28:DECISION-2", actor_ref="player", tick=5,
            reason="Hold released; review period reached",
        )
        e = dispose_exhibit(
            e, authority_ref="BP27:AUTH-2", decision_ref="BP28:DECISION-2",
            actor_ref="player", tick=6, event_id="dispose-approved",
            reason="Approved disposal; record history retained",
        )
        self.assertEqual(len(e.disclosures), 1)
        self.assertEqual(len(e.court_productions), 1)
        self.assertEqual(len(e.retention_history), 3)
        self.assertEqual([x.status for x in e.retention_history], ["ON_HOLD", "REVIEW_PENDING", "DISPOSED"])
        self.assertEqual(e.retention.status, "DISPOSED")
        self.assertEqual(e.state, "DISPOSED")


    def test_open_exception_or_pending_forensic_work_blocks_disposal(self):
        e = set_retention(
            self.exhibit(), schedule_ref="BP27:SCHEDULE-1", review_tick=5,
            hold_refs=(), authority_ref="BP27:AUTH-1",
            decision_ref="BP27:DECISION-1", actor_ref="player", tick=2,
            reason="Retention period complete",
        )
        e = submit_for_forensics(
            e, submission_ref="BP23:SUB-1", lab_ref="BP24:LAB-1",
            authority_ref="BP27:AUTH-1", actor_ref="player", tick=3, event_id="forensic-pending",
            purpose="Pending analysis",
        )
        with self.assertRaises(EvidenceError):
            dispose_exhibit(
                e, authority_ref="BP27:AUTH-1", decision_ref="BP27:DECISION-1",
                actor_ref="player", tick=5, event_id="dispose-pending",
                reason="Must wait for lab return",
            )

    def test_exception_resolution_and_correction_preserve_prior_values(self):
        e = record_exception(
            self.exhibit(), exception_id="EXC-1", kind="MISLABEL",
            description="Container label conflicts with recovery note",
            source_ref="bp22:recovery-1", actor_ref="player", tick=2,
            limitation="Label not independently verified",
        )
        e = resolve_exception(
            e, exception_id="EXC-1", resolution_ref="BP27:REVIEW-1",
            actor_ref="npc-director:supervisor", tick=3,
            reason="Label reconciled to source record", event_id="EXC-1:resolved",
        )
        e = correct_exhibit(
            e, correction_id="COR-1", field_name="description",
            corrected_value="Metal fragment, corrected label",
            source_ref="bp22:recovery-1", actor_ref="player", tick=4,
            reason="Original label was inaccurate",
        )
        self.assertEqual(e.exceptions[0].status, "RESOLVED")
        self.assertEqual(e.corrections[0].previous_value, "Metal fragment")
        self.assertEqual(e.description, "Metal fragment, corrected label")
        self.assertEqual(e.corrections[0].reason, "Original label was inaccurate")

    def test_immutable_exhibit(self):
        e = self.exhibit()
        with self.assertRaises(FrozenInstanceError):
            e.state = "DISPOSED"


if __name__ == "__main__":
    unittest.main()
