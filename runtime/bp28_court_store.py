"""Durable BP28 court-proceeding records and issued-order lookup over BP38."""

from __future__ import annotations

from dataclasses import asdict
from hashlib import sha256
import json
from typing import Any

from runtime.bp28_courts_outcomes import CourtEvent, CourtProceeding


class BP28CourtStoreError(ValueError):
    """Invalid, ambiguous or inaccessible BP28 court record."""


class PostgresBP28CourtStore:
    OWNER_DOMAIN = "courts"
    RECORD_TYPE = "court.proceeding"
    SCHEMA_VERSION = 1

    def __init__(self, record_store: Any, *, actor_ref: str = "npc-director:main"):
        required = ("create_record", "correct_record", "find_by_reference",
                    "list_records", "get_record")
        if any(not callable(getattr(record_store, name, None)) for name in required):
            raise BP28CourtStoreError("BP38 record store does not support BP28 persistence")
        if not isinstance(actor_ref, str) or not actor_ref.startswith("npc-director:"):
            raise BP28CourtStoreError("BP28 persistence requires an NPC Director actor")
        self._records = record_store
        self._actor_ref = actor_ref

    @staticmethod
    def proceeding_reference(proceeding_id: str) -> str:
        if not isinstance(proceeding_id, str) or not proceeding_id.strip():
            raise BP28CourtStoreError("proceeding identity is required")
        if len(proceeding_id.strip()) > 128:
            raise BP28CourtStoreError("proceeding identity is too long")
        return f"bp28:court-proceeding:{proceeding_id.strip()}"

    @staticmethod
    def order_reference(order_ref: str) -> str:
        if not isinstance(order_ref, str) or not order_ref.strip():
            raise BP28CourtStoreError("court order reference is required")
        if len(order_ref.strip()) > 128:
            raise BP28CourtStoreError("court order reference is too long")
        return f"bp28:court-order:{order_ref.strip()}"

    @staticmethod
    def _decode(payload: dict[str, Any]) -> CourtProceeding:
        try:
            value = dict(payload)
            value["hearing_refs"] = tuple(value.get("hearing_refs", ()))
            value["material_refs"] = tuple(value.get("material_refs", ()))
            value["rulings"] = tuple(value.get("rulings", ()))
            value["order_refs"] = tuple(value.get("order_refs", ()))
            value["events"] = tuple(
                event if isinstance(event, CourtEvent) else CourtEvent(**event)
                for event in value.get("events", ())
            )
            return CourtProceeding(**value)
        except (KeyError, TypeError, ValueError) as exc:
            raise BP28CourtStoreError("stored BP28 court proceeding is invalid") from exc

    @staticmethod
    def _payload(proceeding: CourtProceeding) -> dict[str, Any]:
        if not isinstance(proceeding, CourtProceeding):
            raise BP28CourtStoreError("a valid BP28 CourtProceeding is required")
        return json.loads(json.dumps(asdict(proceeding), ensure_ascii=False, sort_keys=True))

    def _references(self, proceeding: CourtProceeding) -> tuple[str, ...]:
        refs = {
            self.proceeding_reference(proceeding.proceeding_id),
            f"case:{proceeding.case_ref}",
            f"person:{proceeding.person_ref}",
            f"bp27:legal-filing:{proceeding.legal_filing_ref}",
        }
        refs.update(self.order_reference(ref) for ref in proceeding.order_refs)
        return tuple(sorted(refs))

    def save(self, proceeding: CourtProceeding) -> CourtProceeding:
        payload = self._payload(proceeding)
        reference = self.proceeding_reference(proceeding.proceeding_id)
        references = self._references(proceeding)
        matches = self._records.find_by_reference(reference, actor_ref=self._actor_ref)
        digest = sha256(proceeding.proceeding_id.encode("utf-8")).hexdigest()[:24]
        if not matches:
            tick = max((event.tick for event in proceeding.events), default=0)
            self._records.create_record(
                owner_domain=self.OWNER_DOMAIN,
                record_type=self.RECORD_TYPE,
                schema_version=self.SCHEMA_VERSION,
                payload=payload,
                references=references,
                source_ref=reference,
                actor_ref=self._actor_ref,
                authorization_actor_ref=self._actor_ref,
                recorded_tick=tick,
                idempotency_key=f"bp28:proceeding:{digest}:create",
            )
            return proceeding

        latest_version = max(item.version for item in matches)
        latest_candidates = [item for item in matches if item.version == latest_version]
        if len(latest_candidates) != 1:
            raise BP28CourtStoreError("BP28 proceeding has an ambiguous canonical version")
        latest = self._records.get_record(
            latest_candidates[0].record_id, actor_ref=self._actor_ref,
        )
        if latest.payload() == payload:
            return proceeding
        tick = max((event.tick for event in proceeding.events), default=0)
        self._records.correct_record(
            latest.record_id,
            payload=payload,
            references=references,
            source_ref=reference,
            actor_ref=self._actor_ref,
            authorization_actor_ref=self._actor_ref,
            recorded_tick=tick,
            reason=f"BP28 court proceeding {proceeding.proceeding_id} progression",
            idempotency_key=f"bp28:proceeding:{digest}:v{latest.version + 1}",
        )
        return proceeding

    def get(self, proceeding_id: str) -> CourtProceeding | None:
        reference = self.proceeding_reference(proceeding_id)
        matches = [
            item for item in self._records.find_by_reference(
                reference, actor_ref=self._actor_ref,
            )
            if item.owner_domain == self.OWNER_DOMAIN
            and item.record_type == self.RECORD_TYPE
            and item.schema_version == self.SCHEMA_VERSION
        ]
        if not matches:
            return None
        latest_version = max(item.version for item in matches)
        latest_candidates = [item for item in matches if item.version == latest_version]
        if len(latest_candidates) != 1:
            raise BP28CourtStoreError("BP28 proceeding has an ambiguous version head")
        record = self._records.get_record(
            latest_candidates[0].record_id, actor_ref=self._actor_ref,
        )
        proceeding = self._decode(record.payload())
        if proceeding.proceeding_id != proceeding_id.strip():
            raise BP28CourtStoreError("BP28 proceeding reference does not match its record")
        return proceeding

    def list(self) -> tuple[CourtProceeding, ...]:
        rows = self._records.list_records(
            self.OWNER_DOMAIN, self.RECORD_TYPE, actor_ref=self._actor_ref,
        )
        return tuple(self._decode(row.payload()) for row in rows)

    def resolve_order(self, order_ref: str) -> CourtProceeding | None:
        reference = self.order_reference(order_ref)
        matches = [
            item for item in self._records.find_by_reference(
                reference, actor_ref=self._actor_ref,
            )
            if item.owner_domain == self.OWNER_DOMAIN
            and item.record_type == self.RECORD_TYPE
            and item.schema_version == self.SCHEMA_VERSION
        ]
        if not matches:
            return None
        roots = {item.root_record_id for item in matches}
        if len(roots) != 1:
            raise BP28CourtStoreError("court order reference resolves to multiple BP28 proceedings")
        latest_version = max(item.version for item in matches)
        latest_candidates = [item for item in matches if item.version == latest_version]
        if len(latest_candidates) != 1:
            raise BP28CourtStoreError("court order proceeding has an ambiguous version head")
        record = self._records.get_record(
            latest_candidates[0].record_id, actor_ref=self._actor_ref,
        )
        proceeding = self._decode(record.payload())
        if order_ref.strip() not in proceeding.order_refs:
            raise BP28CourtStoreError("court order reference is not present in its BP28 proceeding")
        return proceeding
