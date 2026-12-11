"""BP11 text-only communications record commands.

No audio, waveform, codec or bodycam payload is accepted. Corrections and
exports are append-only/audited by the durable records port; retention belongs
to BP38/BP39 and this module never deletes records.
"""
from __future__ import annotations

import re
from typing import Any
from uuid import UUID

from runtime.security import PrincipalKind
from runtime.redaction import FieldAccessRule, redact_record
from runtime.bp11_readiness_contracts import assert_operator_action_available, require_operator_capacity


_TEXT_KINDS = frozenset({
    "caller_supplied_text", "exact_quote", "operator_summary",
    "radio_message", "machine_transcript", "external_transcript",
})
_SPEAKER_CONFIDENCE = frozenset({"identified", "claimed", "uncertain", "unknown"})
_EXPORT_FORMATS = frozenset({"plain_text", "json"})
_KEY = re.compile(r"^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$")


class TextRecordError(RuntimeError):
    """A BP11 text-record command was invalid or unauthorised."""


_TEXT_RECORD_METADATA_FIELDS = (
    "text_record_id", "version", "source_ref", "source_type", "text_kind",
    "speaker_confidence", "language_code", "access_class", "created_tick",
    "content_mode", "exported", "export_format", "recipient_ref", "purpose",
)


class PostgresTextRecords:
    """Authorised text-record commands over an append-only BP38/BP39 port.

    Read, export and retention requests carry actor, purpose, simulation tick
    and idempotency provenance. The database port owns durable history.
    """

    def __init__(
        self, authorization: Any, principal_id: UUID, records_port: Any, *,
        operator_capacity: Any,
    ):
        if not callable(getattr(authorization, "decide", None)):
            raise TypeError("authorization must provide decide")
        if not isinstance(principal_id, UUID):
            raise TypeError("principal_id must be a UUID")
        required = (
            "create_text_record", "correct_text_record", "read_text_record",
            "export_text_record", "get_retention_status", "record_text_capture_gap",
        )
        if any(not callable(getattr(records_port, name, None)) for name in required):
            raise TypeError("records_port does not implement the BP11 text-record contract")
        require_operator_capacity(operator_capacity)
        self._authorization = authorization
        self._principal_id = principal_id
        self._port = records_port
        self._operator_capacity = operator_capacity

    @staticmethod
    def _source_resource(source_ref: str) -> str:
        source = PostgresTextRecords._text(source_ref, "source_ref", 200)
        return source if source.startswith("source:") else f"source:{source}"

    def _require_source_access(self, credential: str, record: dict) -> None:
        if not isinstance(record, dict):
            raise TextRecordError("text-record source metadata is unavailable")
        self._require(credential, "read", self._source_resource(record.get("source_ref")))
        speaker_ref = record.get("speaker_ref")
        if speaker_ref:
            self._require(credential, "read", self._text(speaker_ref, "speaker_ref", 200))
    def _require(self, credential: str, action: str, resource: str) -> Any:
        if not isinstance(credential, str) or not credential.strip():
            raise TextRecordError("an authenticated operator credential is required")
        decision = self._authorization.decide(
            credential, action=action, resource=resource,
            purpose="police_workflow", expected_principal_id=self._principal_id,
            expected_principal_kind=PrincipalKind.OFFICER,
        )
        if not getattr(decision, "allowed", False):
            raise PermissionError(f"not authorised for {action}")
        return decision

    @staticmethod
    def _actor_ref(value: str, decision: Any) -> str:
        actor = PostgresTextRecords._text(value, "actor_ref", 200)
        match = re.fullmatch(r"officer-person:([1-9][0-9]*)", actor)
        active_person_id = getattr(decision, "active_person_id", None)
        if match is None or active_person_id is None or int(match.group(1)) != active_person_id:
            raise TextRecordError("actor_ref must match the authenticated active officer")
        return actor

    @staticmethod
    def _decision_actor(decision: Any) -> str:
        return PostgresTextRecords._actor_ref(
            f"officer-person:{getattr(decision, 'active_person_id', '')}", decision
        )

    @staticmethod
    def _text(value: str, name: str, maximum: int = 2000) -> str:
        if not isinstance(value, str) or not value.strip() or len(value) > maximum:
            raise TextRecordError(f"{name} must be non-empty text of at most {maximum} characters")
        return value.strip()

    @staticmethod
    def _tick(value: int) -> int:
        if type(value) is not int or value < 0:
            raise TextRecordError("effective simulation tick must be a non-negative integer")
        return value

    @staticmethod
    def _key(value: str) -> str:
        if not isinstance(value, str) or not _KEY.fullmatch(value):
            raise TextRecordError("a valid idempotency key is required")
        return value

    @staticmethod
    def _uuid(value: UUID) -> UUID:
        if not isinstance(value, UUID):
            raise TextRecordError("a text-record UUID is required")
        return value

    def create(
        self, credential: str, *, source_ref: str, source_type: str,
        text_kind: str, content_text: str, actor_ref: str,
        effective_tick: int, idempotency_key: str,
        speaker_ref: str | None = None, speaker_claim: str | None = None,
        speaker_confidence: str = "unknown", language_code: str | None = None,
        access_class: str = "operational",
    ) -> dict:
        if text_kind not in _TEXT_KINDS:
            raise TextRecordError("unsupported text-record kind")
        if speaker_confidence not in _SPEAKER_CONFIDENCE:
            raise TextRecordError("unsupported speaker confidence")
        payload = {
            "source_ref": self._text(source_ref, "source_ref", 200),
            "source_type": self._text(source_type, "source_type", 80),
            "text_kind": text_kind,
            "content_text": self._text(content_text, "content_text", 8000),
            "actor_ref": self._text(actor_ref, "actor_ref", 200),
            "effective_tick": self._tick(effective_tick),
            "idempotency_key": self._key(idempotency_key),
            "speaker_ref": self._text(speaker_ref, "speaker_ref", 200) if speaker_ref else None,
            "speaker_claim": self._text(speaker_claim, "speaker_claim", 300) if speaker_claim else None,
            "speaker_confidence": speaker_confidence,
            "language_code": self._text(language_code, "language_code", 35) if language_code else None,
            "access_class": self._text(access_class, "access_class", 80),
            "content_mode": "text_only",
            "audio_payload": None,
        }
        decision = self._require(credential, "bp11.text_record.create", self._source_resource(payload["source_ref"]))
        payload["actor_ref"] = self._actor_ref(payload["actor_ref"], decision)
        assert_operator_action_available(
            self._operator_capacity, actor_ref=payload["actor_ref"],
            action_code="text_record.create", effective_tick=payload["effective_tick"],
        )
        result = self._port.create_text_record(**payload)
        if not isinstance(result, dict) or not result.get("text_record_id"):
            raise TextRecordError("durable text-record port returned no canonical identity")
        return result

    def record_capture_gap(
        self, credential: str, *, source_ref: str, source_type: str,
        gap_kind: str, start_tick: int, end_tick: int | None,
        actor_ref: str, reason: str, effective_tick: int,
        idempotency_key: str,
    ) -> dict:
        """Record missing text evidence explicitly; never invent the missing content."""
        allowed_gaps = {
            "capture_failed", "capture_started_late",
            "missing_interval", "source_unavailable",
        }
        if gap_kind not in allowed_gaps:
            raise TextRecordError("unsupported text capture gap kind")
        if type(start_tick) is not int or start_tick < 0:
            raise TextRecordError("start_tick must be a non-negative integer")
        if end_tick is not None and (type(end_tick) is not int or end_tick < start_tick):
            raise TextRecordError("end_tick must be at or after start_tick")
        if gap_kind == "missing_interval" and end_tick is None:
            raise TextRecordError("missing_interval requires an explicit end_tick")
        tick = self._tick(effective_tick)
        if start_tick > tick or (end_tick is not None and end_tick > tick):
            raise TextRecordError("capture gap cannot extend beyond the current effective tick")
        payload = {
            "source_ref": self._text(source_ref, "source_ref", 200),
            "source_type": self._text(source_type, "source_type", 80),
            "gap_kind": gap_kind, "start_tick": start_tick, "end_tick": end_tick,
            "actor_ref": self._text(actor_ref, "actor_ref", 200),
            "reason": self._text(reason, "reason", 500),
            "effective_tick": tick, "idempotency_key": self._key(idempotency_key),
        }
        decision = self._require(
            credential, "bp11.text_record.gap.record", self._source_resource(payload["source_ref"])
        )
        payload["actor_ref"] = self._actor_ref(payload["actor_ref"], decision)
        assert_operator_action_available(
            self._operator_capacity, actor_ref=payload["actor_ref"],
            action_code="text_record.gap.record", effective_tick=tick,
        )
        result = self._port.record_text_capture_gap(**payload)
        if not isinstance(result, dict) or not result.get("gap_id"):
            raise TextRecordError("text capture gap writer returned no canonical gap identity")
        if result.get("gap_kind") != gap_kind:
            raise TextRecordError("text capture gap writer returned an invalid gap kind")
        return result

    def correct(
        self, credential: str, record_id: UUID, *, corrected_text: str,
        editor_ref: str, reason: str, effective_tick: int,
        idempotency_key: str,
    ) -> dict:
        record_id = self._uuid(record_id)
        payload = {
            "corrected_text": self._text(corrected_text, "corrected_text", 8000),
            "editor_ref": self._text(editor_ref, "editor_ref", 200),
            "reason": self._text(reason, "reason", 500),
            "effective_tick": self._tick(effective_tick),
            "idempotency_key": self._key(idempotency_key),
            "preserve_prior_version": True,
        }
        decision = self._require(credential, "bp11.text_record.correct", f"text-record:{record_id}")
        payload["editor_ref"] = self._actor_ref(payload["editor_ref"], decision)
        assert_operator_action_available(
            self._operator_capacity, actor_ref=payload["editor_ref"],
            action_code="text_record.correct", effective_tick=payload["effective_tick"],
        )
        return self._port.correct_text_record(record_id, **payload)

    def _redact(self, record: dict, *, credential: str, record_id: UUID) -> dict:
        access_class = record.get("access_class")
        content_action = (
            "bp11.text_record.read"
            if access_class == "operational"
            else "bp11.text_record.read_sensitive"
        )
        rules = {
            field: FieldAccessRule(action="bp11.text_record.read")
            for field in _TEXT_RECORD_METADATA_FIELDS
        }
        rules.update({
            "content_text": FieldAccessRule(action=content_action),
            "source_ref": FieldAccessRule(action="bp11.text_record.read_sensitive"),
            "speaker_ref": FieldAccessRule(action="bp11.text_record.read_sensitive"),
            "speaker_claim": FieldAccessRule(action="bp11.text_record.read_sensitive"),
        })
        return redact_record(
            record, credential=credential, resource=f"text-record:{record_id}",
            purpose="police_workflow", authorization=self._authorization,
            field_rules=rules,
        )

    def read(
        self, credential: str, record_id: UUID, *, effective_tick: int,
        idempotency_key: str,
    ) -> dict:
        record_id = self._uuid(record_id)
        decision = self._require(credential, "bp11.text_record.read", f"text-record:{record_id}")
        result = self._port.read_text_record(
            record_id, actor_ref=self._decision_actor(decision),
            purpose="police_workflow", effective_tick=self._tick(effective_tick),
            idempotency_key=self._key(idempotency_key),
        )
        if not isinstance(result, dict):
            raise TextRecordError("text-record reader returned an invalid result")
        self._require_source_access(credential, result)
        return self._redact(result, credential=credential, record_id=record_id)

    def export(
        self, credential: str, record_id: UUID, *, purpose: str,
        recipient_ref: str, export_format: str, effective_tick: int,
        idempotency_key: str,
    ) -> dict:
        record_id = self._uuid(record_id)
        if export_format not in _EXPORT_FORMATS:
            raise TextRecordError("unsupported export format")
        payload = {
            "purpose": self._text(purpose, "purpose", 300),
            "recipient_ref": self._text(recipient_ref, "recipient_ref", 200),
            "export_format": export_format,
            "effective_tick": self._tick(effective_tick),
            "idempotency_key": self._key(idempotency_key),
        }
        decision = self._require(credential, "bp11.text_record.export", f"text-record:{record_id}")
        payload["actor_ref"] = self._decision_actor(decision)
        assert_operator_action_available(
            self._operator_capacity, actor_ref=payload["actor_ref"],
            action_code="text_record.export", effective_tick=payload["effective_tick"],
        )
        # Resolve the canonical source before invoking an exporter: a stored
        # text-record grant must not preserve access after source revocation.
        source_read = self._require(
            credential, "bp11.text_record.read", f"text-record:{record_id}"
        )
        source_record = self._port.read_text_record(
            record_id, actor_ref=self._decision_actor(source_read),
            purpose="police_workflow", effective_tick=payload["effective_tick"],
            idempotency_key=payload["idempotency_key"] + ":source-check",
        )
        self._require_source_access(credential, source_record)
        result = self._port.export_text_record(record_id, **payload)
        if not isinstance(result, dict):
            raise TextRecordError("text-record exporter returned an invalid result")
        return self._redact(result, credential=credential, record_id=record_id)

    def retention_status(
        self, credential: str, record_id: UUID, *, effective_tick: int,
        idempotency_key: str,
    ) -> dict:
        record_id = self._uuid(record_id)
        decision = self._require(
            credential, "bp11.text_record.retention.read", f"text-record:{record_id}"
        )
        result = self._port.get_retention_status(
            record_id, actor_ref=self._decision_actor(decision),
            purpose="police_workflow", effective_tick=self._tick(effective_tick),
            idempotency_key=self._key(idempotency_key),
        )
        if not isinstance(result, dict):
            raise TextRecordError("retention service returned an invalid result")
        return result
