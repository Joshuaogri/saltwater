import unittest
from types import SimpleNamespace
from uuid import uuid4

from runtime.bp11_text_records import PostgresTextRecords, TextRecordError


class Authorization:
    def __init__(self, allowed=True):
        self.allowed = allowed
        self.calls = []

    def decide(self, credential, **kwargs):
        self.calls.append((credential, kwargs))
        return SimpleNamespace(allowed=self.allowed, active_person_id=42)


class RecordsPort:
    def __init__(self):
        self.created = []
        self.corrections = []
        self.reads = []
        self.exports = []
        self.retention = []
        self.gaps = []

    def create_text_record(self, **payload):
        self.created.append(payload)
        return {"text_record_id": str(uuid4()), "version": 1}

    def record_text_capture_gap(self, **payload):
        self.gaps.append(payload)
        return {"gap_id": str(uuid4()), "gap_kind": payload["gap_kind"], "replayed": False}

    def correct_text_record(self, record_id, **payload):
        self.corrections.append((record_id, payload))
        return {"text_record_id": str(record_id), "version": 2}

    def read_text_record(self, record_id, **payload):
        self.reads.append((record_id, payload))
        return {"text_record_id": str(record_id), "source_ref": "contact:1", "speaker_ref": None, "content_text": "original source text", "access_class": "sensitive", "secret_internal": "must not leak"}

    def export_text_record(self, record_id, **payload):
        self.exports.append((record_id, payload))
        return {"text_record_id": str(record_id), "exported": True}

    def get_retention_status(self, record_id, **payload):
        self.retention.append((record_id, payload))
        return {"policy_owner": "BP38/BP39", "automatic_expiry": False}


class OperatorCapacity:
    def __init__(self, available=True):
        self.available = available
        self.calls = []

    def assert_action_available(self, actor_ref, **payload):
        self.calls.append((actor_ref, payload))
        return self.available

    def assert_console_available(self, console_ref, **payload):
        self.calls.append((console_ref, {"console_ref": console_ref, **payload}))
        return self.available

    def assert_operator_can_sign_off(self, actor_ref, **payload):
        self.calls.append((actor_ref, {"sign_off": True, **payload}))
        return True


class BP11TextRecordsTests(unittest.TestCase):
    def setUp(self):
        self.auth = Authorization()
        self.port = RecordsPort()
        self.capacity = OperatorCapacity()
        self.service = PostgresTextRecords(
            self.auth, uuid4(), self.port, operator_capacity=self.capacity
        )

    def create(self, **overrides):
        values = {
            "source_ref": "contact:1",
            "source_type": "public_contact",
            "text_kind": "caller_supplied_text",
            "content_text": "Please send help",
            "actor_ref": "officer-person:42",
            "effective_tick": 10,
            "idempotency_key": "text:1",
            "speaker_claim": "caller",
            "speaker_confidence": "claimed",
        }
        values.update(overrides)
        return self.service.create("token", **values)

    def test_operator_capacity_blocks_text_record_creation(self):
        self.capacity.available = False
        with self.assertRaises(PermissionError):
            self.create()
        self.assertEqual(self.port.created, [])

    def test_creates_text_only_record(self):
        self.create()
        payload = self.port.created[0]
        self.assertEqual(payload["content_mode"], "text_only")
        self.assertIsNone(payload["audio_payload"])

    def test_source_and_speaker_claim_are_separate(self):
        self.create(speaker_ref=None, speaker_claim="caller says they are Alex")
        payload = self.port.created[0]
        self.assertIsNone(payload["speaker_ref"])
        self.assertEqual(payload["speaker_claim"], "caller says they are Alex")
        self.assertEqual(payload["speaker_confidence"], "claimed")

    def test_exact_quote_is_supported_as_distinct_kind(self):
        self.create(text_kind="exact_quote")
        self.assertEqual(self.port.created[0]["text_kind"], "exact_quote")

    def test_operator_summary_is_not_labelled_as_exact_quote(self):
        self.create(text_kind="operator_summary")
        self.assertNotEqual(self.port.created[0]["text_kind"], "exact_quote")

    def test_unknown_text_kind_rejected(self):
        with self.assertRaises(TextRecordError):
            self.create(text_kind="telephone_audio")

    def test_unknown_speaker_confidence_rejected(self):
        with self.assertRaises(TextRecordError):
            self.create(speaker_confidence="certain_identity")

    def test_invalid_tick_rejected(self):
        with self.assertRaises(TextRecordError):
            self.create(effective_tick=True)

    def test_invalid_idempotency_key_rejected(self):
        with self.assertRaises(TextRecordError):
            self.create(idempotency_key="invalid key")

    def test_unauthorised_creation_does_not_persist(self):
        self.auth.allowed = False
        with self.assertRaises(PermissionError):
            self.create()
        self.assertEqual(self.port.created, [])

    def test_capture_gap_is_recorded_without_inventing_missing_text(self):
        result = self.service.record_capture_gap(
            "token", source_ref="contact:source:77", source_type="public_contact",
            gap_kind="missing_interval", start_tick=7, end_tick=9,
            actor_ref="officer-person:42",
            reason="Text capture unavailable for the stated interval",
            effective_tick=10, idempotency_key="text-gap:1",
        )
        self.assertEqual(result["gap_kind"], "missing_interval")
        self.assertEqual(self.port.gaps[0]["start_tick"], 7)
        self.assertEqual(self.port.gaps[0]["end_tick"], 9)
        self.assertEqual(self.port.gaps[0]["actor_ref"], "officer-person:42")
        self.assertEqual(self.port.gaps[0]["effective_tick"], 10)
        self.assertEqual(self.auth.calls[-1][1]["action"], "bp11.text_record.gap.record")
        self.assertFalse(any("content_text" in item for item in self.port.gaps))

    def test_missing_interval_requires_end_tick(self):
        with self.assertRaises(TextRecordError):
            self.service.record_capture_gap(
                "token", source_ref="contact:source:78", source_type="public_contact",
                gap_kind="missing_interval", start_tick=7, end_tick=None,
                actor_ref="officer-person:42", reason="Missing interval",
                effective_tick=10, idempotency_key="text-gap:missing-end",
            )
        self.assertEqual(self.port.gaps, [])

    def test_capture_gap_cannot_extend_into_future(self):
        with self.assertRaises(TextRecordError):
            self.service.record_capture_gap(
                "token", source_ref="contact:source:79", source_type="public_contact",
                gap_kind="capture_failed", start_tick=11, end_tick=None,
                actor_ref="officer-person:42", reason="Future gap is invalid",
                effective_tick=10, idempotency_key="text-gap:future",
            )
        self.assertEqual(self.port.gaps, [])

    def test_correction_preserves_prior_version(self):
        record_id = uuid4()
        self.service.correct(
            "token", record_id, corrected_text="Corrected words",
            editor_ref="officer-person:42", reason="source comparison",
            effective_tick=11, idempotency_key="text-correction:1",
        )
        self.assertTrue(self.port.corrections[0][1]["preserve_prior_version"])

    def test_correction_requires_reason(self):
        with self.assertRaises(TextRecordError):
            self.service.correct(
                "token", uuid4(), corrected_text="Changed text",
                editor_ref="officer-person:42", reason=" ",
                effective_tick=11, idempotency_key="text-correction:2",
            )

    def test_read_requires_authorised_canonical_text(self):
        record_id = uuid4()
        result = self.service.read("token", record_id, effective_tick=13, idempotency_key="text-read:1")
        self.assertEqual(result["content_text"], "original source text")
        self.assertEqual(self.port.reads[0][0], record_id)
        self.assertEqual(self.port.reads[0][1]["actor_ref"], "officer-person:42")

    def test_read_rechecks_source_access_after_record_read(self):
        class SourceDeniedAuthorization(Authorization):
            def decide(self, credential, **kwargs):
                self.calls.append((credential, kwargs))
                denied = kwargs.get("resource") == "source:contact:1"
                return SimpleNamespace(allowed=not denied, active_person_id=42)
        auth = SourceDeniedAuthorization()
        port = RecordsPort()
        service = PostgresTextRecords(auth, uuid4(), port, operator_capacity=OperatorCapacity())
        with self.assertRaises(PermissionError):
            service.read("token", uuid4(), effective_tick=13, idempotency_key="text-read:source-denied")
        self.assertEqual(len(port.reads), 1)
        self.assertTrue(any(call[1]["resource"] == "source:contact:1" for call in auth.calls))

    def test_read_denied_does_not_query_port(self):
        self.auth.allowed = False
        with self.assertRaises(PermissionError):
            self.service.read("token", uuid4(), effective_tick=13, idempotency_key="text-read:2")
        self.assertEqual(self.port.reads, [])

    def test_export_requires_purpose_and_recipient(self):
        record_id = uuid4()
        self.service.export(
            "token", record_id, purpose="authorised case referral",
            recipient_ref="case:5", export_format="json",
            effective_tick=12, idempotency_key="text-export:1",
        )
        self.assertEqual(self.port.exports[0][1]["recipient_ref"], "case:5")

    def test_export_checks_canonical_source_before_invoking_exporter(self):
        class SourceDeniedAuthorization(Authorization):
            def decide(self, credential, **kwargs):
                self.calls.append((credential, kwargs))
                denied = kwargs.get("resource") == "source:contact:1"
                return SimpleNamespace(allowed=not denied, active_person_id=42)
        auth = SourceDeniedAuthorization()
        port = RecordsPort()
        service = PostgresTextRecords(auth, uuid4(), port, operator_capacity=OperatorCapacity())
        with self.assertRaises(PermissionError):
            service.export(
                "token", uuid4(), purpose="authorised case referral",
                recipient_ref="case:5", export_format="json",
                effective_tick=12, idempotency_key="text-export:source-denied",
            )
        self.assertEqual(len(port.reads), 1)
        self.assertEqual(port.exports, [])

    def test_unsupported_export_format_rejected(self):
        with self.assertRaises(TextRecordError):
            self.service.export(
                "token", uuid4(), purpose="case referral",
                recipient_ref="case:5", export_format="audio",
                effective_tick=12, idempotency_key="text-export:2",
            )

    def test_sensitive_text_is_redacted_without_field_permission(self):
        class MetadataOnlyAuthorization(Authorization):
            def decide(self, credential, **kwargs):
                self.calls.append((credential, kwargs))
                return SimpleNamespace(
                    allowed=kwargs.get("action") != "bp11.text_record.read_sensitive",
                    active_person_id=42,
                )
        auth = MetadataOnlyAuthorization()
        service = PostgresTextRecords(
            auth, uuid4(), RecordsPort(), operator_capacity=OperatorCapacity()
        )

        result = service.read(
            "token", uuid4(), effective_tick=13, idempotency_key="text-read:sensitive"
        )

        self.assertNotIn("content_text", result)
        self.assertNotIn("secret_internal", result)
        self.assertIn("text_record_id", result)
        self.assertTrue(any(
            call[1]["action"] == "bp11.text_record.read_sensitive"
            for call in auth.calls
        ))

    def test_retention_is_delegated_without_automatic_deletion(self):
        result = self.service.retention_status("token", uuid4(), effective_tick=14, idempotency_key="text-retention:1")
        self.assertFalse(result["automatic_expiry"])
        self.assertEqual(result["policy_owner"], "BP38/BP39")


    def test_creation_actor_must_match_authenticated_officer(self):
        with self.assertRaises(TextRecordError):
            self.create(actor_ref="officer-person:99")

    def test_correction_editor_must_match_authenticated_officer(self):
        with self.assertRaises(TextRecordError):
            self.service.correct(
                "token", uuid4(), corrected_text="Corrected",
                editor_ref="officer-person:99", reason="correction",
                effective_tick=15, idempotency_key="text-correction:99",
            )


if __name__ == "__main__":
    unittest.main()
