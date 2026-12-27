"""BP26 durable custody episode adapter over BP38 canonical records."""
from __future__ import annotations

from dataclasses import asdict
from hashlib import sha256
import json
from typing import Any

from runtime.bp26_custody_detention import CustodyRecord, CustodyEvent, WelfareCheck


class BP26StoreError(ValueError):
    """Invalid or inaccessible durable BP26 custody record."""


class PostgresBP26CustodyStore:
    OWNER_DOMAIN = "custody"
    RECORD_TYPE = "custody.episode"

    def __init__(self, record_store):
        required = ("create_record", "correct_record", "find_by_reference",
                    "list_records", "get_record")
        if any(not callable(getattr(record_store, name, None)) for name in required):
            raise BP26StoreError("BP38 record store does not support BP26 persistence")
        self._records = record_store

    @staticmethod
    def _reference(custody_id: str) -> str:
        if not isinstance(custody_id, str) or not custody_id.strip():
            raise BP26StoreError("custody identity is required")
        digest = sha256(custody_id.strip().encode("utf-8")).hexdigest()[:32]
        return f"bp26:custody:{digest}"

    @staticmethod
    def _decode(payload: dict[str, Any]) -> CustodyRecord:
        try:
            value = dict(payload)
            value["checks"] = tuple(WelfareCheck(**item) for item in value.get("checks", ()))
            value["contact_refs"] = tuple(value.get("contact_refs", ()))
            value["events"] = tuple(CustodyEvent(**item) for item in value.get("events", ()))
            value["control_records"] = tuple(dict(item) for item in value.get("control_records", ()))
            return CustodyRecord(**value)
        except (KeyError, TypeError, ValueError) as exc:
            raise BP26StoreError("stored BP26 custody record is invalid") from exc

    @staticmethod
    def _tick(record: CustodyRecord) -> int:
        return max((event.tick for event in record.events), default=0)

    def save(self, record: CustodyRecord, *, actor_ref: str) -> CustodyRecord:
        if not isinstance(record, CustodyRecord):
            raise BP26StoreError("a valid BP26 CustodyRecord is required")
        reference = self._reference(record.custody_id)
        payload = json.loads(json.dumps(asdict(record), ensure_ascii=False, sort_keys=True))
        matches = self._records.find_by_reference(reference, actor_ref=actor_ref)
        if not matches:
            self._records.create_record(
                owner_domain=self.OWNER_DOMAIN, record_type=self.RECORD_TYPE,
                schema_version=1, payload=payload, references=(reference,),
                source_ref=reference, actor_ref="player",
                authorization_actor_ref=actor_ref, recorded_tick=self._tick(record),
                idempotency_key=f"bp26:create:{sha256(record.custody_id.encode()).hexdigest()[:24]}",
            )
            return record
        latest = self._records.get_record(matches[-1].record_id, actor_ref=actor_ref)
        if latest.payload() == payload:
            return record
        self._records.correct_record(
            latest.record_id, payload=payload, references=(reference,),
            source_ref=reference, actor_ref="player",
            authorization_actor_ref=actor_ref, recorded_tick=self._tick(record),
            reason=f"BP26 custody episode {record.custody_id} progression",
            idempotency_key=f"bp26:save:{sha256(record.custody_id.encode()).hexdigest()[:18]}:{latest.version + 1}",
        )
        return record

    def get(self, custody_id: str, *, actor_ref: str) -> CustodyRecord | None:
        reference = self._reference(custody_id)
        matches = self._records.find_by_reference(reference, actor_ref=actor_ref)
        if not matches:
            return None
        stored = self._records.get_record(matches[-1].record_id, actor_ref=actor_ref)
        record = self._decode(stored.payload())
        if record.custody_id != custody_id:
            raise BP26StoreError("stored BP26 identity does not match its reference")
        return record

    def list(self, *, actor_ref: str) -> tuple[CustodyRecord, ...]:
        rows = self._records.list_records(self.OWNER_DOMAIN, self.RECORD_TYPE, actor_ref=actor_ref)
        records = tuple(self._decode(row.payload()) for row in rows)
        identities = [item.custody_id for item in records]
        if len(identities) != len(set(identities)):
            raise BP26StoreError("duplicate BP26 custody identities are present")
        return tuple(sorted(records, key=lambda item: (self._tick(item), item.custody_id)))
