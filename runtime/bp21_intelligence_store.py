"""BP21 durable save/restore adapter over the BP38 canonical record store.

Reports, products and dissemination receipts remain BP21-owned payloads.
BP38 owns append-only storage/version history; BP42 authorises every operation.
"""
from __future__ import annotations

from dataclasses import asdict
from hashlib import sha256
from typing import Any
from uuid import UUID

from runtime.bp21_intelligence import (
    Evaluation, Hypothesis, IntelligenceEvent, IntelligenceItem,
    IntelligenceProduct, Dissemination, IntelligenceError,
)


class BP21StoreError(ValueError):
    """Invalid or inaccessible durable intelligence record."""


class PostgresBP21IntelligenceStore:
    OWNER_DOMAIN = "investigations"
    ITEM_TYPE = "intelligence.report"
    PRODUCT_TYPE = "intelligence.product"
    DISSEMINATION_TYPE = "intelligence.dissemination"

    def __init__(self, record_store):
        required = ("create_record", "correct_record", "find_by_reference",
                    "list_records", "get_record")
        if any(not callable(getattr(record_store, name, None)) for name in required):
            raise BP21StoreError("BP38 record store does not support BP21 persistence")
        self._records = record_store

    @staticmethod
    def _reference(kind: str, identifier: str) -> str:
        digest = sha256(identifier.encode("utf-8")).hexdigest()[:32]
        return f"bp21:{kind}:{digest}"

    @staticmethod
    def _decode_item(payload: dict[str, Any]) -> IntelligenceItem:
        try:
            return IntelligenceItem(
                item_id=payload["item_id"], source_ref=payload["source_ref"],
                source_type=payload["source_type"], origin_ref=payload.get("origin_ref"),
                received_tick=payload["received_tick"], information=payload["information"],
                handling=payload["handling"], state=payload["state"],
                evaluations=tuple(Evaluation(**value) for value in payload.get("evaluations", ())),
                linked_refs=tuple(payload.get("linked_refs", ())),
                events=tuple(IntelligenceEvent(**value) for value in payload.get("events", ())),
                source_limitations=payload.get("source_limitations", "Not provided"),
            )
        except (KeyError, TypeError, ValueError) as exc:
            raise BP21StoreError("stored intelligence report is invalid") from exc

    @staticmethod
    def _decode_product(payload: dict[str, Any]) -> IntelligenceProduct:
        try:
            return IntelligenceProduct(
                product_id=payload["product_id"], title=payload["title"],
                scope=payload["scope"], cutoff_tick=payload["cutoff_tick"],
                item_refs=tuple(payload["item_refs"]),
                hypotheses=tuple(Hypothesis(**value) for value in payload["hypotheses"]),
                gaps=payload["gaps"], limitations=payload["limitations"],
                actor_ref=payload["actor_ref"], created_tick=payload["created_tick"],
                events=tuple(IntelligenceEvent(**value) for value in payload.get("events", ())),
                source_versions=tuple(payload.get("source_versions", ())),
                source_origin_refs=tuple(payload.get("source_origin_refs", ())),
                duplicate_origin_refs=tuple(payload.get("duplicate_origin_refs", ())),
                contradictions=payload.get("contradictions", "Not recorded"),
            )
        except (KeyError, TypeError, ValueError) as exc:
            raise BP21StoreError("stored intelligence product is invalid") from exc

    @staticmethod
    def _decode_dissemination(payload: dict[str, Any]) -> Dissemination:
        try:
            return Dissemination(**payload)
        except (TypeError, ValueError) as exc:
            raise BP21StoreError("stored intelligence dissemination is invalid") from exc

    @staticmethod
    def _tick(value: Any) -> int:
        ticks = [value.received_tick] if isinstance(value, IntelligenceItem) else []
        if isinstance(value, IntelligenceItem):
            ticks.extend(event.tick for event in value.events)
        elif isinstance(value, IntelligenceProduct):
            ticks = [value.created_tick, *(event.tick for event in value.events)]
        elif isinstance(value, Dissemination):
            ticks = [value.tick]
        else:
            raise BP21StoreError("unsupported BP21 record type")
        return max(ticks)

    def _save(self, *, record_type: str, kind: str, identifier: str,
              value: Any, actor_ref: str):
        reference = self._reference(kind, identifier)
        payload = asdict(value)
        tick = self._tick(value)
        matches = self._records.find_by_reference(reference, actor_ref=actor_ref)
        if not matches:
            self._records.create_record(
                owner_domain=self.OWNER_DOMAIN, record_type=record_type,
                schema_version=1, payload=payload, references=(reference,),
                source_ref=reference, actor_ref="player",
                authorization_actor_ref=actor_ref, recorded_tick=tick,
                idempotency_key=f"bp21:create:{kind}:{sha256(identifier.encode()).hexdigest()[:24]}",
            )
            return value
        latest = self._records.get_record(matches[-1].record_id, actor_ref=actor_ref)
        if latest.payload() == payload:
            return value
        self._records.correct_record(
            latest.record_id, payload=payload, references=(reference,),
            source_ref=reference, actor_ref="player",
            authorization_actor_ref=actor_ref, recorded_tick=tick,
            reason=f"BP21 {kind} update",
            idempotency_key=f"bp21:save:{kind}:{sha256(identifier.encode()).hexdigest()[:20]}:{latest.version + 1}",
        )
        return value

    def save_item(self, item: IntelligenceItem, *, actor_ref: str):
        if not isinstance(item, IntelligenceItem):
            raise BP21StoreError("a valid intelligence report is required")
        return self._save(record_type=self.ITEM_TYPE, kind="report",
                          identifier=item.item_id, value=item, actor_ref=actor_ref)

    def save_product(self, product: IntelligenceProduct, *, actor_ref: str):
        if not isinstance(product, IntelligenceProduct):
            raise BP21StoreError("a valid intelligence product is required")
        return self._save(record_type=self.PRODUCT_TYPE, kind="product",
                          identifier=product.product_id, value=product, actor_ref=actor_ref)

    def save_dissemination(self, record: Dissemination, *, actor_ref: str):
        if not isinstance(record, Dissemination):
            raise BP21StoreError("a valid dissemination receipt is required")
        return self._save(record_type=self.DISSEMINATION_TYPE, kind="dissemination",
                          identifier=record.dissemination_id, value=record, actor_ref=actor_ref)

    def _get(self, kind: str, identifier: str, actor_ref: str, decoder):
        matches = self._records.find_by_reference(
            self._reference(kind, identifier), actor_ref=actor_ref
        )
        if not matches:
            return None
        record = self._records.get_record(matches[-1].record_id, actor_ref=actor_ref)
        value = decoder(record.payload())
        expected = getattr(value, {
            "report": "item_id", "product": "product_id",
            "dissemination": "dissemination_id",
        }[kind])
        if expected != identifier:
            raise BP21StoreError("stored BP21 reference does not match its identifier")
        return value

    def get_item(self, item_id: str, *, actor_ref: str):
        return self._get("report", item_id, actor_ref, self._decode_item)

    def item_version_ref(self, item_id: str, *, actor_ref: str) -> str:
        matches = self._records.find_by_reference(
            self._reference("report", item_id), actor_ref=actor_ref
        )
        if not matches:
            raise BP21StoreError("source intelligence report is unavailable")
        record = self._records.get_record(matches[-1].record_id, actor_ref=actor_ref)
        if self._decode_item(record.payload()).item_id != item_id:
            raise BP21StoreError("stored BP21 source identity does not match")
        return f"{record.record_id}:{record.version}"

    def get_item_version(self, version_ref: str, *, actor_ref: str):
        try:
            record_id_text, version_text = version_ref.rsplit(":", 1)
            record_id, version = UUID(record_id_text), int(version_text)
        except (AttributeError, TypeError, ValueError) as exc:
            raise BP21StoreError("invalid exact BP21 source version reference") from exc
        record = self._records.get_record(record_id, latest=False, actor_ref=actor_ref)
        if record.version != version or record.record_type != self.ITEM_TYPE:
            raise BP21StoreError("exact BP21 source version is unavailable")
        return self._decode_item(record.payload())

    def get_product(self, product_id: str, *, actor_ref: str):
        return self._get("product", product_id, actor_ref, self._decode_product)

    def list_items(self, *, actor_ref: str):
        return tuple(self._decode_item(row.payload()) for row in
                     self._records.list_records(self.OWNER_DOMAIN, self.ITEM_TYPE, actor_ref=actor_ref))

    def list_products(self, *, actor_ref: str):
        return tuple(self._decode_product(row.payload()) for row in
                     self._records.list_records(self.OWNER_DOMAIN, self.PRODUCT_TYPE, actor_ref=actor_ref))

    def list_disseminations(self, *, actor_ref: str):
        return tuple(self._decode_dissemination(row.payload()) for row in
                     self._records.list_records(self.OWNER_DOMAIN, self.DISSEMINATION_TYPE, actor_ref=actor_ref))
