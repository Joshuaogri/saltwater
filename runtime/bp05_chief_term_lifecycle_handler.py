"""BP05 read-only verification for Chief-term lifecycle notifications."""
from __future__ import annotations

import re
from typing import Callable, Mapping

from runtime.event_engine import EventWork, HandlerReceipt, HandlerSpec


_SOURCE_REF = re.compile(r"^chief-term-event:([1-9][0-9]*)$")
_WORK_KEY = "bp05:chief-term:work:"


class PostgresChiefTermLifecycleReader:
    """Read the immutable BP05 lifecycle row and its canonical source event."""

    def __init__(self, connect: Callable[[], object]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    def get_lifecycle_event(self, source_event_id: int):
        if type(source_event_id) is not int or source_event_id < 1:
            raise ValueError("source_event_id must be a positive integer")
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT ce.chief_term_event_id,ce.term_id::text,ce.event_kind,
                               ce.effective_tick,ce.actor_ref,ce.source_event_id,
                               ce.source_ref,ce.reason,se.event_id,et.event_code,
                               se.world_tick,se.subject_kind,se.source_ref,se.attributes
                        FROM sw_police.chief_term_event ce
                        JOIN sw_core.simulation_event se
                          ON se.event_id=ce.source_event_id
                        JOIN sw_core.event_type et USING(event_type_id)
                        WHERE ce.source_event_id=%s
                        """,
                        (source_event_id,),
                    )
                    row = cur.fetchone()
            if row is None:
                return None
            return dict(zip(
                ("chief_term_event_id","term_id","event_kind","effective_tick",
                 "actor_ref","source_event_id","source_ref","reason","event_id",
                 "event_code","event_tick","subject_kind","event_source_ref","attributes"),
                row,
            ))
        finally:
            conn.close()


class BP05ChiefTermLifecycleReconciler:
    """Verify BP05 lifecycle history and source-event provenance before delivery."""

    def __init__(self, reader):
        if not callable(getattr(reader, "get_lifecycle_event", None)):
            raise TypeError("reader must expose get_lifecycle_event")
        self.reader = reader

    def handle(self, work: EventWork, world_tick: int) -> HandlerReceipt:
        match = _SOURCE_REF.fullmatch(work.source_ref or "")
        key = work.idempotency_key[len(_WORK_KEY):] if (
            isinstance(work.idempotency_key, str)
            and work.idempotency_key.startswith(_WORK_KEY)
        ) else ""
        if (
            work.owner_domain != "police"
            or work.handler_key != "bp05:chief:term:lifecycle"
            or work.handler_version != 1
            or work.schema_version != 1
            or work.source_division != "bp05"
            or work.event_code != "CHIEF_TERM_LIFECYCLE_RECORDED"
            or match is None
            or not key
            or work.causation_event_id is None
        ):
            return HandlerReceipt(
                False, error_code="chief_term_lifecycle_contract_invalid",
                retry_after_tick=world_tick, retryable=False,
            )
        chief_term_event_id = int(match.group(1))
        source_event_id = work.causation_event_id
        if key != str(source_event_id):
            return HandlerReceipt(
                False, error_code="chief_term_lifecycle_causation_invalid",
                retry_after_tick=world_tick, retryable=False,
            )
        record = self.reader.get_lifecycle_event(source_event_id)
        if record is None:
            return HandlerReceipt(
                False, error_code="chief_term_lifecycle_record_not_found",
                retry_after_tick=world_tick, retryable=False,
            )
        attributes = record.get("attributes")
        if not isinstance(attributes, Mapping):
            return HandlerReceipt(
                False, error_code="chief_term_lifecycle_source_invalid",
                retry_after_tick=world_tick, retryable=False,
            )
        expected = {
            "term_id": str(record["term_id"]),
            "event_kind": record["event_kind"],
            "actor_ref": record["actor_ref"],
            "reason": record["reason"],
        }
        if (
            record["chief_term_event_id"] != chief_term_event_id
            or record["event_id"] != source_event_id
            or record["source_event_id"] != source_event_id
            or record["event_code"] != "CHIEF_TERM_LIFECYCLE_RECORDED"
            or record["subject_kind"] != "personnel"
            or record["event_source_ref"] != record["source_ref"]
            or record["event_tick"] != record["effective_tick"]
            or record["actor_ref"] != work.actor_ref
            or record["effective_tick"] != work.due_tick
            or any(str(attributes.get(name)) != value for name, value in expected.items())
        ):
            return HandlerReceipt(
                False, error_code="chief_term_lifecycle_provenance_mismatch",
                retry_after_tick=world_tick, retryable=False,
            )
        return HandlerReceipt(
            True,
            outcome_ref=f"bp05:chief-term:{record['term_id']}:{record['chief_term_event_id']}",
        )


def bp05_chief_term_lifecycle_handler_spec(reader) -> HandlerSpec:
    reconciler = BP05ChiefTermLifecycleReconciler(reader)
    return HandlerSpec(
        owner_domain="police",
        handler_key="bp05:chief:term:lifecycle",
        handler_version=1,
        event_codes=frozenset({"CHIEF_TERM_LIFECYCLE_RECORDED"}),
        schema_versions=frozenset({1}),
        permission_action="reconcile_chief_term_lifecycle",
        handle=reconciler.handle,
    )
