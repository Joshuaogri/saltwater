"""BP11 text-first public contact intake command boundary.

The port owns durable append-only persistence, idempotency and concurrency.
This module never creates people, invents caller identity, answers a call,
or treats an operator's note as an audio recording.
"""
from __future__ import annotations

import hashlib
import json
import re
from typing import Any
from uuid import UUID

from runtime.security import PrincipalKind
from runtime.bp11_readiness_contracts import assert_operator_action_available, require_operator_capacity
from runtime.redaction import FieldAccessRule, redact_record


CONTACT_CHANNELS = frozenset({
    "emergency_telephone",
    "non_emergency_telephone",
    "front_desk",
    "police_radio",
    "registered_alarm",
    "approved_digital_text",
    "interagency",
    "officer_request",
    "supervisor_instruction",
    "system_alert",
})
LOCATION_CONFIDENCE = frozenset({
    "canonical_exact", "supported_candidate", "approximate",
    "unresolved", "conflicting",
})
PRIORITIES = frozenset({1, 2, 3, 4, 5})
_IDEMPOTENCY = re.compile(r"^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$")


class ContactIntakeError(RuntimeError):
    """A BP11 contact command was invalid, unauthorised or conflicted."""


_CONTACT_FIELD_RULES = {
    "contact_id": FieldAccessRule(action="bp11.contact.read_field"),
    "channel_code": FieldAccessRule(action="bp11.contact.read_field"),
    "source_ref": FieldAccessRule(action="bp11.contact.read_field"),
    "received_tick": FieldAccessRule(action="bp11.contact.read_field"),
    "current_state": FieldAccessRule(action="bp11.contact.read_field"),
    "priority": FieldAccessRule(action="bp11.contact.read_field"),
    "category_code": FieldAccessRule(action="bp11.contact.read_field"),
    "location_confidence": FieldAccessRule(action="bp11.contact.read_field"),
    "canonical_location_ref": FieldAccessRule(action="bp11.contact.read_field"),
    "raw_location": FieldAccessRule(action="bp11.contact.read_sensitive_field"),
    "caller_claim": FieldAccessRule(action="bp11.contact.read_sensitive_field"),
    "caller_person_ref": FieldAccessRule(action="bp11.contact.read_sensitive_field"),
    "caller_business_ref": FieldAccessRule(action="bp11.contact.read_sensitive_field"),
    "callback_ref": FieldAccessRule(action="bp11.contact.read_sensitive_field"),
    "body_text": FieldAccessRule(action="bp11.contact.read_sensitive_field"),
    "anonymous": FieldAccessRule(action="bp11.contact.read_field"),
    "language_code": FieldAccessRule(action="bp11.contact.read_field"),
    "accessibility_need": FieldAccessRule(action="bp11.contact.read_sensitive_field"),
    "test_contact": FieldAccessRule(action="bp11.contact.read_field"),
    "created_at": FieldAccessRule(action="bp11.contact.read_field"),
}


class PostgresContactIntake:
    """Authorised BP11 contact commands over a durable append-only port.

    Required port methods:
      create_contact(**payload)
      transition_contact(contact_id, **command)
      correct_contact_location(contact_id, **command)

    Each port method must commit its record and event atomically, enforce
    unique idempotency keys, reject conflicting replays and preserve history.
    """

    def __init__(self, authorization: Any, principal_id: UUID, contact_port: Any, *, operator_capacity: Any, channel_readiness: Any):
        if not callable(getattr(authorization, "decide", None)):
            raise TypeError("authorization must provide decide")
        if not isinstance(principal_id, UUID):
            raise TypeError("principal_id must be a UUID")
        required = (
            "create_contact", "transition_contact", "correct_contact_location",
            "read_contact", "list_contact_queue", "record_callback_attempt"
        )
        if any(not callable(getattr(contact_port, name, None)) for name in required):
            raise TypeError("contact_port does not implement the BP11 durable contract")
        require_operator_capacity(operator_capacity)
        if not callable(getattr(channel_readiness, "assert_channel_ready", None)) or not callable(getattr(channel_readiness, "assert_recipient_configured", None)):
            raise TypeError("channel_readiness must implement channel and recipient readiness")
        self._channel_readiness = channel_readiness
        self._authorization = authorization
        self._principal_id = principal_id
        self._port = contact_port
        self._operator_capacity = operator_capacity

    def _require(self, credential: str, action: str, resource: str) -> Any:
        if not isinstance(credential, str) or not credential.strip():
            raise ContactIntakeError("an authenticated operator credential is required")
        decision = self._authorization.decide(
            credential,
            action=action,
            resource=resource,
            purpose="police_workflow",
            expected_principal_id=self._principal_id,
            expected_principal_kind=PrincipalKind.OFFICER,
        )
        if not getattr(decision, "allowed", False):
            raise PermissionError(f"not authorised for {action}")
        return decision

    @staticmethod
    def _actor_ref(value: str, decision: Any) -> str:
        actor = PostgresContactIntake._text(value, "actor_ref", 200)
        match = re.fullmatch(r"officer-person:([1-9][0-9]*)", actor)
        active_person_id = getattr(decision, "active_person_id", None)
        if match is None or active_person_id is None or int(match.group(1)) != active_person_id:
            raise ContactIntakeError("actor_ref must match the authenticated active officer")
        return actor

    @staticmethod
    def _text(value: str, field: str, maximum: int = 1000) -> str:
        if not isinstance(value, str) or not value.strip() or len(value) > maximum:
            raise ContactIntakeError(f"{field} must be non-empty text of at most {maximum} characters")
        return value.strip()

    @staticmethod
    def _tick(value: int) -> int:
        if type(value) is not int or value < 0:
            raise ContactIntakeError("effective simulation tick must be a non-negative integer")
        return value

    @staticmethod
    def _key(value: str) -> str:
        if not isinstance(value, str) or not _IDEMPOTENCY.fullmatch(value):
            raise ContactIntakeError("a valid idempotency key is required")
        return value

    @staticmethod
    def _contact_id(value: UUID) -> UUID:
        if not isinstance(value, UUID):
            raise ContactIntakeError("a contact UUID is required")
        return value

    @staticmethod
    def _fingerprint(payload: dict[str, Any]) -> str:
        encoded = json.dumps(payload, sort_keys=True, separators=(",", ":"), default=str)
        return hashlib.sha256(encoded.encode("utf-8")).hexdigest()

    def read_contact(
        self, credential: str, contact_id: UUID, *,
        effective_tick: int, idempotency_key: str,
    ) -> dict:
        contact_id = self._contact_id(contact_id)
        decision = self._require(
            credential, "bp11.contact.read", f"contact:{contact_id}"
        )
        actor_ref = self._actor_ref(
            f"officer-person:{getattr(decision, 'active_person_id', '')}", decision
        )
        record = self._port.read_contact(
            contact_id, actor_ref=actor_ref, purpose="police_workflow",
            effective_tick=self._tick(effective_tick),
            idempotency_key=self._key(idempotency_key),
        )
        if not isinstance(record, dict):
            raise ContactIntakeError("contact reader returned an invalid record")
        return redact_record(
            record, credential=credential, resource=f"contact:{contact_id}",
            purpose="police_workflow", authorization=self._authorization,
            field_rules=_CONTACT_FIELD_RULES,
        )

    def list_queue(
        self, credential: str, *, effective_tick: int,
        idempotency_key: str, limit: int = 25,
    ) -> list[dict]:
        if type(limit) is not int or not 1 <= limit <= 100:
            raise ContactIntakeError("contact queue limit must be from 1 to 100")
        decision = self._require(
            credential, "bp11.contact.queue.read", "contact-queue"
        )
        actor_ref = self._actor_ref(
            f"officer-person:{getattr(decision, 'active_person_id', '')}", decision
        )
        records = self._port.list_contact_queue(
            actor_ref=actor_ref, purpose="police_workflow",
            effective_tick=self._tick(effective_tick),
            idempotency_key=self._key(idempotency_key), limit=limit,
        )
        if not isinstance(records, list):
            raise ContactIntakeError("contact queue reader returned an invalid result")
        return [
            redact_record(
                record, credential=credential,
                resource=f"contact:{record.get('contact_id', 'unknown')}",
                purpose="police_workflow", authorization=self._authorization,
                field_rules=_CONTACT_FIELD_RULES,
            )
            for record in records if isinstance(record, dict)
        ]

    def link_person_caller(
        self, credential: str, contact_id: UUID, *, person_id: int,
        effective_tick: int, reason: str, idempotency_key: str,
    ) -> dict:
        """Attach an existing BP03 person identity without creating/promoting anyone."""
        contact_id = self._contact_id(contact_id)
        if type(person_id) is not int or person_id < 1:
            raise ContactIntakeError("person_id must be an existing positive BP03 identity")
        reason = self._text(reason, "reason", 500)
        decision = self._require(
            credential, "bp11.contact.link_person_caller", f"contact:{contact_id}"
        )
        actor_ref = self._actor_ref(
            f"officer-person:{getattr(decision, 'active_person_id', '')}", decision
        )
        tick = self._tick(effective_tick)
        assert_operator_action_available(
            self._operator_capacity, actor_ref=actor_ref,
            action_code="contact.link_person_caller", effective_tick=tick,
        )
        writer = getattr(self._port, "link_person_caller", None)
        if not callable(writer):
            raise ContactIntakeError("BP11 contact port does not support BP03 person references")
        result = writer(
            contact_id, person_id=person_id, actor_ref=actor_ref,
            effective_tick=tick, reason=reason, idempotency_key=self._key(idempotency_key),
        )
        if not isinstance(result, dict) or result.get("contact_id") != contact_id:
            raise ContactIntakeError("BP03 person caller link returned an invalid contact")
        if result.get("person_id") != person_id:
            raise ContactIntakeError("BP03 person caller link returned an invalid person")
        return result

    def link_business_caller(
        self, credential: str, contact_id: UUID, *, business_id: str,
        effective_tick: int, reason: str, idempotency_key: str,
    ) -> dict:
        """Attach an existing BP04 business identity without creating a person."""
        contact_id = self._contact_id(contact_id)
        business_id = self._text(business_id, "business_id", 200)
        reason = self._text(reason, "reason", 500)
        decision = self._require(
            credential, "bp11.contact.link_business_caller", f"contact:{contact_id}"
        )
        actor_ref = self._actor_ref(
            f"officer-person:{getattr(decision, 'active_person_id', '')}", decision
        )
        tick = self._tick(effective_tick)
        assert_operator_action_available(
            self._operator_capacity, actor_ref=actor_ref,
            action_code="contact.link_business_caller", effective_tick=tick,
        )
        writer = getattr(self._port, "link_business_caller", None)
        if not callable(writer):
            raise ContactIntakeError("BP11 contact port does not support BP04 business references")
        result = writer(
            contact_id, business_id=business_id, actor_ref=actor_ref,
            effective_tick=tick, reason=reason, idempotency_key=self._key(idempotency_key),
        )
        if not isinstance(result, dict) or result.get("contact_id") != contact_id:
            raise ContactIntakeError("BP04 business caller link returned an invalid contact")
        if result.get("business_id") != business_id:
            raise ContactIntakeError("BP04 business caller link returned an invalid business")
        return result

    def record_test_traffic_disposition(
        self, credential: str, contact_id: UUID, *, source_ref: str,
        reason: str, effective_tick: int, idempotency_key: str,
    ) -> dict:
        """Correct a misclassified test contact without erasing its original history."""
        contact_id = self._contact_id(contact_id)
        source_ref = self._text(source_ref, "source_ref", 200)
        reason = self._text(reason, "reason", 500)
        decision = self._require(
            credential, "bp11.contact.test_traffic.disposition", f"contact:{contact_id}"
        )
        actor_ref = self._actor_ref(
            f"officer-person:{getattr(decision, 'active_person_id', '')}", decision
        )
        tick = self._tick(effective_tick)
        assert_operator_action_available(
            self._operator_capacity, actor_ref=actor_ref,
            action_code="contact.test_traffic.disposition", effective_tick=tick,
        )
        writer = getattr(self._port, "record_test_traffic_disposition", None)
        if not callable(writer):
            raise ContactIntakeError("BP11 contact port does not support test-traffic correction")
        result = writer(
            contact_id, actor_ref=actor_ref, effective_tick=tick,
            reason=reason, source_ref=source_ref,
            idempotency_key=self._key(idempotency_key),
        )
        if not isinstance(result, dict) or result.get("contact_id") != contact_id:
            raise ContactIntakeError("BP11 test-traffic correction returned an invalid contact")
        if result.get("disposition_code") != "confirmed_test_traffic":
            raise ContactIntakeError("BP11 test-traffic correction returned an invalid disposition")
        return result

    def receive(
        self,
        credential: str,
        *,
        channel: str,
        source_ref: str,
        received_tick: int,
        idempotency_key: str,
        actor_ref: str,
        caller_ref: str | None = None,
        caller_claim: str | None = None,
        anonymous: bool = False,
        callback_ref: str | None = None,
        raw_location: str | None = None,
        location_confidence: str = "unresolved",
        canonical_location_ref: str | None = None,
        body_text: str | None = None,
        language_code: str | None = None,
        accessibility_need: str | None = None,
        test_contact: bool = False,
    ) -> dict:
        """Record receipt only; answering, triage and dispatch are separate."""
        if channel not in CONTACT_CHANNELS:
            raise ContactIntakeError("contact channel is not configured in the BP11 channel catalogue")
        source_ref = self._text(source_ref, "source_ref", 200)
        tick = self._tick(received_tick)
        key = self._key(idempotency_key)
        if type(anonymous) is not bool or type(test_contact) is not bool:
            raise ContactIntakeError("anonymous and test_contact must be booleans")
        if anonymous and caller_ref is not None:
            raise ContactIntakeError("an anonymous contact cannot assert a verified caller reference")
        if caller_ref is not None:
            caller_ref = self._text(caller_ref, "caller_ref", 200)
        if caller_claim is not None:
            caller_claim = self._text(caller_claim, "caller_claim", 300)
        if callback_ref is not None:
            callback_ref = self._text(callback_ref, "callback_ref", 200)
        if raw_location is not None:
            raw_location = self._text(raw_location, "raw_location", 1000)
        if location_confidence not in LOCATION_CONFIDENCE:
            raise ContactIntakeError("unknown location confidence")
        if location_confidence == "canonical_exact" and not canonical_location_ref:
            raise ContactIntakeError("canonical_exact requires an existing canonical location reference")
        if canonical_location_ref is not None:
            canonical_location_ref = self._text(canonical_location_ref, "canonical_location_ref", 200)
        if body_text is not None:
            body_text = self._text(body_text, "body_text", 4000)
        if language_code is not None:
            language_code = self._text(language_code, "language_code", 35)
        if accessibility_need is not None:
            accessibility_need = self._text(accessibility_need, "accessibility_need", 300)

        payload = {
            "channel": channel,
            "source_ref": source_ref,
            "received_tick": tick,
            "idempotency_key": key,
            "actor_ref": self._text(actor_ref, "actor_ref", 200),
            "caller_ref": caller_ref,
            "caller_claim": caller_claim,
            "anonymous": anonymous,
            "callback_ref": callback_ref,
            "raw_location": raw_location,
            "location_confidence": location_confidence,
            "canonical_location_ref": canonical_location_ref,
            "body_text": body_text,
            "language_code": language_code,
            "accessibility_need": accessibility_need,
            "test_contact": test_contact,
            "content_mode": "text_only",
        }
        decision = self._require(credential, "bp11.contact.receive", f"contact-source:{source_ref}")
        payload["actor_ref"] = self._actor_ref(actor_ref, decision)
        assert_operator_action_available(
            self._operator_capacity, actor_ref=payload["actor_ref"],
            action_code="contact.receive", effective_tick=tick,
        )
        if not self._channel_readiness.assert_channel_ready(
            channel, actor_ref=payload["actor_ref"], effective_tick=tick
        ):
            raise ContactIntakeError("BP09 has no operational public channel for this contact")
        payload["command_fingerprint"] = self._fingerprint(payload)
        result = self._port.create_contact(**payload)
        if not isinstance(result, dict) or not result.get("contact_id"):
            raise ContactIntakeError("durable contact port returned no canonical contact identity")
        return result

    def queue(
        self, credential: str, contact_id: UUID, *, actor_ref: str,
        effective_tick: int, reason: str, idempotency_key: str,
    ) -> dict:
        return self._transition(
            credential, contact_id, action="bp11.contact.queue",
            event_type="ContactQueued", expected_state="received",
            actor_ref=actor_ref, effective_tick=effective_tick, reason=reason,
            idempotency_key=idempotency_key,
        )

    def answer(
        self, credential: str, contact_id: UUID, *, actor_ref: str,
        console_ref: str, effective_tick: int, idempotency_key: str,
    ) -> dict:
        return self._transition(
            credential, contact_id, action="bp11.contact.answer",
            event_type="ContactAnswered", expected_state="queued",
            actor_ref=actor_ref, effective_tick=effective_tick,
            reason="operator_answered", idempotency_key=idempotency_key,
            attributes={"console_ref": self._text(console_ref, "console_ref", 200)},
        )

    def transfer(
        self, credential: str, contact_id: UUID, *, actor_ref: str,
        recipient_ref: str, effective_tick: int, reason: str,
        idempotency_key: str, expected_state: str = "answered",
        fallback_primary_console_ref: str | None = None,
        fallback_console_ref: str | None = None,
    ) -> dict:
        if expected_state not in {"answered", "assessed"}:
            raise ContactIntakeError("transfer must start from an answered or assessed contact")
        attributes = {
            "recipient_ref": self._text(recipient_ref, "recipient_ref", 200),
            "responsibility_retained_until_acknowledged": True,
        }
        if (fallback_primary_console_ref is None) != (fallback_console_ref is None):
            raise ContactIntakeError("fallback transfer requires both primary and fallback console references")
        if fallback_primary_console_ref is not None:
            primary_ref = self._text(fallback_primary_console_ref, "fallback_primary_console_ref", 200)
            fallback_ref = self._text(fallback_console_ref, "fallback_console_ref", 200)
            checker = getattr(self._channel_readiness, "assert_fallback_console_mapping_ready", None)
            if not callable(checker) or not checker(
                primary_ref, fallback_ref, actor_ref=actor_ref,
                effective_tick=self._tick(effective_tick),
            ):
                raise ContactIntakeError("BP09 exact fallback console mapping is not ready")
            attributes["primary_console_ref"] = primary_ref
            attributes["fallback_console_ref"] = fallback_ref
        return self._transition(
            credential, contact_id, action="bp11.contact.transfer",
            event_type="ContactTransferRequested", expected_state=expected_state,
            actor_ref=actor_ref, effective_tick=effective_tick, reason=reason,
            idempotency_key=idempotency_key, attributes=attributes,
        )

    def acknowledge_transfer(
        self, credential: str, contact_id: UUID, *, actor_ref: str,
        effective_tick: int, idempotency_key: str,
    ) -> dict:
        return self._transition(
            credential, contact_id, action="bp11.contact.transfer.acknowledge",
            event_type="ContactTransferAcknowledged", expected_state="transfer_pending",
            actor_ref=actor_ref, effective_tick=effective_tick,
            reason="recipient_acknowledged", idempotency_key=idempotency_key,
        )

    def assess(
        self, credential: str, contact_id: UUID, *, actor_ref: str,
        priority: int, category_code: str, rationale: str,
        policy_version: str, effective_tick: int, idempotency_key: str,
    ) -> dict:
        if type(priority) is not int or priority not in PRIORITIES:
            raise ContactIntakeError("priority must be configured P1–P5")
        return self._transition(
            credential, contact_id, action="bp11.contact.assess",
            event_type="CallAssessed", expected_state="answered",
            actor_ref=actor_ref, effective_tick=effective_tick,
            reason=rationale, idempotency_key=idempotency_key,
            attributes={
                "priority": priority,
                "category_code": self._text(category_code, "category_code", 80),
                "policy_version": self._text(policy_version, "policy_version", 80),
                "assessment_is_provisional": True,
            },
        )

    def record_callback_attempt(
        self, credential: str, contact_id: UUID, *, callback_ref: str,
        outcome: str, source_ref: str, reason: str, effective_tick: int,
        idempotency_key: str,
    ) -> dict:
        contact_id = self._contact_id(contact_id)
        if outcome not in {"connected", "no_answer", "busy", "failed", "invalid", "declined"}:
            raise ContactIntakeError("unsupported callback outcome")
        callback_ref = self._text(callback_ref, "callback_ref", 200)
        source_ref = self._text(source_ref, "source_ref", 200)
        reason = self._text(reason, "reason", 500)
        decision = self._require(
            credential, "bp11.contact.callback.record", f"contact:{contact_id}"
        )
        actor_ref = self._actor_ref(
            f"officer-person:{getattr(decision, 'active_person_id', '')}", decision
        )
        tick = self._tick(effective_tick)
        assert_operator_action_available(
            self._operator_capacity, actor_ref=actor_ref,
            action_code="contact.callback", effective_tick=tick,
        )
        return self._port.record_callback_attempt(
            contact_id, callback_ref=callback_ref, actor_ref=actor_ref,
            outcome=outcome, source_ref=source_ref, reason=reason,
            effective_tick=tick, idempotency_key=self._key(idempotency_key),
        )

    def correct_location(
        self, credential: str, contact_id: UUID, *, actor_ref: str,
        raw_location: str, confidence: str, canonical_location_ref: str | None,
        reason: str, effective_tick: int, idempotency_key: str,
    ) -> dict:
        contact_id = self._contact_id(contact_id)
        if confidence not in LOCATION_CONFIDENCE:
            raise ContactIntakeError("unknown location confidence")
        if confidence == "canonical_exact" and not canonical_location_ref:
            raise ContactIntakeError("canonical_exact requires a canonical location reference")
        payload = {
            "actor_ref": self._text(actor_ref, "actor_ref", 200),
            "raw_location": self._text(raw_location, "raw_location", 1000),
            "confidence": confidence,
            "canonical_location_ref": (
                self._text(canonical_location_ref, "canonical_location_ref", 200)
                if canonical_location_ref else None
            ),
            "reason": self._text(reason, "reason", 500),
            "effective_tick": self._tick(effective_tick),
            "idempotency_key": self._key(idempotency_key),
        }
        decision = self._require(credential, "bp11.contact.location.correct", f"contact:{contact_id}")
        payload["actor_ref"] = self._actor_ref(actor_ref, decision)
        assert_operator_action_available(
            self._operator_capacity, actor_ref=payload["actor_ref"],
            action_code="contact.location.correct", effective_tick=payload["effective_tick"],
        )
        return self._port.correct_contact_location(contact_id, **payload)

    def _transition(
        self, credential: str, contact_id: UUID, *, action: str,
        event_type: str, expected_state: str, actor_ref: str,
        effective_tick: int, reason: str, idempotency_key: str,
        attributes: dict[str, Any] | None = None,
    ) -> dict:
        contact_id = self._contact_id(contact_id)
        payload = {
            "event_type": event_type,
            "expected_state": expected_state,
            "actor_ref": self._text(actor_ref, "actor_ref", 200),
            "effective_tick": self._tick(effective_tick),
            "reason": self._text(reason, "reason", 500),
            "idempotency_key": self._key(idempotency_key),
            "attributes": attributes or {},
        }
        decision = self._require(credential, action, f"contact:{contact_id}")
        payload["actor_ref"] = self._actor_ref(actor_ref, decision)
        assert_operator_action_available(
            self._operator_capacity, actor_ref=payload["actor_ref"],
            action_code=action, effective_tick=payload["effective_tick"],
        )
        if event_type == "ContactTransferRequested":
            recipient_ref = payload["attributes"].get("recipient_ref")
            if not isinstance(recipient_ref, str) or not re.fullmatch(
                r"officer-person:[1-9][0-9]*", recipient_ref
            ):
                raise ContactIntakeError("contact transfer requires a registered NPC operator recipient")
            if not self._channel_readiness.assert_recipient_configured(
                recipient_ref, actor_ref=payload["actor_ref"],
                effective_tick=payload["effective_tick"],
            ):
                raise ContactIntakeError("BP09 has no enabled recipient for this contact transfer")
        return self._port.transition_contact(contact_id, **payload)
