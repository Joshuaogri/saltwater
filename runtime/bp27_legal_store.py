"""Durable BP27 legal referrals over the BP38 canonical record store."""
from __future__ import annotations

from dataclasses import asdict
from hashlib import sha256
import json
from typing import Any

from runtime.bp27_legal_processes import LegalEvent, LegalProcess


class BP27LegalStoreError(ValueError):
    """Invalid, ambiguous or inaccessible BP27 legal referral."""


class PostgresBP27LegalStore:
    OWNER_DOMAIN = "legal"
    RECORD_TYPE = "legal.referral"
    SCHEMA_VERSION = 1

    def __init__(self, record_store: Any):
        required = ("create_record", "correct_record", "find_by_reference",
                    "list_records", "get_record")
        if any(not callable(getattr(record_store, name, None)) for name in required):
            raise BP27LegalStoreError("BP38 record store does not support BP27 persistence")
        self._records = record_store

    @staticmethod
    def reference(referral_id: str) -> str:
        if not isinstance(referral_id, str) or not referral_id.strip() or len(referral_id.strip()) > 128:
            raise BP27LegalStoreError("legal referral identity is invalid")
        return f"bp27:legal-referral:{referral_id.strip()}"

    @staticmethod
    def filing_reference(filing_ref: str) -> str:
        if not isinstance(filing_ref, str) or not filing_ref.strip() or len(filing_ref.strip()) > 128:
            raise BP27LegalStoreError("legal filing reference is invalid")
        return f"bp27:legal-filing:{filing_ref.strip()}"

    @staticmethod
    def _decode(payload: dict[str, Any]) -> LegalProcess:
        try:
            value = dict(payload)
            value["source_refs"] = tuple(value.get("source_refs", ()))
            value["disclosure_refs"] = tuple(value.get("disclosure_refs", ()))
            value["events"] = tuple(
                event if isinstance(event, LegalEvent) else LegalEvent(**event)
                for event in value.get("events", ())
            )
            return LegalProcess(**value)
        except (KeyError, TypeError, ValueError) as exc:
            raise BP27LegalStoreError("stored BP27 legal referral is invalid") from exc

    @staticmethod
    def _payload(process: LegalProcess) -> dict[str, Any]:
        if not isinstance(process, LegalProcess):
            raise BP27LegalStoreError("a valid BP27 LegalProcess is required")
        return json.loads(json.dumps(asdict(process), ensure_ascii=False, sort_keys=True))

    def _references(self, process: LegalProcess) -> tuple[str, ...]:
        refs = {
            self.reference(process.referral_id),
            f"case:{process.case_ref}",
            f"person:{process.person_ref}",
        }
        if process.filing_ref:
            refs.add(self.filing_reference(process.filing_ref))
        return tuple(sorted(refs))

    def save(self, process: LegalProcess, *, actor_ref: str) -> LegalProcess:
        payload = self._payload(process)
        reference = self.reference(process.referral_id)
        refs = self._references(process)
        matches = [
            item for item in self._records.find_by_reference(reference, actor_ref=actor_ref)
            if item.owner_domain == self.OWNER_DOMAIN
            and item.record_type == self.RECORD_TYPE
            and item.schema_version == self.SCHEMA_VERSION
        ]
        tick = max((event.tick for event in process.events), default=0)
        digest = sha256(process.referral_id.encode("utf-8")).hexdigest()[:24]
        if not matches:
            self._records.create_record(
                owner_domain=self.OWNER_DOMAIN, record_type=self.RECORD_TYPE,
                schema_version=self.SCHEMA_VERSION, payload=payload,
                references=refs, source_ref=reference,
                actor_ref=process.events[-1].actor_ref if process.events else actor_ref,
                authorization_actor_ref=actor_ref, recorded_tick=tick,
                idempotency_key=f"bp27:referral:{digest}:create",
            )
            return process
        latest_version = max(item.version for item in matches)
        candidates = [item for item in matches if item.version == latest_version]
        if len(candidates) != 1:
            raise BP27LegalStoreError("BP27 referral has an ambiguous canonical version")
        latest = self._records.get_record(candidates[0].record_id, actor_ref=actor_ref)
        latest_payload = latest.payload()
        stored_process = self._decode(latest_payload)
        if stored_process.referral_id != process.referral_id:
            raise BP27LegalStoreError("BP27 referral identity conflicts with its canonical reference")
        for identity_field in ("case_ref", "person_ref", "offence_ref"):
            if getattr(stored_process, identity_field) != getattr(process, identity_field):
                raise BP27LegalStoreError(
                    f"BP27 legal referral {identity_field} is immutable after creation"
                )
        if latest_payload == payload:
            return process
        self._records.correct_record(
            latest.record_id, payload=payload, references=refs,
            source_ref=reference,
            actor_ref=process.events[-1].actor_ref if process.events else actor_ref,
            authorization_actor_ref=actor_ref, recorded_tick=tick,
            reason=f"BP27 legal referral {process.referral_id} progression",
            idempotency_key=f"bp27:referral:{digest}:v{latest.version + 1}",
        )
        return process

    def get(self, referral_id: str, *, actor_ref: str) -> LegalProcess | None:
        reference = self.reference(referral_id)
        matches = [
            item for item in self._records.find_by_reference(reference, actor_ref=actor_ref)
            if item.owner_domain == self.OWNER_DOMAIN
            and item.record_type == self.RECORD_TYPE
            and item.schema_version == self.SCHEMA_VERSION
        ]
        if not matches:
            return None
        latest_version = max(item.version for item in matches)
        candidates = [item for item in matches if item.version == latest_version]
        if len(candidates) != 1:
            raise BP27LegalStoreError("BP27 referral has an ambiguous version head")
        stored = self._records.get_record(candidates[0].record_id, actor_ref=actor_ref)
        process = self._decode(stored.payload())
        if process.referral_id != referral_id.strip():
            raise BP27LegalStoreError("BP27 referral identity does not match its canonical reference")
        return process

    def list(self, *, actor_ref: str) -> tuple[LegalProcess, ...]:
        rows = self._records.list_records(
            self.OWNER_DOMAIN, self.RECORD_TYPE, actor_ref=actor_ref,
        )
        records = tuple(self._decode(row.payload()) for row in rows)
        identities = [item.referral_id for item in records]
        if len(identities) != len(set(identities)):
            raise BP27LegalStoreError("duplicate BP27 referral identities are present")
        return tuple(sorted(records, key=lambda item: (max((e.tick for e in item.events), default=0), item.referral_id)))
