import unittest
from types import SimpleNamespace
from uuid import uuid4

from runtime.bp11_contact_intake import (
    CONTACT_CHANNELS,
    ContactIntakeError,
    PostgresContactIntake,
)


class Authorization:
    def __init__(self, allowed=True):
        self.allowed = allowed
        self.calls = []
        self.denied_actions = set()

    def decide(self, credential, **kwargs):
        self.calls.append((credential, kwargs))
        return SimpleNamespace(allowed=self.allowed and kwargs.get("action") not in self.denied_actions, active_person_id=42)


class ContactPort:
    def __init__(self):
        self.created = []
        self.transitions = []
        self.corrections = []
        self.reads = []
        self.queue_reads = []
        self.callback_attempts = []
        self.business_links = []
        self.person_links = []
        self.test_dispositions = []

    def read_contact(self, contact_id, **payload):
        self.reads.append((contact_id, payload))
        return {"contact_id": contact_id, "channel_code": "emergency_telephone",
                "caller_claim": "sensitive caller claim", "body_text": "private text",
                "current_state": "received"}

    def list_contact_queue(self, **payload):
        self.queue_reads.append(payload)
        return [{"contact_id": uuid4(), "channel_code": "emergency_telephone",
                 "caller_claim": "sensitive caller claim", "current_state": "queued"}]

    def record_callback_attempt(self, contact_id, **payload):
        self.callback_attempts.append((contact_id, payload))
        return {"callback_attempt_id": 9, "outcome": payload["outcome"], "replayed": False}

    def link_business_caller(self, contact_id, **payload):
        self.business_links.append((contact_id, payload))
        return {"contact_id": contact_id, "business_id": payload["business_id"], "replayed": False}

    def link_person_caller(self, contact_id, **payload):
        self.person_links.append((contact_id, payload))
        return {"contact_id": contact_id, "person_id": payload["person_id"], "replayed": False}

    def record_test_traffic_disposition(self, contact_id, **payload):
        self.test_dispositions.append((contact_id, payload))
        return {"contact_id": contact_id, "disposition_code": "confirmed_test_traffic", "replayed": False}

    def create_contact(self, **payload):
        self.created.append(payload)
        return {"contact_id": str(uuid4()), "state": "received"}

    def transition_contact(self, contact_id, **command):
        self.transitions.append((contact_id, command))
        return {"contact_id": str(contact_id), "state": command["event_type"]}

    def correct_contact_location(self, contact_id, **command):
        self.corrections.append((contact_id, command))
        return {"contact_id": str(contact_id), "versioned": True}


class ChannelReadiness:
    def __init__(self, available=True):
        self.available = available
        self.calls = []
        self.recipient_available = True
        self.recipient_calls = []
        self.fallback_available = True
        self.fallback_calls = []

    def assert_channel_ready(self, channel_ref, *, actor_ref, effective_tick):
        self.calls.append((channel_ref, actor_ref, effective_tick))
        return self.available

    def assert_recipient_configured(self, recipient_ref, *, actor_ref, effective_tick):
        self.recipient_calls.append((recipient_ref, actor_ref, effective_tick))
        return self.recipient_available

    def assert_fallback_console_mapping_ready(
        self, primary_console_ref, fallback_console_ref, *, actor_ref, effective_tick
    ):
        self.fallback_calls.append((
            primary_console_ref, fallback_console_ref, actor_ref, effective_tick
        ))
        return self.fallback_available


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


class BP11ContactIntakeTests(unittest.TestCase):
    def setUp(self):
        self.authorization = Authorization()
        self.port = ContactPort()
        self.capacity = OperatorCapacity()
        self.channel_readiness = ChannelReadiness()
        self.service = PostgresContactIntake(
            self.authorization, uuid4(), self.port,
            operator_capacity=self.capacity, channel_readiness=self.channel_readiness,
        )

    def receive(self, **overrides):
        values = {
            "channel": "emergency_telephone",
            "source_ref": "gateway:contact:1",
            "received_tick": 12,
            "idempotency_key": "contact:1",
            "actor_ref": "officer-person:42",
            "caller_claim": "Caller says they heard shouting",
            "anonymous": True,
            "raw_location": "near the east entrance",
            "location_confidence": "approximate",
            "body_text": "Please send help",
        }
        values.update(overrides)
        return self.service.receive("operator-token", **values)

    def test_channel_catalogue_is_closed_and_explicit(self):
        self.assertIn("emergency_telephone", CONTACT_CHANNELS)
        with self.assertRaises(ContactIntakeError):
            self.receive(channel="unconfigured_social_media")

    def test_bp09_channel_owner_readiness_is_checked_before_contact_creation(self):
        self.receive(channel="emergency_telephone", received_tick=27)
        self.assertEqual(
            self.channel_readiness.calls,
            [("emergency_telephone", "officer-person:42", 27)],
        )

    def test_unavailable_bp09_public_channel_blocks_contact_creation(self):
        self.channel_readiness.available = False
        with self.assertRaises(ContactIntakeError):
            self.receive()
        self.assertEqual(self.port.created, [])

    def test_misclassified_test_traffic_can_be_corrected_without_erasing_contact(self):
        contact_id = uuid4()
        result = self.service.record_test_traffic_disposition(
            "operator-token", contact_id, source_ref="review:traffic:1",
            reason="Supervisor confirmed this was a scheduled test call",
            effective_tick=12, idempotency_key="test-traffic:1",
        )
        self.assertEqual(result["disposition_code"], "confirmed_test_traffic")
        self.assertEqual(self.port.test_dispositions[0][1]["actor_ref"], "officer-person:42")
        self.assertEqual(self.capacity.calls[-1][1]["action_code"], "contact.test_traffic.disposition")
        self.assertEqual(
            self.authorization.calls[-1][1]["action"],
            "bp11.contact.test_traffic.disposition",
        )

    def test_test_traffic_correction_is_denied_without_authorisation(self):
        self.authorization.denied_actions.add("bp11.contact.test_traffic.disposition")
        with self.assertRaises(PermissionError):
            self.service.record_test_traffic_disposition(
                "operator-token", uuid4(), source_ref="review:traffic:2",
                reason="Confirmed scheduled test", effective_tick=12,
                idempotency_key="test-traffic:denied",
            )
        self.assertEqual(self.port.test_dispositions, [])

    def test_materially_connected_person_links_existing_bp03_identity_without_creation(self):
        contact_id = uuid4()
        result = self.service.link_person_caller(
            "operator-token", contact_id, person_id=317,
            effective_tick=12, reason="Caller is materially connected to the incident",
            idempotency_key="person-caller:1",
        )
        self.assertEqual(result["person_id"], 317)
        self.assertEqual(self.port.person_links[0][1]["actor_ref"], "officer-person:42")
        self.assertEqual(self.port.person_links[0][1]["effective_tick"], 12)
        self.assertEqual(self.capacity.calls[-1][1]["action_code"], "contact.link_person_caller")
        self.assertEqual(self.authorization.calls[-1][1]["action"], "bp11.contact.link_person_caller")

    def test_person_caller_link_is_denied_without_authorisation(self):
        self.authorization.denied_actions.add("bp11.contact.link_person_caller")
        with self.assertRaises(PermissionError):
            self.service.link_person_caller(
                "operator-token", uuid4(), person_id=317, effective_tick=12,
                reason="Caller is materially connected",
                idempotency_key="person-caller:denied",
            )
        self.assertEqual(self.port.person_links, [])

    def test_person_caller_requires_existing_positive_id(self):
        for person_id in (0, -1, True, "317"):
            with self.subTest(person_id=person_id):
                with self.assertRaises(ContactIntakeError):
                    self.service.link_person_caller(
                        "operator-token", uuid4(), person_id=person_id,
                        effective_tick=12, reason="Caller is materially connected",
                        idempotency_key="person-caller:invalid",
                    )
        self.assertEqual(self.port.person_links, [])

    def test_business_caller_links_existing_bp04_reference_without_person_creation(self):
        contact_id = uuid4()
        result = self.service.link_business_caller(
            "operator-token", contact_id, business_id="SW-BIZ-0042",
            effective_tick=12, reason="Caller identifies as the registered business",
            idempotency_key="business-caller:1",
        )
        self.assertEqual(result["business_id"], "SW-BIZ-0042")
        self.assertEqual(self.port.business_links[0][1]["actor_ref"], "officer-person:42")
        self.assertEqual(self.port.business_links[0][1]["effective_tick"], 12)
        self.assertEqual(self.capacity.calls[-1][1]["action_code"], "contact.link_business_caller")
        self.assertEqual(self.authorization.calls[-1][1]["action"], "bp11.contact.link_business_caller")

    def test_business_caller_link_is_denied_without_authorisation(self):
        self.authorization.denied_actions.add("bp11.contact.link_business_caller")
        with self.assertRaises(PermissionError):
            self.service.link_business_caller(
                "operator-token", uuid4(), business_id="SW-BIZ-0042",
                effective_tick=12, reason="Caller identifies as business",
                idempotency_key="business-caller:denied",
            )
        self.assertEqual(self.port.business_links, [])

    def test_business_caller_requires_canonical_reference_and_reason(self):
        for business_id, reason in (("", "Caller identifies as business"),
                                    ("SW-BIZ-0042", " ")):
            with self.subTest(business_id=business_id, reason=reason):
                with self.assertRaises(ContactIntakeError):
                    self.service.link_business_caller(
                        "operator-token", uuid4(), business_id=business_id,
                        effective_tick=12, reason=reason,
                        idempotency_key="business-caller:invalid",
                    )
        self.assertEqual(self.port.business_links, [])

    def test_receipt_does_not_answer_or_dispatch(self):
        result = self.receive()
        self.assertEqual(result["state"], "received")
        self.assertEqual(self.port.created[0]["content_mode"], "text_only")
        self.assertEqual(self.port.transitions, [])

    def test_anonymous_contact_does_not_create_person_identity(self):
        self.receive(anonymous=True, caller_ref=None)
        payload = self.port.created[0]
        self.assertTrue(payload["anonymous"])
        self.assertIsNone(payload["caller_ref"])
        self.assertNotIn("create_person", payload)

    def test_anonymous_contact_cannot_claim_verified_caller_reference(self):
        with self.assertRaises(ContactIntakeError):
            self.receive(anonymous=True, caller_ref="person:44")

    def test_canonical_location_requires_canonical_reference(self):
        with self.assertRaises(ContactIntakeError):
            self.receive(location_confidence="canonical_exact")

    def test_canonical_location_reference_is_preserved(self):
        self.receive(
            location_confidence="canonical_exact",
            canonical_location_ref="bp02:address:77",
        )
        self.assertEqual(
            self.port.created[0]["canonical_location_ref"], "bp02:address:77"
        )

    def test_raw_location_is_not_replaced_by_canonical_reference(self):
        self.receive(
            location_confidence="canonical_exact",
            canonical_location_ref="bp02:address:77",
            raw_location="opposite the blue warehouse",
        )
        self.assertEqual(
            self.port.created[0]["raw_location"], "opposite the blue warehouse"
        )

    def test_text_payload_only_and_no_audio_claim(self):
        self.receive(body_text="caller supplied text")
        payload = self.port.created[0]
        self.assertEqual(payload["body_text"], "caller supplied text")
        self.assertEqual(payload["content_mode"], "text_only")
        self.assertFalse(any("audio" in key or "recording" in key for key in payload))

    def test_idempotency_fingerprint_changes_when_payload_changes(self):
        self.receive()
        first = self.port.created[0]["command_fingerprint"]
        self.receive(source_ref="gateway:contact:2", idempotency_key="contact:2")
        second = self.port.created[1]["command_fingerprint"]
        self.assertNotEqual(first, second)

    def test_invalid_tick_rejected(self):
        with self.assertRaises(ContactIntakeError):
            self.receive(received_tick=-1)

    def test_boolean_tick_rejected(self):
        with self.assertRaises(ContactIntakeError):
            self.receive(received_tick=True)

    def test_invalid_idempotency_key_rejected(self):
        with self.assertRaises(ContactIntakeError):
            self.receive(idempotency_key="contains spaces")

    def test_unauthorised_contact_is_not_persisted(self):
        self.authorization.allowed = False
        with self.assertRaises(PermissionError):
            self.receive()
        self.assertEqual(self.port.created, [])

    def test_queue_and_answer_are_separate_transitions(self):
        contact_id = uuid4()
        self.service.queue(
            "operator-token", contact_id, actor_ref="officer-person:42",
            effective_tick=13, reason="operator unavailable at receipt",
            idempotency_key="queue:1",
        )
        self.service.answer(
            "operator-token", contact_id, actor_ref="officer-person:42",
            console_ref="console:1", effective_tick=14,
            idempotency_key="answer:1",
        )
        self.assertEqual(self.port.transitions[0][1]["expected_state"], "received")
        self.assertEqual(self.port.transitions[1][1]["expected_state"], "queued")
        self.assertEqual(
            self.port.transitions[1][1]["attributes"]["console_ref"], "console:1"
        )

    def test_transfer_keeps_origin_responsibility_until_acknowledged(self):
        contact_id = uuid4()
        self.service.transfer(
            "operator-token", contact_id, actor_ref="officer-person:42",
            recipient_ref="officer-person:43", effective_tick=15,
            reason="language support", idempotency_key="transfer:1",
        )
        attrs = self.port.transitions[0][1]["attributes"]
        self.assertTrue(attrs["responsibility_retained_until_acknowledged"])
        self.assertEqual(
            self.port.transitions[0][1]["event_type"], "ContactTransferRequested"
        )

    def test_transfer_requires_bp09_registered_recipient(self):
        self.channel_readiness.recipient_available = False
        with self.assertRaises(ContactIntakeError):
            self.service.transfer(
                "operator-token", uuid4(), actor_ref="officer-person:42",
                recipient_ref="officer-person:43", effective_tick=15,
                reason="language support", idempotency_key="transfer:unconfigured",
            )
        self.assertEqual(self.port.transitions, [])
        self.assertEqual(
            self.channel_readiness.recipient_calls,
            [("officer-person:43", "officer-person:42", 15)],
        )

    def test_transfer_acknowledgement_requires_pending_state(self):
        self.service.acknowledge_transfer(
            "operator-token", uuid4(), actor_ref="officer-person:42",
            effective_tick=16, idempotency_key="transfer-ack:1",
        )
        self.assertEqual(
            self.port.transitions[0][1]["expected_state"], "transfer_pending"
        )

    def test_priority_is_configured_p1_to_p5(self):
        with self.assertRaises(ContactIntakeError):
            self.service.assess(
                "operator-token", uuid4(), actor_ref="officer-person:42", priority=0,
                category_code="unclassified", rationale="uncertain report",
                policy_version="triage-v1", effective_tick=17,
                idempotency_key="assessment:1",
            )

    def test_assessment_records_policy_and_is_provisional(self):
        self.service.assess(
            "operator-token", uuid4(), actor_ref="officer-person:42", priority=1,
            category_code="life_safety", rationale="immediate danger reported",
            policy_version="triage-v1", effective_tick=18,
            idempotency_key="assessment:2",
        )
        attrs = self.port.transitions[0][1]["attributes"]
        self.assertTrue(attrs["assessment_is_provisional"])
        self.assertEqual(attrs["policy_version"], "triage-v1")

    def test_location_correction_is_versioned_port_command(self):
        contact_id = uuid4()
        self.service.correct_location(
            "operator-token", contact_id, actor_ref="officer-person:42",
            raw_location="now at the north gate", confidence="supported_candidate",
            canonical_location_ref="bp02:access:4", reason="caller clarified",
            effective_tick=19, idempotency_key="location:2",
        )
        self.assertEqual(self.port.corrections[0][0], contact_id)
        self.assertEqual(
            self.port.corrections[0][1]["canonical_location_ref"],
            "bp02:access:4",
        )

    def test_location_correction_requires_reason(self):
        with self.assertRaises(ContactIntakeError):
            self.service.correct_location(
                "operator-token", uuid4(), actor_ref="officer-person:42",
                raw_location="north gate", confidence="approximate",
                canonical_location_ref=None, reason=" ", effective_tick=19,
                idempotency_key="location:3",
            )

    def test_contact_identity_must_be_uuid_for_lifecycle_commands(self):
        with self.assertRaises(ContactIntakeError):
            self.service.queue(
                "operator-token", "not-a-uuid", actor_ref="officer-person:42",
                effective_tick=20, reason="queue", idempotency_key="queue:2",
            )


    def test_actor_reference_must_match_authenticated_officer(self):
        with self.assertRaises(ContactIntakeError):
            self.receive(actor_ref="officer-person:99")

    def test_transition_actor_must_match_authenticated_officer(self):
        with self.assertRaises(ContactIntakeError):
            self.service.queue(
                "operator-token", uuid4(), actor_ref="officer-person:99",
                effective_tick=13, reason="queue",
                idempotency_key="queue:actor-mismatch",
            )
        self.assertEqual(self.port.transitions, [])


    def test_assessed_contact_can_be_transferred(self):
        self.service.transfer(
            "operator-token", uuid4(), actor_ref="officer-person:42",
            recipient_ref="officer-person:43", effective_tick=15,
            reason="specialist support", idempotency_key="transfer:assessed",
            expected_state="assessed",
        )
        self.assertEqual(
            self.port.transitions[0][1]["expected_state"], "assessed"
        )
        self.assertEqual(
            self.channel_readiness.recipient_calls[0][0], "officer-person:43"
        )


    def test_fallback_transfer_requires_exact_ready_bp09_console(self):
        contact_id = uuid4()
        self.service.transfer(
            "operator-token", contact_id, actor_ref="officer-person:42",
            recipient_ref="officer-person:2", effective_tick=22,
            reason="Primary console unavailable", idempotency_key="transfer:fallback:1",
            expected_state="assessed",
            fallback_primary_console_ref="console:primary",
            fallback_console_ref="console:alternate",
        )
        self.assertEqual(
            self.channel_readiness.fallback_calls[0],
            ("console:primary", "console:alternate", "officer-person:42", 22),
        )
        self.assertEqual(
            self.port.transitions[0][1]["attributes"]["fallback_console_ref"],
            "console:alternate",
        )
        self.assertTrue(
            self.port.transitions[0][1]["attributes"]["responsibility_retained_until_acknowledged"]
        )

    def test_fallback_transfer_fails_closed_when_exact_console_is_unavailable(self):
        self.channel_readiness.fallback_available = False
        with self.assertRaises(ContactIntakeError):
            self.service.transfer(
                "operator-token", uuid4(), actor_ref="officer-person:42",
                recipient_ref="officer-person:2", effective_tick=23,
                reason="Primary console unavailable", idempotency_key="transfer:fallback:2",
                fallback_primary_console_ref="console:primary",
                fallback_console_ref="console:alternate",
            )
        self.assertEqual(self.port.transitions, [])

    def test_contact_read_redacts_sensitive_fields(self):
        self.authorization.denied_actions.add("bp11.contact.read_sensitive_field")
        contact_id = uuid4()
        result = self.service.read_contact(
            "operator-token", contact_id, effective_tick=21,
            idempotency_key="contact-read:1",
        )
        self.assertEqual(result["channel_code"], "emergency_telephone")
        self.assertNotIn("caller_claim", result)
        self.assertNotIn("body_text", result)
        self.assertEqual(self.port.reads[0][1]["actor_ref"], "officer-person:42")

    def test_queue_read_is_bounded_and_redacted(self):
        self.authorization.denied_actions.add("bp11.contact.read_sensitive_field")
        result = self.service.list_queue(
            "operator-token", effective_tick=22,
            idempotency_key="queue-read:1", limit=10,
        )
        self.assertEqual(len(result), 1)
        self.assertEqual(result[0]["current_state"], "queued")
        self.assertNotIn("caller_claim", result[0])
        self.assertEqual(self.port.queue_reads[0]["limit"], 10)

    def test_contact_read_denial_prevents_database_read(self):
        self.authorization.allowed = False
        with self.assertRaises(PermissionError):
            self.service.read_contact(
                "operator-token", uuid4(), effective_tick=22,
                idempotency_key="contact-read:2",
            )
        self.assertEqual(self.port.reads, [])

    def test_queue_limit_is_bounded(self):
        with self.assertRaises(ContactIntakeError):
            self.service.list_queue(
                "operator-token", effective_tick=22,
                idempotency_key="queue-read:2", limit=101,
            )


    def test_callback_attempt_is_explicit_and_actor_bound(self):
        contact_id = uuid4()
        result = self.service.record_callback_attempt(
            "operator-token", contact_id, callback_ref="callback:1",
            outcome="no_answer", source_ref="telephone-gateway:1",
            reason="no answer on first attempt", effective_tick=23,
            idempotency_key="callback:attempt:1",
        )
        self.assertEqual(result["outcome"], "no_answer")
        self.assertEqual(self.port.callback_attempts[0][1]["actor_ref"], "officer-person:42")

    def test_callback_attempt_rejects_unknown_outcome(self):
        with self.assertRaises(ContactIntakeError):
            self.service.record_callback_attempt(
                "operator-token", uuid4(), callback_ref="callback:1",
                outcome="assumed_connected", source_ref="gateway:1",
                reason="invalid", effective_tick=23,
                idempotency_key="callback:attempt:2",
            )
        self.assertEqual(self.port.callback_attempts, [])


    def test_operator_capacity_blocks_contact_receipt_before_database_write(self):
        self.capacity.available = False
        with self.assertRaises(PermissionError):
            self.receive()
        self.assertEqual(self.port.created, [])

    def test_operator_capacity_blocks_contact_action_before_database_write(self):
        self.capacity.available = False
        with self.assertRaises(PermissionError):
            self.service.answer(
                "operator-token", uuid4(), actor_ref="officer-person:42",
                console_ref="console:1", effective_tick=24,
                idempotency_key="contact-answer:capacity",
            )
        self.assertEqual(self.port.transitions, [])


if __name__ == "__main__":
    unittest.main()
