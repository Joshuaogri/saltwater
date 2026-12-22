"""BP11 radio/message and interagency transport command boundaries.

Delivery, receipt, acknowledgement and acceptance are separate facts. This
module transports text only and delegates durable history/idempotency to ports.
"""
from __future__ import annotations

import re
from typing import Any
from uuid import UUID

from runtime.security import PrincipalKind
from runtime.bp11_readiness_contracts import assert_operator_action_available, require_operator_capacity


_KEY = re.compile(r"^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$")
_DELIVERY = frozenset({"received", "failed", "delayed", "partial"})


class MessageTransportError(RuntimeError):
    """A BP11 message or interagency command was invalid or conflicted."""


class PostgresMessageTransport:
    """Authorised command boundary over append-only message/outage ports.

    Required port methods:
      send_message(**payload), record_message_delivery(message_id, **payload),
      acknowledge_message(message_id, **payload), relay_message(message_id, **payload),
      create_interagency_request(**payload), transition_interagency_request(request_id, **payload),
      record_outage(**payload), recover_outage(outage_id, **payload).
    """

    def __init__(
        self, authorization: Any, principal_id: UUID, transport_port: Any, *,
        channel_readiness: Any, service_registry: Any, operator_capacity: Any,
    ):
        if not callable(getattr(authorization, "decide", None)):
            raise TypeError("authorization must provide decide")
        if not isinstance(principal_id, UUID):
            raise TypeError("principal_id must be a UUID")
        required = (
            "send_message", "record_message_delivery", "acknowledge_message",
            "relay_message", "create_interagency_request",
            "transition_interagency_request", "record_outage", "record_recovery_provisional", "recover_outage",
        )
        if any(not callable(getattr(transport_port, name, None)) for name in required):
            raise TypeError("transport_port does not implement the BP11 durable contract")
        if not callable(getattr(channel_readiness, "assert_channel_ready", None)) or not callable(getattr(channel_readiness, "assert_recipient_configured", None)):
            raise TypeError("channel_readiness must validate configured channel and recipient readiness")
        if not callable(getattr(service_registry, "assert_service_available", None)):
            raise TypeError("service_registry must validate registered interagency service capacity")
        self._authorization = authorization
        self._principal_id = principal_id
        self._port = transport_port
        require_operator_capacity(operator_capacity)
        self._channel_readiness = channel_readiness
        self._service_registry = service_registry
        self._operator_capacity = operator_capacity

    def _require(self, credential: str, action: str, resource: str) -> Any:
        if not isinstance(credential, str) or not credential.strip():
            raise MessageTransportError("an authenticated operator credential is required")
        decision = self._authorization.decide(
            credential, action=action, resource=resource,
            purpose="police_workflow", expected_principal_id=self._principal_id,
            expected_principal_kind=PrincipalKind.OFFICER,
        )
        if not getattr(decision, "allowed", False):
            raise PermissionError(f"not authorised for {action}")
        return decision

    @staticmethod
    def _actor_ref(decision: Any) -> str:
        person_id = getattr(decision, "active_person_id", None)
        if type(person_id) is not int or person_id < 1:
            raise MessageTransportError("authenticated officer identity is unavailable")
        return f"officer-person:{person_id}"

    @staticmethod
    def _text(value: str, name: str, maximum: int = 1000) -> str:
        if not isinstance(value, str) or not value.strip() or len(value) > maximum:
            raise MessageTransportError(f"{name} must be non-empty text of at most {maximum} characters")
        return value.strip()

    @staticmethod
    def _tick(value: int) -> int:
        if type(value) is not int or value < 0:
            raise MessageTransportError("effective simulation tick must be a non-negative integer")
        return value

    @staticmethod
    def _key(value: str) -> str:
        if not isinstance(value, str) or not _KEY.fullmatch(value):
            raise MessageTransportError("a valid idempotency key is required")
        return value

    @staticmethod
    def _uuid(value: UUID, name: str) -> UUID:
        if not isinstance(value, UUID):
            raise MessageTransportError(f"{name} must be a UUID")
        return value

    def _assert_capacity(self, actor_ref: str, action_code: str, effective_tick: int) -> None:
        assert_operator_action_available(
            self._operator_capacity, actor_ref=actor_ref,
            action_code=action_code, effective_tick=effective_tick,
        )

    def _assert_channel_ready(self, channel_ref: str, actor_ref: str, effective_tick: int) -> None:
        result = self._channel_readiness.assert_channel_ready(
            channel_ref, actor_ref=actor_ref, effective_tick=effective_tick
        )
        if result is False:
            raise MessageTransportError("channel is not configured, permitted or operationally ready")

    def _assert_recipient_configured(self, recipient_ref: str, actor_ref: str, effective_tick: int) -> None:
        result = self._channel_readiness.assert_recipient_configured(
            recipient_ref, actor_ref=actor_ref, effective_tick=effective_tick
        )
        if result is False:
            raise MessageTransportError("recipient is not configured for this communications network")

    def _assert_service_available(self, service_ref: str, actor_ref: str, effective_tick: int) -> None:
        result = self._service_registry.assert_service_available(
            service_ref, actor_ref=actor_ref, effective_tick=effective_tick
        )
        if result is False:
            raise MessageTransportError("interagency service is unregistered or unavailable")

    def send(
        self, credential: str, *, channel_ref: str, sender_ref: str,
        recipient_refs: list[str], body_text: str, priority: int,
        access_class: str, effective_tick: int, idempotency_key: str,
    ) -> dict:
        channel_ref = self._text(channel_ref, "channel_ref", 200)
        sender_ref = self._text(sender_ref, "sender_ref", 200)
        body_text = self._text(body_text, "body_text", 4000)
        access_class = self._text(access_class, "access_class", 80)
        if not isinstance(recipient_refs, list) or not recipient_refs:
            raise MessageTransportError("at least one explicit recipient is required")
        recipients = [self._text(v, "recipient_ref", 200) for v in recipient_refs]
        if len(recipients) != len(set(recipients)):
            raise MessageTransportError("duplicate recipients are not permitted")
        if type(priority) is not int or priority not in {1, 2, 3, 4, 5}:
            raise MessageTransportError("message priority must be configured P1–P5")
        payload = {
            "channel_ref": channel_ref, "sender_ref": sender_ref,
            "recipient_refs": recipients, "body_text": body_text,
            "content_mode": "text_only", "priority": priority,
            "access_class": access_class, "effective_tick": self._tick(effective_tick),
            "idempotency_key": self._key(idempotency_key),
        }
        decision = self._require(credential, "bp11.message.send", f"channel:{channel_ref}")
        actor_ref = self._actor_ref(decision)
        self._assert_capacity(actor_ref, "message.send", payload["effective_tick"])
        self._assert_channel_ready(channel_ref, actor_ref, payload["effective_tick"])
        for recipient in recipients:
            self._assert_recipient_configured(recipient, actor_ref, payload["effective_tick"])
        payload["actor_ref"] = actor_ref
        result = self._port.send_message(**payload)
        if not isinstance(result, dict) or result.get("delivery_state") != "sent":
            raise MessageTransportError("send must not claim receipt or acknowledgement")
        return result

    def record_misdirection(
        self, credential: str, message_id: UUID, *, actual_recipient_ref: str,
        intended_recipient_ref: str, effective_tick: int, reason: str,
        source_ref: str, idempotency_key: str,
    ) -> dict:
        message_id = self._uuid(message_id, "message_id")
        actual = self._text(actual_recipient_ref, "actual_recipient_ref", 200)
        intended = self._text(intended_recipient_ref, "intended_recipient_ref", 200)
        if actual == intended:
            raise MessageTransportError("actual and intended recipients must differ")
        tick = self._tick(effective_tick)
        reason = self._text(reason, "reason", 500)
        source = self._text(source_ref, "source_ref", 200)
        key = self._key(idempotency_key)
        decision = self._require(
            credential, "bp11.message.misdirection.record", f"message:{message_id}"
        )
        actor_ref = self._actor_ref(decision)
        self._assert_capacity(actor_ref, "message.misdirection.record", tick)
        result = self._port.record_message_misdirection(
            message_id, actual_recipient_ref=actual,
            intended_recipient_ref=intended, actor_ref=actor_ref,
            effective_tick=tick, reason=reason, source_ref=source,
            idempotency_key=key,
        )
        if not isinstance(result, dict) or result.get("message_id") != message_id:
            raise MessageTransportError("message misdirection writer returned an invalid record")
        if result.get("disclosure_flagged") is not True:
            raise MessageTransportError("misdirected recipient was not flagged")
        return result

    def correct_misdirection(
        self, credential: str, misdirection_id: UUID, correction_message_id: UUID, *,
        effective_tick: int, reason: str, source_ref: str, idempotency_key: str,
    ) -> dict:
        misdirection_id = self._uuid(misdirection_id, "misdirection_id")
        correction_message_id = self._uuid(correction_message_id, "correction_message_id")
        tick = self._tick(effective_tick)
        reason = self._text(reason, "reason", 500)
        source = self._text(source_ref, "source_ref", 200)
        key = self._key(idempotency_key)
        decision = self._require(
            credential, "bp11.message.misdirection.correct",
            f"message-misdirection:{misdirection_id}",
        )
        actor_ref = self._actor_ref(decision)
        self._assert_capacity(actor_ref, "message.misdirection.correct", tick)
        result = self._port.record_message_misdirection_correction(
            misdirection_id, correction_message_id,
            actor_ref=actor_ref, effective_tick=tick,
            reason=reason, source_ref=source, idempotency_key=key,
        )
        if not isinstance(result, dict) or result.get("misdirection_id") != misdirection_id:
            raise MessageTransportError("message misdirection correction returned an invalid incident")
        if result.get("correction_message_id") != correction_message_id:
            raise MessageTransportError("message misdirection correction returned an invalid message")
        return result

    def record_delivery(
        self, credential: str, message_id: UUID, *, recipient_ref: str,
        delivery_state: str, effective_tick: int, source_ref: str,
        idempotency_key: str,
    ) -> dict:
        message_id = self._uuid(message_id, "message_id")
        if delivery_state not in _DELIVERY:
            raise MessageTransportError("unsupported delivery state")
        payload = {
            "recipient_ref": self._text(recipient_ref, "recipient_ref", 200),
            "delivery_state": delivery_state,
            "effective_tick": self._tick(effective_tick),
            "source_ref": self._text(source_ref, "source_ref", 200),
            "idempotency_key": self._key(idempotency_key),
        }
        decision = self._require(credential, "bp11.message.delivery.record", f"message:{message_id}")
        payload["actor_ref"] = self._actor_ref(decision)
        return self._port.record_message_delivery(message_id, **payload)

    def acknowledge(
        self, credential: str, message_id: UUID, *, recipient_ref: str,
        effective_tick: int, acknowledgement_text: str | None,
        idempotency_key: str,
    ) -> dict:
        message_id = self._uuid(message_id, "message_id")
        payload = {
            "recipient_ref": self._text(recipient_ref, "recipient_ref", 200),
            "effective_tick": self._tick(effective_tick),
            "acknowledgement_text": (
                self._text(acknowledgement_text, "acknowledgement_text", 1000)
                if acknowledgement_text else None
            ),
            "expected_delivery_state": "received",
            "idempotency_key": self._key(idempotency_key),
        }
        decision = self._require(credential, "bp11.message.acknowledge", f"message:{message_id}")
        payload["actor_ref"] = self._actor_ref(decision)
        self._assert_capacity(payload["actor_ref"], "message.acknowledge", payload["effective_tick"])
        return self._port.acknowledge_message(message_id, **payload)

    def relay(
        self, credential: str, message_id: UUID, *, relay_actor_ref: str,
        channel_ref: str, recipient_refs: list[str], effective_tick: int,
        idempotency_key: str,
    ) -> dict:
        message_id = self._uuid(message_id, "message_id")
        if not isinstance(recipient_refs, list) or not recipient_refs:
            raise MessageTransportError("relay requires explicit recipients")
        recipients = [self._text(v, "recipient_ref", 200) for v in recipient_refs]
        payload = {
            "relay_actor_ref": self._text(relay_actor_ref, "relay_actor_ref", 200),
            "channel_ref": self._text(channel_ref, "channel_ref", 200),
            "recipient_refs": recipients,
            "effective_tick": self._tick(effective_tick),
            "idempotency_key": self._key(idempotency_key),
            "preserve_parent_message": True,
        }
        decision = self._require(credential, "bp11.message.relay", f"message:{message_id}")
        actor_ref = self._actor_ref(decision)
        self._assert_capacity(actor_ref, "message.relay", payload["effective_tick"])
        self._assert_channel_ready(payload["channel_ref"], actor_ref, payload["effective_tick"])
        for recipient in recipients:
            self._assert_recipient_configured(recipient, actor_ref, payload["effective_tick"])
        payload["actor_ref"] = actor_ref
        return self._port.relay_message(message_id, **payload)

    def request_interagency(
        self, credential: str, *, requester_ref: str, service_ref: str,
        request_text: str, location_ref: str | None, priority: int,
        disclosed_refs: list[str], effective_tick: int, idempotency_key: str,
    ) -> dict:
        if type(priority) is not int or priority not in {1, 2, 3, 4, 5}:
            raise MessageTransportError("request priority must be configured P1–P5")
        if not isinstance(disclosed_refs, list):
            raise MessageTransportError("disclosed_refs must be an explicit list")
        payload = {
            "requester_ref": self._text(requester_ref, "requester_ref", 200),
            "service_ref": self._text(service_ref, "service_ref", 200),
            "request_text": self._text(request_text, "request_text", 2000),
            "location_ref": self._text(location_ref, "location_ref", 200) if location_ref else None,
            "priority": priority,
            "disclosed_refs": [self._text(v, "disclosed_ref", 200) for v in disclosed_refs],
            "effective_tick": self._tick(effective_tick),
            "idempotency_key": self._key(idempotency_key),
            "initial_state": "requested",
            "eta": None,
        }
        decision = self._require(credential, "bp11.interagency.request", f"service:{payload['service_ref']}")
        actor_ref = self._actor_ref(decision)
        self._assert_capacity(actor_ref, "interagency.request", payload["effective_tick"])
        self._assert_service_available(payload["service_ref"], actor_ref, payload["effective_tick"])
        payload["actor_ref"] = actor_ref
        result = self._port.create_interagency_request(**payload)
        if not isinstance(result, dict) or result.get("state") != "requested":
            raise MessageTransportError("interagency request must remain pending until recipient response")
        return result

    def acknowledge_interagency(
        self, credential: str, request_id: UUID, *, recipient_ref: str,
        effective_tick: int, response_text: str, idempotency_key: str,
    ) -> dict:
        return self._interagency_transition(
            credential, request_id, "bp11.interagency.acknowledge",
            "InteragencyRequestAcknowledged", "requested", recipient_ref,
            effective_tick, response_text, idempotency_key,
        )

    def reject_interagency(
        self, credential: str, request_id: UUID, *, recipient_ref: str,
        effective_tick: int, response_text: str, idempotency_key: str,
    ) -> dict:
        return self._interagency_transition(
            credential, request_id, "bp11.interagency.reject",
            "InteragencyRequestRejected", "requested", recipient_ref,
            effective_tick, response_text, idempotency_key,
        )

    def _interagency_transition(
        self, credential: str, request_id: UUID, action: str, event_type: str,
        expected_state: str, recipient_ref: str, effective_tick: int,
        response_text: str, idempotency_key: str,
    ) -> dict:
        request_id = self._uuid(request_id, "request_id")
        payload = {
            "event_type": event_type, "expected_state": expected_state,
            "recipient_ref": self._text(recipient_ref, "recipient_ref", 200),
            "effective_tick": self._tick(effective_tick),
            "response_text": self._text(response_text, "response_text", 1000),
            "idempotency_key": self._key(idempotency_key),
            "responsibility_transfers": event_type == "InteragencyRequestAcknowledged",
        }
        decision = self._require(credential, action, f"interagency-request:{request_id}")
        payload["actor_ref"] = self._actor_ref(decision)
        self._assert_capacity(payload["actor_ref"], action, payload["effective_tick"])
        return self._port.transition_interagency_request(request_id, **payload)

    def record_outage(
        self, credential: str, *, service_code: str, affected_scope: str,
        source_ref: str, impact_text: str, effective_tick: int,
        idempotency_key: str,
    ) -> dict:
        payload = {
            "service_code": self._text(service_code, "service_code", 80),
            "affected_scope": self._text(affected_scope, "affected_scope", 200),
            "source_ref": self._text(source_ref, "source_ref", 200),
            "impact_text": self._text(impact_text, "impact_text", 1000),
            "effective_tick": self._tick(effective_tick),
            "idempotency_key": self._key(idempotency_key),
        }
        decision = self._require(credential, "bp11.outage.record", f"service:{payload['service_code']}")
        payload["actor_ref"] = self._actor_ref(decision)
        self._assert_capacity(payload["actor_ref"], "outage.record", payload["effective_tick"])
        return self._port.record_outage(**payload)

    def record_recovery_provisional(
        self, credential: str, outage_id: UUID, *, source_ref: str,
        reason: str, effective_tick: int, idempotency_key: str,
    ) -> dict:
        outage_id = self._uuid(outage_id, "outage_id")
        payload = {
            "actor_ref": None,
            "source_ref": self._text(source_ref, "source_ref", 200),
            "reason": self._text(reason, "reason", 500),
            "effective_tick": self._tick(effective_tick),
            "idempotency_key": self._key(idempotency_key),
        }
        decision = self._require(
            credential, "bp11.outage.recovery.provisional", f"outage:{outage_id}"
        )
        payload["actor_ref"] = self._actor_ref(decision)
        self._assert_capacity(
            payload["actor_ref"], "outage.recovery.provisional",
            payload["effective_tick"],
        )
        return self._port.record_recovery_provisional(outage_id, **payload)

    def recover_outage(
        self, credential: str, outage_id: UUID, *, confirmer_ref: str,
        confirmation_source_ref: str, effective_tick: int,
        idempotency_key: str,
    ) -> dict:
        outage_id = self._uuid(outage_id, "outage_id")
        payload = {
            "confirmer_ref": self._text(confirmer_ref, "confirmer_ref", 200),
            "confirmation_source_ref": self._text(
                confirmation_source_ref, "confirmation_source_ref", 200
            ),
            "effective_tick": self._tick(effective_tick),
            "idempotency_key": self._key(idempotency_key),
            "recovery_state": "confirmed",
        }
        decision = self._require(credential, "bp11.outage.recover", f"outage:{outage_id}")
        payload["actor_ref"] = self._actor_ref(decision)
        self._assert_capacity(payload["actor_ref"], "outage.recover", payload["effective_tick"])
        return self._port.recover_outage(outage_id, **payload)
