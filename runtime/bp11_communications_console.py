"""Player-facing BP11 communications command facade.

All credentials come from trusted host composition, never from player text.
The facade does not auto-answer, auto-dispatch, assume message delivery or
advance simulation time.
"""
from __future__ import annotations

from typing import Any
from uuid import UUID


class CommunicationsConsoleError(RuntimeError):
    """A BP11 communications console command is unavailable or invalid."""


class PostgresCommunicationsConsole:
    def __init__(
        self, credential: str, *, contact_intake: Any,
        message_transport: Any, text_records: Any, cad_lifecycle: Any,
        operator_sessions: Any,
    ):
        if not isinstance(credential, str) or not credential.strip():
            raise ValueError("trusted communications credential is required")
        contracts = {
            "contact_intake": (
                "receive", "read_contact", "list_queue", "queue", "answer", "transfer",
                "acknowledge_transfer", "assess", "correct_location", "record_callback_attempt",
            ),
            "message_transport": (
                "send", "record_delivery", "acknowledge", "relay",
                "request_interagency", "acknowledge_interagency",
                "reject_interagency", "record_outage", "record_recovery_provisional", "recover_outage",
            ),
            "text_records": ("create", "correct", "read", "export", "retention_status"),
            "cad_lifecycle": ("create_incident_from_contact", "link_contact_to_incident"),
            "operator_sessions": ("open_console", "close_console", "resume_console"),
        }
        for name, methods in contracts.items():
            service = {
                "contact_intake": contact_intake,
                "message_transport": message_transport,
                "text_records": text_records,
                "cad_lifecycle": cad_lifecycle,
                "operator_sessions": operator_sessions,
            }[name]
            if any(not callable(getattr(service, method, None)) for method in methods):
                raise TypeError(f"{name} does not implement the BP11 command contract")
        self._credential = credential
        self._contact = contact_intake
        self._messages = message_transport
        self._text = text_records
        self._cad = cad_lifecycle
        self._operator_sessions = operator_sessions
        self._active_session_id = None

    def _trusted(self, command: dict[str, Any]) -> dict[str, Any]:
        if "credential" in command:
            raise CommunicationsConsoleError("credentials are supplied only by the trusted host")
        if self._active_session_id is None:
            raise CommunicationsConsoleError("Open an authorised communications console session first.")
        return dict(command)

    def open_operator_console(self, **command: Any) -> dict:
        if self._active_session_id is not None:
            raise CommunicationsConsoleError("A communications console session is already open.")
        if "credential" in command:
            raise CommunicationsConsoleError("credentials are supplied only by the trusted host")
        result = self._operator_sessions.open_console(self._credential, **command)
        session_id = result.get("session_id") if isinstance(result, dict) else None
        if session_id is None:
            raise CommunicationsConsoleError("Operator console session could not be established.")
        self._active_session_id = session_id
        return result

    def resume_operator_console(self, **command: Any) -> dict:
        if self._active_session_id is not None:
            raise CommunicationsConsoleError("A communications console session is already active.")
        if "credential" in command:
            raise CommunicationsConsoleError("credentials are supplied only by the trusted host")
        result = self._operator_sessions.resume_console(self._credential, **command)
        session_id = result.get("session_id") if isinstance(result, dict) else None
        if session_id is None:
            raise CommunicationsConsoleError("Operator console session could not be resumed.")
        self._active_session_id = session_id
        return result

    def close_operator_console(self, **command: Any) -> dict:
        if self._active_session_id is None:
            raise CommunicationsConsoleError("No communications console session is open.")
        if "credential" in command:
            raise CommunicationsConsoleError("credentials are supplied only by the trusted host")
        result = self._operator_sessions.close_console(
            self._credential, self._active_session_id, **command
        )
        self._active_session_id = None
        return result

    def receive_contact(self, **command: Any) -> dict:
        return self._contact.receive(self._credential, **self._trusted(command))

    def read_contact(self, contact_id: UUID, **command: Any) -> dict:
        return self._contact.read_contact(self._credential, contact_id, **self._trusted(command))

    def list_contact_queue(self, **command: Any) -> list[dict]:
        return self._contact.list_queue(self._credential, **self._trusted(command))

    def queue_contact(self, contact_id: UUID, **command: Any) -> dict:
        return self._contact.queue(self._credential, contact_id, **self._trusted(command))

    def answer_contact(self, contact_id: UUID, **command: Any) -> dict:
        return self._contact.answer(self._credential, contact_id, **self._trusted(command))

    def assess_contact(self, contact_id: UUID, **command: Any) -> dict:
        return self._contact.assess(self._credential, contact_id, **self._trusted(command))

    def transfer_contact(self, contact_id: UUID, **command: Any) -> dict:
        return self._contact.transfer(self._credential, contact_id, **self._trusted(command))

    def acknowledge_contact_transfer(self, contact_id: UUID, **command: Any) -> dict:
        return self._contact.acknowledge_transfer(self._credential, contact_id, **self._trusted(command))

    def record_callback_attempt(self, contact_id: UUID, **command: Any) -> dict:
        return self._contact.record_callback_attempt(
            self._credential, contact_id, **self._trusted(command)
        )

    def correct_contact_location(self, contact_id: UUID, **command: Any) -> dict:
        return self._contact.correct_location(self._credential, contact_id, **self._trusted(command))

    def send_message(self, **command: Any) -> dict:
        return self._messages.send(self._credential, **self._trusted(command))

    def record_message_delivery(self, message_id: UUID, **command: Any) -> dict:
        return self._messages.record_delivery(self._credential, message_id, **self._trusted(command))

    def acknowledge_message(self, message_id: UUID, **command: Any) -> dict:
        return self._messages.acknowledge(self._credential, message_id, **self._trusted(command))

    def relay_message(self, message_id: UUID, **command: Any) -> dict:
        return self._messages.relay(self._credential, message_id, **self._trusted(command))

    def request_interagency(self, **command: Any) -> dict:
        return self._messages.request_interagency(self._credential, **self._trusted(command))

    def acknowledge_interagency(self, request_id: UUID, **command: Any) -> dict:
        return self._messages.acknowledge_interagency(self._credential, request_id, **self._trusted(command))

    def reject_interagency(self, request_id: UUID, **command: Any) -> dict:
        return self._messages.reject_interagency(self._credential, request_id, **self._trusted(command))

    def record_service_outage(self, **command: Any) -> dict:
        return self._messages.record_outage(self._credential, **self._trusted(command))

    def record_service_recovery_provisional(self, outage_id: UUID, **command: Any) -> dict:
        return self._messages.record_recovery_provisional(
            self._credential, outage_id, **self._trusted(command)
        )

    def confirm_service_recovery(self, outage_id: UUID, **command: Any) -> dict:
        return self._messages.recover_outage(self._credential, outage_id, **self._trusted(command))

    def create_incident_from_contact(self, contact_id: UUID, **command: Any) -> dict:
        return self._cad.create_incident_from_contact(
            self._credential, contact_id, **self._trusted(command)
        )

    def link_contact_to_incident(
        self, contact_id: UUID, incident_id: int, **command: Any
    ) -> dict:
        return self._cad.link_contact_to_incident(
            self._credential, contact_id, incident_id, **self._trusted(command)
        )

    def create_text_record(self, **command: Any) -> dict:
        return self._text.create(self._credential, **self._trusted(command))

    def correct_text_record(self, record_id: UUID, **command: Any) -> dict:
        return self._text.correct(self._credential, record_id, **self._trusted(command))

    def read_text_record(self, record_id: UUID, **command: Any) -> dict:
        return self._text.read(self._credential, record_id, **self._trusted(command))

    def export_text_record(self, record_id: UUID, **command: Any) -> dict:
        return self._text.export(self._credential, record_id, **self._trusted(command))

    def read_text_retention_status(self, record_id: UUID, **command: Any) -> dict:
        return self._text.retention_status(self._credential, record_id, **self._trusted(command))
