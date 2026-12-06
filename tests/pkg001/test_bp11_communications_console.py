import unittest
from uuid import uuid4

from runtime.bp11_communications_console import CommunicationsConsoleError, PostgresCommunicationsConsole


class Service:
    def __init__(self, methods):
        self.calls = []
        for name in methods:
            setattr(self, name, self._method(name))

    def _method(self, name):
        def call(*args, **kwargs):
            self.calls.append((name, args, kwargs))
            if name in {"open_console", "resume_console"}:
                return {"session_id": uuid4(), "state": "open", "replayed": False}
            return {"command": name, "state": "closed"}
        return call


CONTACT = (
    "receive", "read_contact", "list_queue", "queue", "answer", "transfer", "acknowledge_transfer",
    "assess", "correct_location", "record_callback_attempt",
)
MESSAGES = (
    "send", "record_delivery", "acknowledge", "relay",
    "request_interagency", "acknowledge_interagency",
    "reject_interagency", "record_outage", "record_recovery_provisional", "recover_outage",
)
TEXT = ("create", "correct", "read", "export", "retention_status")
CAD = ("create_incident_from_contact", "link_contact_to_incident")
SESSIONS = ("open_console", "close_console", "resume_console")


class BP11CommunicationsConsoleTests(unittest.TestCase):
    def setUp(self):
        self.contact = Service(CONTACT)
        self.messages = Service(MESSAGES)
        self.text = Service(TEXT)
        self.cad = Service(CAD)
        self.sessions = Service(SESSIONS)
        self.console = PostgresCommunicationsConsole(
            "trusted-host-credential", contact_intake=self.contact,
            message_transport=self.messages, text_records=self.text,
            cad_lifecycle=self.cad, operator_sessions=self.sessions,
        )
        self.console.open_operator_console(
            console_ref="bp09-console:dispatch-1", role_code="dispatcher",
            reason="begin dispatch shift", effective_tick=1,
            idempotency_key="console-open:1",
        )

    def test_restarted_console_can_resume_existing_operator_session(self):
        restarted = PostgresCommunicationsConsole(
            "trusted-host-credential", contact_intake=self.contact,
            message_transport=self.messages, text_records=self.text,
            cad_lifecycle=self.cad, operator_sessions=self.sessions,
        )
        result = restarted.resume_operator_console(
            console_ref="bp09-console:dispatch-1", role_code="dispatcher",
            reason="restore after host restart", effective_tick=3,
            idempotency_key="console-resume:1",
        )
        self.assertEqual(result["state"], "open")
        self.assertIsNotNone(restarted._active_session_id)
        self.assertEqual(self.sessions.calls[-1][0], "resume_console")
        restarted.send_message(body_text="restored session command")
        self.assertEqual(self.messages.calls[-1][0], "send_message")

    def test_console_commands_require_an_explicit_open_session(self):
        session_id = self.console._active_session_id
        self.assertIsNotNone(session_id)
        with self.assertRaises(CommunicationsConsoleError):
            self.console.open_operator_console(
                console_ref="bp09-console:dispatch-2", role_code="dispatcher",
                reason="second console", effective_tick=1,
                idempotency_key="console-open:2",
            )
        result = self.console.close_operator_console(
            reason="shift handover completed", effective_tick=2,
            idempotency_key="console-close:1",
        )
        self.assertEqual(result["state"], "closed")
        self.assertEqual(self.sessions.calls[-1][0], "close_console")
        self.assertEqual(self.sessions.calls[-1][1][1], session_id)
        with self.assertRaises(CommunicationsConsoleError):
            self.console.receive_contact(channel="emergency_telephone")

    def test_unopened_console_cannot_send_messages(self):
        unopened = PostgresCommunicationsConsole(
            "trusted-host-credential", contact_intake=self.contact,
            message_transport=self.messages, text_records=self.text,
            cad_lifecycle=self.cad, operator_sessions=self.sessions,
        )
        with self.assertRaises(CommunicationsConsoleError):
            unopened.send_message(body_text="must not send")
        self.assertEqual(self.messages.calls, [])

    def test_receive_contact_uses_host_credential(self):
        result = self.console.receive_contact(channel="emergency_telephone")
        self.assertEqual(result["command"], "receive")
        self.assertEqual(self.contact.calls[0][1][0], "trusted-host-credential")

    def test_contact_lifecycle_routes_to_contact_service(self):
        contact_id = uuid4()
        self.console.answer_contact(contact_id, actor_ref="officer-person:42")
        self.assertEqual(self.contact.calls[0][0], "answer")
        self.assertEqual(self.contact.calls[0][1][1], contact_id)

    def test_message_send_routes_to_transport_service(self):
        self.console.send_message(body_text="status")
        self.assertEqual(self.messages.calls[0][0], "send")
        self.assertEqual(self.messages.calls[0][1][0], "trusted-host-credential")

    def test_message_receipt_and_ack_are_separate_commands(self):
        message_id = uuid4()
        self.console.record_message_delivery(message_id, delivery_state="received")
        self.console.acknowledge_message(message_id, acknowledgement_text="received")
        self.assertEqual(
            [x[0] for x in self.messages.calls], ["record_delivery", "acknowledge"]
        )

    def test_interagency_request_and_response_are_distinct(self):
        request_id = uuid4()
        self.console.request_interagency(service_ref="medical:1")
        self.console.acknowledge_interagency(request_id, recipient_ref="medical:1")
        self.assertEqual(
            [x[0] for x in self.messages.calls],
            ["request_interagency", "acknowledge_interagency"],
        )

    def test_provisional_recovery_is_separate_from_confirmed_recovery(self):
        outage_id = uuid4()
        self.console.record_service_recovery_provisional(
            outage_id, source_ref="monitor:provisional:1",
            reason="initial probe suggests restoration", effective_tick=7,
            idempotency_key="outage:provisional:console:1",
        )
        self.console.confirm_service_recovery(
            outage_id, confirmer_ref="supervisor:1",
            confirmation_source_ref="verified:service:1", effective_tick=8,
            idempotency_key="outage:confirmed:console:1",
        )
        self.assertEqual(
            [x[0] for x in self.messages.calls],
            ["record_recovery_provisional", "recover_outage"],
        )

    def test_text_record_access_routes_to_text_service(self):
        record_id = uuid4()
        self.console.read_text_record(record_id, effective_tick=6, idempotency_key="text-read:1")
        self.console.export_text_record(record_id, purpose="case referral")
        self.console.read_text_retention_status(record_id, effective_tick=6, idempotency_key="retention:1")
        self.assertEqual([x[0] for x in self.text.calls], ["read", "export", "retention_status"])

    def test_player_text_cannot_replace_host_credential(self):
        with self.assertRaises(CommunicationsConsoleError):
            self.console.receive_contact(credential="attacker-supplied")
        self.assertEqual(self.contact.calls, [])

    def test_missing_service_contract_is_rejected(self):
        with self.assertRaises(TypeError):
            PostgresCommunicationsConsole(
                "token", contact_intake=object(),
                message_transport=self.messages, text_records=self.text,
                cad_lifecycle=self.cad, operator_sessions=self.sessions,
            )


    def test_contact_queue_and_detail_reads_use_host_credential(self):
        contact_id = uuid4()
        self.console.read_contact(contact_id, effective_tick=5, idempotency_key="read:1")
        self.console.list_contact_queue(effective_tick=5, idempotency_key="queue:read:1")
        self.assertEqual(
            [x[0] for x in self.contact.calls], ["read_contact", "list_queue"]
        )
        self.assertEqual(self.contact.calls[0][1][0], "trusted-host-credential")


    def test_cad_conversion_and_duplicate_link_use_host_credential(self):
        contact_id = uuid4()
        self.console.create_incident_from_contact(
            contact_id, category_code="medical", priority=2,
            severity_code="moderate", operator_summary=None,
            reason="player authorised", effective_tick=7,
            idempotency_key="cad-create:1",
        )
        self.console.link_contact_to_incident(
            contact_id, 123, link_type="duplicate", reason="duplicate candidate",
            effective_tick=8, idempotency_key="cad-link:1",
        )
        self.assertEqual(
            [x[0] for x in self.cad.calls],
            ["create_incident_from_contact", "link_contact_to_incident"],
        )
        self.assertEqual(self.cad.calls[0][1][0], "trusted-host-credential")


    def test_callback_attempt_is_exposed_as_separate_contact_command(self):
        contact_id = uuid4()
        self.console.record_callback_attempt(
            contact_id, callback_ref="callback:1", outcome="no_answer",
            source_ref="gateway:1", reason="no answer", effective_tick=9,
            idempotency_key="callback-console:1",
        )
        self.assertEqual(self.contact.calls[-1][0], "record_callback_attempt")
        self.assertEqual(self.contact.calls[-1][1][0], "trusted-host-credential")


if __name__ == "__main__":
    unittest.main()
