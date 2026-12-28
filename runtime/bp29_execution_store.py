# BP29 sentence-execution records are included in the BP39 domain checkpoint inventory at the current global schema watermark.
"""Durable BP29 sentence-execution lookup for BP26 custody transfers."""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any

from runtime.bp29_corrections import CorrectionalEvent, SentenceExecution


class BP29ExecutionStoreError(ValueError):
    """Raised when a durable BP29 execution record is malformed or ambiguous."""


@dataclass(frozen=True)
class PostgresBP29ExecutionResolver:
    """Resolve a BP29 sentence execution from BP38 canonical records.

    BP29 owns the `corrections/sentence.execution` record type. BP26 receives
    only the resolved immutable execution value; it never writes BP29 state.
    """

    records: Any
    actor_ref: str

    @staticmethod
    def reference(execution_ref: str) -> str:
        if not isinstance(execution_ref, str) or not execution_ref.strip():
            raise BP29ExecutionStoreError("sentence execution reference is required")
        if len(execution_ref) > 128:
            raise BP29ExecutionStoreError("sentence execution reference is too long")
        return f"bp29:sentence-execution:{execution_ref.strip()}"

    def __call__(self, execution_ref: str) -> SentenceExecution | None:
        reference = self.reference(execution_ref)
        matches = self.records.find_by_reference(
            reference, actor_ref=self.actor_ref,
        )
        matches = [
            item for item in matches
            if item.owner_domain == "corrections"
            and item.record_type == "sentence.execution"
            and item.schema_version == 1
        ]
        if not matches:
            return None

        latest_version = max(item.version for item in matches)
        latest_candidates = [item for item in matches if item.version == latest_version]
        if len(latest_candidates) != 1:
            raise BP29ExecutionStoreError("BP29 execution reference has an ambiguous version head")
        latest_ref = latest_candidates[0]
        record = self.records.get_record(
            latest_ref.record_id, actor_ref=self.actor_ref,
        )
        payload = record.payload()
        if not isinstance(payload, dict):
            raise BP29ExecutionStoreError("BP29 execution payload is not an object")
        if payload.get("execution_id") != execution_ref.strip():
            raise BP29ExecutionStoreError("BP29 execution reference does not match its record")

        raw_events = payload.get("events")
        if not isinstance(raw_events, (list, tuple)):
            raise BP29ExecutionStoreError("BP29 execution events must be a list")
        try:
            events = tuple(
                item if isinstance(item, CorrectionalEvent)
                else CorrectionalEvent(**item)
                for item in raw_events
            )
            return SentenceExecution(
                execution_id=payload["execution_id"],
                person_ref=payload["person_ref"],
                proceeding_ref=payload["proceeding_ref"],
                court_sentence_ref=payload["court_sentence_ref"],
                sentence_type=payload["sentence_type"],
                institution_ref=payload["institution_ref"],
                status=payload["status"],
                admission_ref=payload["admission_ref"],
                supervision_ref=payload["supervision_ref"],
                release_ref=payload["release_ref"],
                events=events,
            )
        except (KeyError, TypeError, ValueError) as exc:
            raise BP29ExecutionStoreError(
                "BP29 sentence execution record failed its owner contract"
            ) from exc

    def resolve(self, execution_ref: str) -> SentenceExecution | None:
        return self(execution_ref)
