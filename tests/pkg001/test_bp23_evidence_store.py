import unittest

from runtime.bp23_evidence_management import (
    register_exhibit, accept_initial_custody, record_recovery_context,
    record_digital_acquisition, record_exhibit_access, record_disclosure,
    record_court_production, set_retention, record_exception,
    resolve_exception, correct_exhibit,
)
from runtime.bp23_evidence_store import (
    BP23StoreError, PostgresBP23EvidenceStore, validate_bp23_checkpoint_records,
)
from runtime.bp38_record_store import InMemoryRecordStore


class _FakeCursor:
    def __init__(self, rows):
        self.rows = list(rows)
        self.statements = []

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def execute(self, sql, params):
        self.statements.append((sql, params))

    def fetchone(self):
        return self.rows.pop(0)


class _FakeConnection:
    def __init__(self, rows):
        self.cursor_value = _FakeCursor(rows)
        self.closed = False

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def cursor(self):
        return self.cursor_value

    def close(self):
        self.closed = True


class BP23EvidenceStoreTests(unittest.TestCase):
    def setUp(self):
        self.records = InMemoryRecordStore()
        self.store = PostgresBP23EvidenceStore(self.records)
        self.actor = "player:bp23-store-test"

    def exhibit(self):
        item = register_exhibit(
            exhibit_id="EX-STORE-1", description="Metal fragment",
            category="PHYSICAL", source_refs=("bp22:recovery-1",),
            scene_refs=("scene:SC-1",), case_refs=("case:CASE-1",),
            actor_ref="player", tick=1, event_id="EX-STORE-1:registered",
        )
        item = accept_initial_custody(
            item, custodian_ref="person:OFFICER-1",
            location_ref="bp04:store-1", actor_ref="npc-director:handler",
            tick=2, event_id="EX-STORE-1:custody",
        )
        item = record_recovery_context(
            item, recovery_id="REC-1", source_ref="bp22:recovery-1",
            scene_ref="scene:SC-1", location_ref="bp04:location-1",
            method="Visual recovery", collector_ref="person:OFFICER-1",
            tick=3, condition="Intact", limitation="No forensic assessment",
            actor_ref="player", package_ref="bp23:package-1",
        )
        item = record_digital_acquisition(
            item, acquisition_id="DIG-1", source_ref="bp22:recovery-1",
            original_sha256="a" * 64, acquired_sha256="b" * 64,
            acquired_by="person:OFFICER-1", tick=4,
            format_ref="application/pdf", byte_length=512,
            limitation="Hash values recorded; binary omitted", actor_ref="player",
        )
        item = record_exhibit_access(
            item, access_id="ACCESS-1", action="VIEW",
            authority_ref="bp27:authority-1", purpose="Initial inspection",
            condition_before="Intact", condition_after="Intact",
            limitation="Visual only", actor_ref="player", tick=5,
        )
        item = record_disclosure(
            item, disclosure_id="DISC-1", recipient_ref="bp27:recipient-1",
            authority_ref="bp27:authority-1", fields=("description",),
            tick=6, actor_ref="player", purpose="Disclosure",
            source_version_ref="BP23-SHA256:" + "c" * 64,
        )
        item = record_court_production(
            item, production_id="PROD-1", court_ref="bp28:court-1",
            authority_ref="bp28:order-1", fields=("description",),
            tick=7, actor_ref="player", purpose="Court production",
            source_version_ref="BP23-SHA256:" + "c" * 64,
        )
        item = set_retention(
            item, schedule_ref="bp27:schedule-1", review_tick=20,
            hold_refs=("bp27:hold-1",), authority_ref="bp27:authority-1",
            decision_ref="bp27:decision-1", actor_ref="player", tick=8,
            reason="Active hold",
        )
        item = record_exception(
            item, exception_id="EXC-1", kind="DAMAGE",
            description="Package corner dented", source_ref="bp22:recovery-1",
            actor_ref="player", tick=9, limitation="Extent unknown",
        )
        item = resolve_exception(
            item, exception_id="EXC-1", resolution_ref="bp27:review-1",
            actor_ref="npc-director:supervisor", tick=10,
            reason="Damage documented and contained", event_id="EXC-1:resolved",
        )
        return correct_exhibit(
            item, correction_id="COR-1", field_name="description",
            corrected_value="Metal fragment (corrected label)",
            source_ref="bp22:recovery-1", actor_ref="player", tick=11,
            reason="Original label was inaccurate",
        )

    def test_round_trip_restores_all_bp23_owned_nested_records(self):
        item = self.exhibit()
        self.store.save_exhibit(item, actor_ref=self.actor)
        restored = self.store.get_exhibit(item.exhibit_id, actor_ref=self.actor)
        self.assertEqual(restored, item)
        self.assertEqual(restored.recovery_contexts[0].collector_ref, "person:OFFICER-1")
        self.assertEqual(restored.digital_acquisitions[0].original_sha256, "a" * 64)
        self.assertEqual(restored.digital_acquisitions[0].integrity_status, "HASH_MISMATCH_REQUIRES_REVIEW")
        self.assertEqual(restored.disclosures[0].fields, ("description",))
        self.assertEqual(restored.court_productions[0].court_ref, "bp28:court-1")
        self.assertEqual(restored.exceptions[0].status, "RESOLVED")
        self.assertEqual(restored.corrections[0].previous_value, "Metal fragment")

    def test_updates_append_bp38_versions_and_list_returns_current_exhibits(self):
        item = self.exhibit()
        self.store.save_exhibit(item, actor_ref=self.actor)
        original = self.records.find_by_reference(
            self.store._reference(item.exhibit_id), actor_ref=self.actor
        )[0]
        corrected = correct_exhibit(
            item, correction_id="COR-2", field_name="category",
            corrected_value="TRACE", source_ref="bp22:recovery-1",
            actor_ref="player", tick=12, reason="Category corrected",
        )
        self.store.save_exhibit(corrected, actor_ref=self.actor)
        history = self.records.get_history(original.record_id)
        self.assertEqual(len(history), 2)
        self.assertEqual(history[0].payload()["category"], "PHYSICAL")
        self.assertEqual(history[1].payload()["category"], "TRACE")
        self.assertEqual(self.store.list_exhibits(actor_ref=self.actor), (corrected,))

    def test_identical_save_is_idempotent_and_duplicate_identity_is_rejected(self):
        item = self.exhibit()
        self.store.save_exhibit(item, actor_ref=self.actor)
        self.store.save_exhibit(item, actor_ref=self.actor)
        self.assertEqual(len(self.records._records), 1)
        self.assertEqual(len(self.records._events), 1)
        with self.assertRaises(BP23StoreError):
            self.store.save_exhibit({"exhibit_id": "bad"}, actor_ref=self.actor)

    def test_checkpoint_owner_validator_matches_digest_events_and_version_chain(self):
        conn = _FakeConnection([
            (1, "bp23-digest"),
            (1, "bp23-digest", 0, 0, 0, 0),
        ])
        report = validate_bp23_checkpoint_records(
            lambda: conn, {"checkpoint_id": "checkpoint-bp23-1"}
        )
        self.assertEqual(report["status"], "pass")
        self.assertTrue(report["checkpoint_digest_matches"])
        self.assertEqual(report["records_with_incomplete_bp23_payload"], 0)
        self.assertTrue(conn.closed)
        self.assertEqual(
            conn.cursor_value.statements[0][1],
            ("checkpoint-bp23-1", "evidence", "exhibit.record"),
        )

    def test_checkpoint_owner_validator_fails_closed_on_digest_or_history_drift(self):
        conn = _FakeConnection([
            (1, "captured"),
            (1, "different", 0, 1, 0, 1),
        ])
        report = validate_bp23_checkpoint_records(
            lambda: conn, {"checkpoint_id": "checkpoint-bp23-2"}
        )
        self.assertEqual(report["status"], "fail")
        self.assertFalse(report["checkpoint_digest_matches"])
        self.assertEqual(report["records_with_non_single_event_history"], 1)
        self.assertEqual(report["records_with_incomplete_bp23_payload"], 1)


if __name__ == "__main__":
    unittest.main()
