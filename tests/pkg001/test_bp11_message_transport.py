import unittest
from types import SimpleNamespace
from uuid import uuid4

from runtime.bp11_message_transport import (
    MessageTransportError,
    PostgresMessageTransport,
)


class Authorization:
    def __init__(self, allowed=True):
        self.allowed = allowed
        self.calls = []

    def decide(self, credential, **kwargs):
        self.calls.append((credential, kwargs))
        return SimpleNamespace(allowed=self.allowed, active_person_id=42)


class TransportPort:
    def __init__(self):
        self.sent = []
        self.deliveries = []
        self.acks = []
        self.relays = []
        self.requests = []
        self.request_transitions = []
        self.outages = []
        self.provisional_recoveries = []
        self.recoveries = []
        self.misdirections = []
        self.misdirection_corrections = []

    def send_message(self, **payload):
        self.sent.append(payload)
        return {"message_id": str(uuid4()), "delivery_state": "sent"}

    def record_message_delivery(self, message_id, **payload):
        self.deliveries.append((message_id, payload))
        return {"message_id": str(message_id), "delivery_state": payload["delivery_state"]}

    def acknowledge_message(self, message_id, **payload):
        self.acks.append((message_id, payload))
        return {"message_id": str(message_id), "state": "acknowledged"}

    def relay_message(self, message_id, **payload):
        self.relays.append((message_id, payload))
        return {"parent_message_id": str(message_id), "state": "sent"}

    def create_interagency_request(self, **payload):
        self.requests.append(payload)
        return {"request_id": str(uuid4()), "state": "requested", "eta": None}

    def transition_interagency_request(self, request_id, **payload):
        self.request_transitions.append((request_id, payload))
        return {"request_id": str(request_id), "event_type": payload["event_type"]}

    def record_outage(self, **payload):
        self.outages.append(payload)
        return {"outage_id": str(uuid4()), "state": "open"}

    def record_recovery_provisional(self, outage_id, **payload):
        self.provisional_recoveries.append((outage_id, payload))
        return {"outage_id": str(outage_id), "state": "open", "replayed": False}

    def recover_outage(self, outage_id, **payload):
        self.recoveries.append((outage_id, payload))
        return {"outage_id": str(outage_id), "state": "recovered"}

    def record_message_misdirection(self, message_id, **payload):
        self.misdirections.append((message_id, payload))
        return {
            "misdirection_id": uuid4(), "message_id": message_id,
            "disclosure_flagged": True, "replayed": False,
        }

    def record_message_misdirection_correction(self, misdirection_id, correction_message_id, **payload):
        self.misdirection_corrections.append((misdirection_id, correction_message_id, payload))
        return {
            "misdirection_id": misdirection_id,
            "correction_message_id": correction_message_id,
            "replayed": False,
        }


class ChannelReadiness:
    def __init__(self, ready=True):
        self.ready = ready
        self.channels = []
        self.recipients = []

    def assert_channel_ready(self, channel_ref, **payload):
        self.channels.append((channel_ref, payload))
        return self.ready

    def assert_recipient_configured(self, recipient_ref, **payload):
        self.recipients.append((recipient_ref, payload))
        return self.ready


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


class ServiceRegistry:
    def __init__(self, available=True):
        self.available = available
        self.services = []

    def assert_service_available(self, service_ref, **payload):
        self.services.append((service_ref, payload))
        return self.available


class BP11MessageTransportTests(unittest.TestCase):
    def setUp(self):
        self.auth = Authorization()
        self.port = TransportPort()
        self.channels = ChannelReadiness()
        self.services = ServiceRegistry()
        self.capacity = OperatorCapacity()
        self.service = PostgresMessageTransport(
            self.auth, uuid4(), self.port,
            channel_readiness=self.channels, service_registry=self.services,
            operator_capacity=self.capacity,
        )

    def test_send_records_text_and_only_claims_sent(self):
        result = self.service.send(
            "token", channel_ref="radio:patrol", sender_ref="unit:1",
            recipient_refs=["dispatch:1"], body_text="Arrived at scene",
            priority=2, access_class="operational", effective_tick=30,
            idempotency_key="message:1",
        )
        self.assertEqual(result["delivery_state"], "sent")
        self.assertEqual(self.port.sent[0]["content_mode"], "text_only")
        self.assertEqual(self.port.sent[0]["actor_ref"], "officer-person:42")

    def test_send_requires_explicit_recipient(self):
        with self.assertRaises(MessageTransportError):
            self.service.send(
                "token", channel_ref="radio:patrol", sender_ref="unit:1",
                recipient_refs=[], body_text="Status", priority=3,
                access_class="operational", effective_tick=30,
                idempotency_key="message:2",
            )

    def test_send_rejects_duplicate_recipients(self):
        with self.assertRaises(MessageTransportError):
            self.service.send(
                "token", channel_ref="radio:patrol", sender_ref="unit:1",
                recipient_refs=["dispatch:1", "dispatch:1"], body_text="Status",
                priority=3, access_class="operational", effective_tick=30,
                idempotency_key="message:3",
            )

    def test_send_rejects_unconfigured_priority(self):
        with self.assertRaises(MessageTransportError):
            self.service.send(
                "token", channel_ref="radio:patrol", sender_ref="unit:1",
                recipient_refs=["dispatch:1"], body_text="Status",
                priority=9, access_class="operational", effective_tick=30,
                idempotency_key="message:4",
            )

    def test_send_does_not_persist_when_unauthorised(self):
        self.auth.allowed = False
        with self.assertRaises(PermissionError):
            self.service.send(
                "token", channel_ref="radio:patrol", sender_ref="unit:1",
                recipient_refs=["dispatch:1"], body_text="Status",
                priority=3, access_class="operational", effective_tick=30,
                idempotency_key="message:5",
            )
        self.assertEqual(self.port.sent, [])

    def test_wrong_recipient_is_flagged_as_disclosure_incident(self):
        message_id = uuid4()
        result = self.service.record_misdirection(
            "token", message_id, actual_recipient_ref="unit:wrong",
            intended_recipient_ref="unit:intended", effective_tick=31,
            reason="Message was routed to a unit outside the intended recipient",
            source_ref="review:misdelivery:1", idempotency_key="misdelivery:1",
        )
        self.assertEqual(result["message_id"], message_id)
        self.assertTrue(result["disclosure_flagged"])
        self.assertEqual(self.port.misdirections[0][1]["actual_recipient_ref"], "unit:wrong")
        self.assertEqual(self.port.misdirections[0][1]["intended_recipient_ref"], "unit:intended")
        self.assertEqual(self.auth.calls[-1][1]["action"], "bp11.message.misdirection.record")

    def test_misdirection_requires_different_actual_and_intended_recipients(self):
        with self.assertRaises(MessageTransportError):
            self.service.record_misdirection(
                "token", uuid4(), actual_recipient_ref="unit:1",
                intended_recipient_ref="unit:1", effective_tick=31,
                reason="Invalid same-recipient report", source_ref="review:1",
                idempotency_key="misdelivery:same",
            )
        self.assertEqual(self.port.misdirections, [])

    def test_corrective_message_must_be_explicitly_linked_to_misdirection(self):
        misdirection_id = uuid4()
        correction_message_id = uuid4()
        result = self.service.correct_misdirection(
            "token", misdirection_id, correction_message_id,
            effective_tick=32, reason="Corrective message sent only to intended recipient",
            source_ref="review:correction:1", idempotency_key="misdelivery:correction:1",
        )
        self.assertEqual(result["misdirection_id"], misdirection_id)
        self.assertEqual(result["correction_message_id"], correction_message_id)
        self.assertEqual(self.port.misdirection_corrections[0][1], correction_message_id)
        self.assertEqual(self.auth.calls[-1][1]["action"], "bp11.message.misdirection.correct")

    def test_delivery_receipt_is_separate_from_acknowledgement(self):
        message_id = uuid4()
        self.service.record_delivery(
            "token", message_id, recipient_ref="dispatch:1",
            delivery_state="received", effective_tick=31,
            source_ref="radio-gateway:1", idempotency_key="delivery:1",
        )
        self.assertEqual(self.port.deliveries[0][1]["delivery_state"], "received")
        self.assertEqual(self.port.acks, [])

    def test_unknown_delivery_state_rejected(self):
        with self.assertRaises(MessageTransportError):
            self.service.record_delivery(
                "token", uuid4(), recipient_ref="dispatch:1",
                delivery_state="understood", effective_tick=31,
                source_ref="gateway:1", idempotency_key="delivery:2",
            )

    def test_acknowledgement_requires_prior_received_state(self):
        self.service.acknowledge(
            "token", uuid4(), recipient_ref="dispatch:1",
            effective_tick=32, acknowledgement_text="Received",
            idempotency_key="ack:1",
        )
        self.assertEqual(
            self.port.acks[0][1]["expected_delivery_state"], "received"
        )

    def test_relay_preserves_parent_message(self):
        message_id = uuid4()
        self.service.relay(
            "token", message_id, relay_actor_ref="unit:2",
            channel_ref="radio:backup", recipient_refs=["dispatch:1"],
            effective_tick=33, idempotency_key="relay:1",
        )
        self.assertTrue(self.port.relays[0][1]["preserve_parent_message"])
        self.assertEqual(self.port.relays[0][0], message_id)

    def test_interagency_request_remains_pending_without_eta(self):
        result = self.service.request_interagency(
            "token", requester_ref="dispatcher:1", service_ref="fire:1",
            request_text="Request rescue assistance", location_ref="bp02:node:5",
            priority=1, disclosed_refs=["hazard:1"], effective_tick=34,
            idempotency_key="agency:1",
        )
        self.assertEqual(result["state"], "requested")
        self.assertIsNone(result["eta"])
        self.assertEqual(self.port.requests[0]["initial_state"], "requested")

    def test_interagency_request_does_not_invent_location(self):
        self.service.request_interagency(
            "token", requester_ref="dispatcher:1", service_ref="medical:1",
            request_text="Medical support requested", location_ref=None,
            priority=1, disclosed_refs=[], effective_tick=34,
            idempotency_key="agency:2",
        )
        self.assertIsNone(self.port.requests[0]["location_ref"])

    def test_interagency_acknowledgement_transfers_responsibility(self):
        self.service.acknowledge_interagency(
            "token", uuid4(), recipient_ref="fire:1", effective_tick=35,
            response_text="Request accepted", idempotency_key="agency-ack:1",
        )
        self.assertTrue(self.port.request_transitions[0][1]["responsibility_transfers"])

    def test_interagency_rejection_does_not_transfer_responsibility(self):
        self.service.reject_interagency(
            "token", uuid4(), recipient_ref="fire:1", effective_tick=35,
            response_text="No capacity", idempotency_key="agency-reject:1",
        )
        self.assertFalse(self.port.request_transitions[0][1]["responsibility_transfers"])

    def test_outage_is_recorded_with_source_and_effective_tick(self):
        self.service.record_outage(
            "token", service_code="radio-network", affected_scope="north-sector",
            source_ref="monitor:1", impact_text="Coverage degraded",
            effective_tick=36, idempotency_key="outage:1",
        )
        self.assertEqual(self.port.outages[0]["effective_tick"], 36)

    def test_provisional_outage_recovery_does_not_mark_service_recovered(self):
        outage_id = uuid4()
        result = self.service.record_recovery_provisional(
            "token", outage_id, source_ref="monitor:provisional:1",
            reason="initial service probe suggests restoration; awaiting confirmation",
            effective_tick=37, idempotency_key="outage:provisional:1",
        )
        self.assertEqual(result["state"], "open")
        self.assertEqual(self.port.provisional_recoveries[0][0], outage_id)
        self.assertEqual(
            self.port.provisional_recoveries[0][1]["actor_ref"], "officer-person:42"
        )
        self.assertEqual(self.port.recoveries, [])

    def test_outage_recovery_requires_explicit_confirmation_source(self):
        with self.assertRaises(MessageTransportError):
            self.service.recover_outage(
                "token", uuid4(), confirmer_ref="supervisor:1",
                confirmation_source_ref="", effective_tick=37,
                idempotency_key="recovery:1",
            )

    def test_outage_recovery_records_confirmation_source(self):
        outage_id = uuid4()
        self.service.recover_outage(
            "token", outage_id, confirmer_ref="supervisor:1",
            confirmation_source_ref="radio-check:passed",
            effective_tick=38, idempotency_key="recovery:2",
        )
        self.assertEqual(self.port.recoveries[0][0], outage_id)
        self.assertEqual(
            self.port.recoveries[0][1]["recovery_state"], "confirmed"
        )

    def test_invalid_tick_rejected(self):
        with self.assertRaises(MessageTransportError):
            self.service.record_outage(
                "token", service_code="cad", affected_scope="all",
                source_ref="monitor:1", impact_text="Unavailable",
                effective_tick=True, idempotency_key="outage:2",
            )


    def test_send_checks_configured_channel_and_each_recipient(self):
        self.service.send(
            "token", channel_ref="radio:patrol", sender_ref="unit:1",
            recipient_refs=["dispatch:1", "supervisor:1"], body_text="Status",
            priority=2, access_class="operational", effective_tick=31,
            idempotency_key="message:ready:1",
        )
        self.assertEqual(self.channels.channels[0][0], "radio:patrol")
        self.assertEqual(
            [x[0] for x in self.channels.recipients], ["dispatch:1", "supervisor:1"]
        )

    def test_unready_channel_blocks_transport_write(self):
        self.channels.ready = False
        with self.assertRaises(MessageTransportError):
            self.service.send(
                "token", channel_ref="radio:unconfigured", sender_ref="unit:1",
                recipient_refs=["dispatch:1"], body_text="Status", priority=2,
                access_class="operational", effective_tick=31,
                idempotency_key="message:unready:1",
            )
        self.assertEqual(self.port.sent, [])

    def test_interagency_request_checks_registered_service_capacity(self):
        self.service.request_interagency(
            "token", requester_ref="dispatcher:1", service_ref="medical:1",
            request_text="Request support", location_ref=None, priority=1,
            disclosed_refs=[], effective_tick=32, idempotency_key="agency:ready:1",
        )
        self.assertEqual(self.services.services[0][0], "medical:1")

    def test_unavailable_interagency_service_blocks_request(self):
        self.services.available = False
        with self.assertRaises(MessageTransportError):
            self.service.request_interagency(
                "token", requester_ref="dispatcher:1", service_ref="unregistered:1",
                request_text="Request support", location_ref=None, priority=1,
                disclosed_refs=[], effective_tick=32, idempotency_key="agency:unready:1",
            )
        self.assertEqual(self.port.requests, [])


    def test_operator_capacity_blocks_message_send_before_write(self):
        self.capacity.available = False
        with self.assertRaises(PermissionError):
            self.service.send(
                "token", channel_ref="radio:patrol", sender_ref="unit:1",
                recipient_refs=["dispatch:1"], body_text="Status", priority=2,
                access_class="operational", effective_tick=33,
                idempotency_key="message:capacity:1",
            )
        self.assertEqual(self.port.sent, [])


if __name__ == "__main__":
    unittest.main()
