"""BP24 durable adapter over BP38 canonical records and BP39 checkpoint manifests."""
from __future__ import annotations

from dataclasses import asdict
from hashlib import sha256
import json
from typing import Any

from runtime.bp24_forensic_examination import (
    Examination, ForensicEvent, MethodRecord, SampleRecord, Finding,
    QualityReview, ForensicReport, ReportCorrection,
)


class BP24StoreError(ValueError):
    """Invalid or inaccessible durable BP24 examination record."""


class PostgresBP24ForensicStore:
    OWNER_DOMAIN = "forensics"
    RECORD_TYPE = "examination.record"

    def __init__(self, record_store):
        required = ("create_record", "correct_record", "find_by_reference",
                    "list_records", "get_record")
        if any(not callable(getattr(record_store, name, None)) for name in required):
            raise BP24StoreError("BP38 record store does not support BP24 persistence")
        self._records = record_store

    @staticmethod
    def _reference(examination_id: str) -> str:
        if not isinstance(examination_id, str) or not examination_id.strip():
            raise BP24StoreError("examination_id is required")
        digest = sha256(examination_id.strip().encode("utf-8")).hexdigest()[:32]
        return f"bp24:examination:{digest}"

    @staticmethod
    def _decode(payload: dict[str, Any]) -> Examination:
        try:
            return Examination(
                examination_id=payload["examination_id"],
                case_ref=payload["case_ref"],
                exhibit_refs=tuple(payload["exhibit_refs"]),
                purpose=payload["purpose"],
                question=payload["question"],
                discipline=payload["discipline"],
                requested_method_ref=payload["requested_method_ref"],
                authority_ref=payload["authority_ref"],
                status=payload["status"],
                examiner_ref=payload.get("examiner_ref"),
                accepted_method_ref=payload.get("accepted_method_ref"),
                findings=tuple(Finding(**{**x, "source_refs": tuple(x.get("source_refs", ()))})
                               for x in payload.get("findings", ())),
                reports=tuple(ForensicReport(**{
                    **x,
                    "finding_ids": tuple(x.get("finding_ids", ())),
                    "addenda": tuple(x.get("addenda", ())),
                    "source_exhibit_version_refs": tuple(x.get("source_exhibit_version_refs", ())),
                }) for x in payload.get("reports", ())),
                events=tuple(ForensicEvent(**x) for x in payload.get("events", ())),
                submission_refs=tuple(payload.get("submission_refs", ())),
                exhibit_version_refs=tuple(payload.get("exhibit_version_refs", ())),
                condition_refs=tuple(payload.get("condition_refs", ())),
                method_record=MethodRecord(**payload["method_record"]) if payload.get("method_record") else None,
                samples=tuple(SampleRecord(**x) for x in payload.get("samples", ())),
                quality_reviews=tuple(QualityReview(**{
                    **x, "validation_refs": tuple(x.get("validation_refs", ()))
                }) for x in payload.get("quality_reviews", ())),
                report_corrections=tuple(ReportCorrection(**x) for x in payload.get("report_corrections", ())),
            )
        except (KeyError, TypeError, ValueError) as exc:
            raise BP24StoreError("stored BP24 examination record is invalid") from exc

    @staticmethod
    def _tick(exam: Examination) -> int:
        if not isinstance(exam, Examination):
            raise BP24StoreError("a valid BP24 Examination is required")
        return max((event.tick for event in exam.events), default=0)

    def save_examination(self, exam: Examination, *, actor_ref: str) -> Examination:
        if not isinstance(exam, Examination):
            raise BP24StoreError("a valid BP24 Examination is required")
        reference = self._reference(exam.examination_id)
        payload = json.loads(json.dumps(asdict(exam), ensure_ascii=False, sort_keys=True))
        tick = self._tick(exam)
        matches = self._records.find_by_reference(reference, actor_ref=actor_ref)
        if not matches:
            self._records.create_record(
                owner_domain=self.OWNER_DOMAIN, record_type=self.RECORD_TYPE,
                schema_version=1, payload=payload, references=(reference,),
                source_ref=reference, actor_ref="player",
                authorization_actor_ref=actor_ref, recorded_tick=tick,
                idempotency_key=f"bp24:create:examination:{sha256(exam.examination_id.encode()).hexdigest()[:24]}",
            )
            return exam
        latest = self._records.get_record(matches[-1].record_id, actor_ref=actor_ref)
        if latest.payload() == payload:
            return exam
        self._records.correct_record(
            latest.record_id, payload=payload, references=(reference,),
            source_ref=reference, actor_ref="player",
            authorization_actor_ref=actor_ref, recorded_tick=tick,
            reason=f"BP24 examination {exam.examination_id} progression",
            idempotency_key=(
                f"bp24:save:examination:{sha256(exam.examination_id.encode()).hexdigest()[:18]}:"
                f"{latest.version + 1}"
            ),
        )
        return exam

    def get_examination(self, examination_id: str, *, actor_ref: str) -> Examination | None:
        reference = self._reference(examination_id)
        matches = self._records.find_by_reference(reference, actor_ref=actor_ref)
        if not matches:
            return None
        record = self._records.get_record(matches[-1].record_id, actor_ref=actor_ref)
        exam = self._decode(record.payload())
        if exam.examination_id != examination_id:
            raise BP24StoreError("stored BP24 examination identity does not match its reference")
        return exam

    def list_examinations(self, *, actor_ref: str) -> tuple[Examination, ...]:
        rows = self._records.list_records(self.OWNER_DOMAIN, self.RECORD_TYPE, actor_ref=actor_ref)
        exams = tuple(self._decode(row.payload()) for row in rows)
        if len({item.examination_id for item in exams}) != len(exams):
            raise BP24StoreError("duplicate BP24 examination identities are present")
        return tuple(sorted(exams, key=lambda item: (self._tick(item), item.examination_id)))


def validate_bp24_checkpoint_records(connect, checkpoint_report: dict) -> dict:
    """Validate BP24 canonical record digest, event completeness and version chains."""
    if not callable(connect) or not isinstance(checkpoint_report, dict):
        raise BP24StoreError("BP24 checkpoint validation requires a connector and BP39 report")
    checkpoint_id = checkpoint_report.get("checkpoint_id")
    if not isinstance(checkpoint_id, str) or not checkpoint_id.strip():
        raise BP24StoreError("BP39 checkpoint identity is missing")
    conn = connect()
    try:
        with conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT record_count,content_digest FROM sw_runtime.checkpoint_domain_record_manifest "
                    "WHERE checkpoint_id=%s AND owner_domain=%s AND record_type=%s",
                    (checkpoint_id, PostgresBP24ForensicStore.OWNER_DOMAIN,
                     PostgresBP24ForensicStore.RECORD_TYPE),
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
                              WHERE e.record_id=r.record_id)<>1),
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
                               ))
                             )),
                           count(*) FILTER (WHERE NOT (r.payload_json ?& ARRAY[
                             'examination_id','case_ref','exhibit_refs','purpose','question',
                             'discipline','requested_method_ref','authority_ref','status',
                             'findings','reports','events','submission_refs','exhibit_version_refs',
                             'condition_refs','method_record','samples','quality_reviews',
                             'report_corrections'
                           ]))
                    FROM sw_core.canonical_record r
                    WHERE r.owner_domain=%s AND r.record_type=%s
                    """,
                    (PostgresBP24ForensicStore.OWNER_DOMAIN,
                     PostgresBP24ForensicStore.RECORD_TYPE),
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
            "records_with_incomplete_bp24_payload": incomplete_payload,
        }
    finally:
        conn.close()
