"""BP23 durable exhibit adapter over the BP38 canonical record store.

BP23 owns exhibit/custody semantics. BP38 owns immutable record versions and
BP39 captures the canonical owner-domain manifest. No binary media is stored.
"""
from __future__ import annotations

from dataclasses import asdict
from hashlib import sha256
import json
from typing import Any

from runtime.bp23_evidence_management import (
    Exhibit, CustodyEvent, ConditionRecord, RecoveryContext,
    DigitalAcquisition, ExhibitAccess, PackagingRecord, ForensicLink,
    DisclosureRecord, CourtProductionRecord, RetentionRecord,
    EvidenceException, ExhibitCorrection,
)


class BP23StoreError(ValueError):
    """Invalid or inaccessible durable BP23 exhibit record."""


class PostgresBP23EvidenceStore:
    OWNER_DOMAIN = "evidence"
    RECORD_TYPE = "exhibit.record"

    def __init__(self, record_store):
        required = ("create_record", "correct_record", "find_by_reference",
                    "list_records", "get_record")
        if any(not callable(getattr(record_store, name, None)) for name in required):
            raise BP23StoreError("BP38 record store does not support BP23 persistence")
        self._records = record_store

    @staticmethod
    def _reference(exhibit_id: str) -> str:
        if not isinstance(exhibit_id, str) or not exhibit_id.strip():
            raise BP23StoreError("exhibit_id is required")
        digest = sha256(exhibit_id.strip().encode("utf-8")).hexdigest()[:32]
        return f"bp23:exhibit:{digest}"

    @staticmethod
    def _decode(payload: dict[str, Any]) -> Exhibit:
        try:
            return Exhibit(
                exhibit_id=payload["exhibit_id"],
                description=payload["description"],
                category=payload["category"],
                state=payload["state"],
                source_refs=tuple(payload.get("source_refs", ())),
                scene_refs=tuple(payload.get("scene_refs", ())),
                case_refs=tuple(payload.get("case_refs", ())),
                current_custodian_ref=payload.get("current_custodian_ref"),
                current_location_ref=payload.get("current_location_ref"),
                package_ref=payload.get("package_ref"),
                seal_ref=payload.get("seal_ref"),
                conditions=tuple(ConditionRecord(**x) for x in payload.get("conditions", ())),
                custody=tuple(CustodyEvent(**x) for x in payload.get("custody", ())),
                forensic_refs=tuple(payload.get("forensic_refs", ())),
                unresolved_gaps=tuple(payload.get("unresolved_gaps", ())),
                recovery_contexts=tuple(RecoveryContext(**x) for x in payload.get("recovery_contexts", ())),
                digital_acquisitions=tuple(DigitalAcquisition(**x) for x in payload.get("digital_acquisitions", ())),
                access_log=tuple(ExhibitAccess(**x) for x in payload.get("access_log", ())),
                packaging_history=tuple(PackagingRecord(**x) for x in payload.get("packaging_history", ())),
                forensic_links=tuple(ForensicLink(**x) for x in payload.get("forensic_links", ())),
                disclosures=tuple(DisclosureRecord(**{**x, "fields": tuple(x.get("fields", ()))})
                                  for x in payload.get("disclosures", ())),
                court_productions=tuple(CourtProductionRecord(**{**x, "fields": tuple(x.get("fields", ()))})
                                        for x in payload.get("court_productions", ())),
                retention=(RetentionRecord(**{**payload["retention"],
                                               "hold_refs": tuple(payload["retention"].get("hold_refs", ()))})
                           if payload.get("retention") else None),
                retention_history=tuple(
                    RetentionRecord(**{**x, "hold_refs": tuple(x.get("hold_refs", ()))})
                    for x in payload.get("retention_history", ())
                ),
                exceptions=tuple(EvidenceException(**x) for x in payload.get("exceptions", ())),
                corrections=tuple(ExhibitCorrection(**x) for x in payload.get("corrections", ())),
            )
        except (KeyError, TypeError, ValueError) as exc:
            raise BP23StoreError("stored BP23 exhibit record is invalid") from exc

    @staticmethod
    def _tick(exhibit: Exhibit) -> int:
        if not isinstance(exhibit, Exhibit):
            raise BP23StoreError("a valid BP23 Exhibit is required")
        return max((event.tick for event in exhibit.custody), default=0)

    def save_exhibit(self, exhibit: Exhibit, *, actor_ref: str) -> Exhibit:
        if not isinstance(exhibit, Exhibit):
            raise BP23StoreError("a valid BP23 Exhibit is required")
        reference = self._reference(exhibit.exhibit_id)
        payload = json.loads(json.dumps(asdict(exhibit), ensure_ascii=False, sort_keys=True))
        tick = self._tick(exhibit)
        matches = self._records.find_by_reference(reference, actor_ref=actor_ref)
        if not matches:
            self._records.create_record(
                owner_domain=self.OWNER_DOMAIN,
                record_type=self.RECORD_TYPE,
                schema_version=1,
                payload=payload,
                references=(reference,),
                source_ref=reference,
                actor_ref="player",
                authorization_actor_ref=actor_ref,
                recorded_tick=tick,
                idempotency_key=f"bp23:create:exhibit:{sha256(exhibit.exhibit_id.encode()).hexdigest()[:24]}",
            )
            return exhibit
        latest = self._records.get_record(matches[-1].record_id, actor_ref=actor_ref)
        if latest.payload() == payload:
            return exhibit
        self._records.correct_record(
            latest.record_id,
            payload=payload,
            references=(reference,),
            source_ref=reference,
            actor_ref="player",
            authorization_actor_ref=actor_ref,
            recorded_tick=tick,
            reason=f"BP23 exhibit {exhibit.exhibit_id} progression",
            idempotency_key=(
                f"bp23:save:exhibit:{sha256(exhibit.exhibit_id.encode()).hexdigest()[:20]}:"
                f"{latest.version + 1}"
            ),
        )
        return exhibit

    def get_exhibit(self, exhibit_id: str, *, actor_ref: str) -> Exhibit | None:
        reference = self._reference(exhibit_id)
        matches = self._records.find_by_reference(reference, actor_ref=actor_ref)
        if not matches:
            return None
        record = self._records.get_record(matches[-1].record_id, actor_ref=actor_ref)
        exhibit = self._decode(record.payload())
        if exhibit.exhibit_id != exhibit_id:
            raise BP23StoreError("stored BP23 exhibit identity does not match its reference")
        return exhibit

    def exhibit_version_ref(self, exhibit_id: str, *, actor_ref: str) -> str:
        reference = self._reference(exhibit_id)
        matches = self._records.find_by_reference(reference, actor_ref=actor_ref)
        if not matches:
            raise BP23StoreError("source BP23 exhibit is unavailable")
        record = self._records.get_record(matches[-1].record_id, actor_ref=actor_ref)
        if self._decode(record.payload()).exhibit_id != exhibit_id:
            raise BP23StoreError("stored BP23 exhibit identity does not match its reference")
        return f"{record.record_id}:{record.version}"

    def list_exhibits(self, *, actor_ref: str) -> tuple[Exhibit, ...]:
        rows = self._records.list_records(
            self.OWNER_DOMAIN, self.RECORD_TYPE, actor_ref=actor_ref
        )
        exhibits = tuple(self._decode(row.payload()) for row in rows)
        if len({item.exhibit_id for item in exhibits}) != len(exhibits):
            raise BP23StoreError("duplicate BP23 exhibit identities are present")
        return tuple(sorted(exhibits, key=lambda item: (self._tick(item), item.exhibit_id)))


def validate_bp23_checkpoint_records(connect, checkpoint_report: dict) -> dict:
    """Read-only BP23 owner check against the BP38 digest captured by BP39."""
    if not callable(connect) or not isinstance(checkpoint_report, dict):
        raise BP23StoreError("BP23 checkpoint validation requires a connector and BP39 report")
    checkpoint_id = checkpoint_report.get("checkpoint_id")
    if not isinstance(checkpoint_id, str) or not checkpoint_id.strip():
        raise BP23StoreError("BP39 checkpoint identity is missing")
    conn = connect()
    try:
        with conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT record_count,content_digest "
                    "FROM sw_runtime.checkpoint_domain_record_manifest "
                    "WHERE checkpoint_id=%s AND owner_domain=%s AND record_type=%s",
                    (checkpoint_id, PostgresBP23EvidenceStore.OWNER_DOMAIN,
                     PostgresBP23EvidenceStore.RECORD_TYPE),
                )
                captured = cur.fetchone()
                expected_count = int(captured[0]) if captured is not None else 0
                expected_digest = captured[1] if captured is not None else "d41d8cd98f00b204e9800998ecf8427e"
                cur.execute(
                    """
                    SELECT count(*)::bigint,
                           md5(COALESCE(string_agg(
                             r.record_id::text || ':' || r.content_digest || ':' ||
                             r.version::text || ':' || r.recorded_tick::text || ':' ||
                             COALESCE(r.supersedes_record_id::text,''),
                             '|' ORDER BY r.record_id
                           ),'')),
                           count(*) FILTER (WHERE NOT EXISTS (
                             SELECT 1 FROM sw_core.canonical_record_event e
                             WHERE e.record_id=r.record_id
                               AND e.event_type=CASE WHEN r.supersedes_record_id IS NULL
                                                     THEN 'RECORD_CREATED' ELSE 'RECORD_CORRECTED' END
                               AND e.idempotency_key=r.idempotency_key
                               AND e.actor_ref=r.actor_ref
                               AND e.recorded_tick=r.recorded_tick
                           )),
                           count(*) FILTER (WHERE
                             (SELECT count(*) FROM sw_core.canonical_record_event e
                              WHERE e.record_id=r.record_id)<>1
                           ),
                           count(*) FILTER (WHERE
                             (r.version=1 AND r.supersedes_record_id IS NOT NULL)
                             OR (r.version>1 AND (
                               r.supersedes_record_id IS NULL OR NOT EXISTS (
                                 SELECT 1 FROM sw_core.canonical_record parent
                                 WHERE parent.record_id=r.supersedes_record_id
                                   AND parent.owner_domain=r.owner_domain
                                   AND parent.record_type=r.record_type
                                   AND parent.version=r.version-1
                                   AND parent.recorded_tick<r.recorded_tick
                               )
                             ))
                           ),
                           count(*) FILTER (WHERE
                             NOT (r.payload_json ?& ARRAY[
                               'exhibit_id','description','category','state','source_refs',
                               'scene_refs','case_refs','conditions','custody','forensic_refs',
                               'unresolved_gaps','recovery_contexts','digital_acquisitions',
                               'access_log','packaging_history','forensic_links','disclosures',
                               'court_productions','retention','retention_history','exceptions','corrections'
                             ])
                           )
                    FROM sw_core.canonical_record r
                    WHERE r.owner_domain=%s AND r.record_type=%s
                    """,
                    (PostgresBP23EvidenceStore.OWNER_DOMAIN,
                     PostgresBP23EvidenceStore.RECORD_TYPE),
                )
                (actual_count, actual_digest, missing_event, duplicate_events,
                 broken_chain, incomplete_payload) = cur.fetchone()
        passed = (
            actual_count == expected_count and actual_digest == expected_digest
            and missing_event == 0 and duplicate_events == 0
            and broken_chain == 0 and incomplete_payload == 0
        )
        return {
            "status": "pass" if passed else "fail",
            "checkpoint_record_count": expected_count,
            "current_record_count": actual_count,
            "checkpoint_digest_matches": actual_digest == expected_digest,
            "records_without_matching_event": missing_event,
            "records_with_non_single_event_history": duplicate_events,
            "broken_version_links": broken_chain,
            "records_with_incomplete_bp23_payload": incomplete_payload,
        }
    finally:
        conn.close()
