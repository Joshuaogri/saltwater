"""BP25 durable arrest, warrant and search adapter over BP38 canonical records."""
from __future__ import annotations

from dataclasses import asdict
from hashlib import sha256
import json
from typing import Any

from runtime.bp25_arrests_warrants import (
    ActionEvent, ArrestRecord, WarrantRecord, SearchRecord,
)


class BP25StoreError(ValueError):
    """Invalid or inaccessible durable BP25 record."""


class PostgresBP25ArrestStore:
    OWNER_DOMAIN = "arrests"
    _KINDS = {
        "arrest": ("arrest.record", ArrestRecord),
        "warrant": ("warrant.record", WarrantRecord),
        "search": ("search.record", SearchRecord),
    }

    def __init__(self, record_store):
        required = ("create_record", "correct_record", "find_by_reference",
                    "list_records", "get_record")
        if any(not callable(getattr(record_store, name, None)) for name in required):
            raise BP25StoreError("BP38 record store does not support BP25 persistence")
        self._records = record_store

    @staticmethod
    def _reference(kind: str, record_id: str) -> str:
        if kind not in PostgresBP25ArrestStore._KINDS:
            raise BP25StoreError("unknown BP25 record kind")
        if not isinstance(record_id, str) or not record_id.strip():
            raise BP25StoreError("BP25 record identity is required")
        digest = sha256(record_id.strip().encode("utf-8")).hexdigest()[:32]
        return f"bp25:{kind}:{digest}"

    @staticmethod
    def _decode(kind: str, payload: dict[str, Any]):
        try:
            record_type = PostgresBP25ArrestStore._KINDS[kind][1]
            value = dict(payload)
            value["events"] = tuple(ActionEvent(**event) for event in value.get("events", ()))
            if kind == "arrest":
                value["grounds_refs"] = tuple(value["grounds_refs"])
                for field in ("safeguard_notice_refs", "safeguard_support_refs",
                              "execution_person_refs", "execution_deviations",
                              "personal_property_refs"):
                    value[field] = tuple(value.get(field, ()))
            elif kind == "warrant":
                value["scope"] = tuple(value["scope"])
                value["conditions"] = tuple(value.get("conditions", ()))
                value["execution_person_refs"] = tuple(value.get("execution_person_refs", ()))
                value["execution_deviations"] = tuple(value.get("execution_deviations", ()))
            else:
                value["scope"] = tuple(value["scope"])
                value["seized_exhibit_refs"] = tuple(value.get("seized_exhibit_refs", ()))
            return record_type(**value)
        except (KeyError, TypeError, ValueError) as exc:
            raise BP25StoreError("stored BP25 record is invalid") from exc

    @staticmethod
    def _identity(kind: str, record) -> str:
        field = {"arrest": "arrest_id", "warrant": "warrant_id", "search": "search_id"}[kind]
        value = getattr(record, field, None)
        if not isinstance(value, str) or not value.strip():
            raise BP25StoreError("BP25 record identity is invalid")
        return value

    @staticmethod
    def _tick(record) -> int:
        return max((event.tick for event in record.events), default=0)

    def _save(self, kind: str, record, *, actor_ref: str):
        identity = self._identity(kind, record)
        reference = self._reference(kind, identity)
        record_type = self._KINDS[kind][0]
        payload = json.loads(json.dumps(asdict(record), ensure_ascii=False, sort_keys=True))
        tick = self._tick(record)
        matches = self._records.find_by_reference(reference, actor_ref=actor_ref)
        if not matches:
            self._records.create_record(
                owner_domain=self.OWNER_DOMAIN, record_type=record_type,
                schema_version=1, payload=payload, references=(reference,),
                source_ref=reference, actor_ref="player",
                authorization_actor_ref=actor_ref, recorded_tick=tick,
                idempotency_key=f"bp25:create:{kind}:{sha256(identity.encode()).hexdigest()[:24]}",
            )
            return record
        latest = self._records.get_record(matches[-1].record_id, actor_ref=actor_ref)
        if latest.payload() == payload:
            return record
        self._records.correct_record(
            latest.record_id, payload=payload, references=(reference,),
            source_ref=reference, actor_ref="player",
            authorization_actor_ref=actor_ref, recorded_tick=tick,
            reason=f"BP25 {kind} {identity} progression",
            idempotency_key=f"bp25:save:{kind}:{sha256(identity.encode()).hexdigest()[:18]}:{latest.version + 1}",
        )
        return record

    def _get(self, kind: str, identity: str, *, actor_ref: str):
        reference = self._reference(kind, identity)
        matches = self._records.find_by_reference(reference, actor_ref=actor_ref)
        if not matches:
            return None
        stored = self._records.get_record(matches[-1].record_id, actor_ref=actor_ref)
        record = self._decode(kind, stored.payload())
        if self._identity(kind, record) != identity:
            raise BP25StoreError("stored BP25 identity does not match its reference")
        return record

    def _list(self, kind: str, *, actor_ref: str):
        record_type = self._KINDS[kind][0]
        rows = self._records.list_records(self.OWNER_DOMAIN, record_type, actor_ref=actor_ref)
        records = tuple(self._decode(kind, row.payload()) for row in rows)
        identities = [self._identity(kind, item) for item in records]
        if len(identities) != len(set(identities)):
            raise BP25StoreError("duplicate BP25 identities are present")
        return tuple(sorted(records, key=lambda item: (self._tick(item), self._identity(kind, item))))

    def save_arrest(self, record: ArrestRecord, *, actor_ref: str):
        if not isinstance(record, ArrestRecord):
            raise BP25StoreError("a valid BP25 ArrestRecord is required")
        return self._save("arrest", record, actor_ref=actor_ref)

    def get_arrest(self, arrest_id: str, *, actor_ref: str) -> ArrestRecord | None:
        return self._get("arrest", arrest_id, actor_ref=actor_ref)

    def list_arrests(self, *, actor_ref: str) -> tuple[ArrestRecord, ...]:
        return self._list("arrest", actor_ref=actor_ref)

    def save_warrant(self, record: WarrantRecord, *, actor_ref: str):
        if not isinstance(record, WarrantRecord):
            raise BP25StoreError("a valid BP25 WarrantRecord is required")
        return self._save("warrant", record, actor_ref=actor_ref)

    def get_warrant(self, warrant_id: str, *, actor_ref: str) -> WarrantRecord | None:
        return self._get("warrant", warrant_id, actor_ref=actor_ref)

    def list_warrants(self, *, actor_ref: str) -> tuple[WarrantRecord, ...]:
        return self._list("warrant", actor_ref=actor_ref)

    def save_search(self, record: SearchRecord, *, actor_ref: str):
        if not isinstance(record, SearchRecord):
            raise BP25StoreError("a valid BP25 SearchRecord is required")
        return self._save("search", record, actor_ref=actor_ref)

    def get_search(self, search_id: str, *, actor_ref: str) -> SearchRecord | None:
        return self._get("search", search_id, actor_ref=actor_ref)

    def list_searches(self, *, actor_ref: str) -> tuple[SearchRecord, ...]:
        return self._list("search", actor_ref=actor_ref)
