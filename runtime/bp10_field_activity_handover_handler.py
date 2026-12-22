"""BP10 read-only reconciliation for accepted field-activity handovers."""
from __future__ import annotations

from typing import Callable

from runtime.event_engine import EventWork, HandlerReceipt, HandlerSpec


class PostgresFieldActivityHandoverReader:
    """Reads the immutable BP10 handover linked to its BP35 source event."""

    def __init__(self, connect: Callable[[], object]):
        if not callable(connect):
            raise TypeError("connect must be callable")
        self._connect = connect

    def get_by_source_event(self, event_id: int):
        if type(event_id) is not int or event_id < 1:
            raise ValueError("event_id must be a positive integer")
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT handover_id, field_activity_id, effective_tick, source_ref
                        FROM sw_police.field_activity_handover
                        WHERE source_event_id=%s
                        """,
                        (event_id,),
                    )
                    row = cur.fetchone()
                    if row is None:
                        return None
                    return {
                        "handover_id": row[0],
                        "field_activity_id": row[1],
                        "effective_tick": row[2],
                        "source_ref": row[3],
                    }
        finally:
            conn.close()


class BP10FieldActivityHandoverReconciler:
    """Confirms the exact BP10 outcome; never repeats the handover."""

    def __init__(self, reader):
        if not callable(getattr(reader, "get_by_source_event", None)):
            raise TypeError("reader must expose get_by_source_event")
        self.reader = reader

    def handle(self, work: EventWork, world_tick: int) -> HandlerReceipt:
        if (
            work.owner_domain != "police"
            or work.handler_key != "bp10:field-activity:handover"
            or work.handler_version != 1
            or work.schema_version != 1
            or work.source_division != "bp10"
            or work.event_code != "FIELD_ACTIVITY_HANDED_OVER"
            or work.correlation_id is None
        ):
            return HandlerReceipt(
                False, error_code="field_activity_handover_contract_invalid",
                retry_after_tick=world_tick, retryable=False,
            )
        record = self.reader.get_by_source_event(work.event_id)
        if record is None:
            return HandlerReceipt(
                False, error_code="field_activity_handover_not_found",
                retry_after_tick=world_tick, retryable=False,
            )
        if (
            record["field_activity_id"] != work.correlation_id
            or record["effective_tick"] != work.due_tick
            or record["source_ref"] != work.source_ref
        ):
            return HandlerReceipt(
                False, error_code="field_activity_handover_mismatch",
                retry_after_tick=world_tick, retryable=False,
            )
        return HandlerReceipt(
            True, outcome_ref=f"bp10:field-activity-handover:{record['handover_id']}"
        )


def bp10_field_activity_handover_handler_spec(reader) -> HandlerSpec:
    reconciler = BP10FieldActivityHandoverReconciler(reader)
    return HandlerSpec(
        owner_domain="police",
        handler_key="bp10:field-activity:handover",
        handler_version=1,
        event_codes=frozenset({"FIELD_ACTIVITY_HANDED_OVER"}),
        schema_versions=frozenset({1}),
        permission_action="reconcile_field_activity_handover",
        handle=reconciler.handle,
    )
