"""BP05 read-only reconciliation for effective organisational command handovers."""
from __future__ import annotations

from typing import Callable

from runtime.event_engine import EventWork, HandlerReceipt, HandlerSpec


class PostgresOrganisationCommandHandoverReader:
    """Reads the immutable BP05 handover row linked to its source event."""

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
                        SELECT organisation_command_handover_id, handover_ref,
                               effective_tick, source_ref
                        FROM sw_police.organisation_command_handover
                        WHERE source_event_id=%s
                        """,
                        (event_id,),
                    )
                    row = cur.fetchone()
                    if row is None:
                        return None
                    return {
                        "handover_id": row[0],
                        "handover_ref": row[1],
                        "effective_tick": row[2],
                        "source_ref": row[3],
                    }
        finally:
            conn.close()


class BP05OrganisationCommandHandoverReconciler:
    """Confirms the recorded handover; BP05's tick-based reader owns effective authority."""

    def __init__(self, reader):
        if not callable(getattr(reader, "get_by_source_event", None)):
            raise TypeError("reader must expose get_by_source_event")
        self.reader = reader

    def handle(self, work: EventWork, world_tick: int) -> HandlerReceipt:
        if (
            work.owner_domain != "police"
            or work.handler_key != "sw_police.organisation_command_handover_effective"
            or work.handler_version != 1
            or work.schema_version != 1
            or work.source_division != "police_architecture"
            or work.event_code != "ORGANISATIONAL_COMMAND_HANDOVER_RECORDED"
        ):
            return HandlerReceipt(
                False, error_code="command_handover_contract_invalid",
                retry_after_tick=world_tick, retryable=False,
            )
        record = self.reader.get_by_source_event(work.event_id)
        if record is None:
            return HandlerReceipt(
                False, error_code="command_handover_record_not_found",
                retry_after_tick=world_tick, retryable=False,
            )
        if (
            record["effective_tick"] != work.due_tick
            or record["source_ref"] != work.source_ref
            or not isinstance(record["handover_ref"], str)
            or not record["handover_ref"]
        ):
            return HandlerReceipt(
                False, error_code="command_handover_record_mismatch",
                retry_after_tick=world_tick, retryable=False,
            )
        return HandlerReceipt(
            True,
            outcome_ref=f"bp05:command-handover:{record['handover_ref']}",
        )


def bp05_organisation_command_handover_handler_spec(reader) -> HandlerSpec:
    reconciler = BP05OrganisationCommandHandoverReconciler(reader)
    return HandlerSpec(
        owner_domain="police",
        handler_key="sw_police.organisation_command_handover_effective",
        handler_version=1,
        event_codes=frozenset({"ORGANISATIONAL_COMMAND_HANDOVER_RECORDED"}),
        schema_versions=frozenset({1}),
        permission_action="reconcile_organisation_command_handover",
        handle=reconciler.handle,
    )
