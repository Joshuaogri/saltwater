"""BP15 read-only verification for case-owner assignment notifications."""
from __future__ import annotations

import re
from typing import Callable, Mapping

from runtime.event_engine import EventWork, HandlerReceipt, HandlerSpec


_CASE_REF = re.compile(r"^case:(SW-CASE-[A-Z0-9][A-Z0-9-]{1,39})$")
_WORK_KEY = "bp15:case-owner:work:"
_SOURCE_KEY = "bp15:case-owner:event:"


class PostgresCaseOwnerAssignedReader:
    """Read the append-only BP15 assignment and its canonical causation event."""

    def __init__(self, connect: Callable[[], object]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    def get_assignment(self, case_id: str, idempotency_key: str, event_id: int):
        if not isinstance(case_id, str) or not case_id:
            raise ValueError("case_id is required")
        if not isinstance(idempotency_key, str) or not idempotency_key:
            raise ValueError("idempotency_key is required")
        if type(event_id) is not int or event_id < 1:
            raise ValueError("event_id must be a positive integer")
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT ce.case_event_id,ce.case_id,ce.prior_owner_ref,
                               ce.resulting_owner_ref,ce.actor_ref,ce.effective_tick,
                               ce.reason,ce.source_ref,ce.idempotency_key,
                               se.event_id,et.event_code,se.subject_kind,
                               se.subject_ref,se.source_ref,se.world_tick,se.attributes
                        FROM sw_police.case_event ce
                        JOIN sw_core.simulation_event se
                          ON se.event_id=%s
                        JOIN sw_core.event_type et USING(event_type_id)
                        WHERE ce.case_id=%s
                          AND ce.idempotency_key=%s
                          AND ce.event_kind='CASE_OWNER_ASSIGNED'
                          AND se.idempotency_key=%s
                        """,
                        (event_id, case_id, idempotency_key, _SOURCE_KEY + idempotency_key),
                    )
                    row = cur.fetchone()
            if row is None:
                return None
            return dict(zip(
                ("case_event_id", "case_id", "prior_owner_ref", "owner_ref",
                 "actor_ref", "tick", "reason", "source_ref", "idempotency_key",
                 "event_id", "event_code", "subject_kind", "subject_ref",
                 "event_source_ref", "event_tick", "attributes"),
                row,
            ))
        finally:
            conn.close()


class BP15CaseOwnerAssignedReconciler:
    """Verify BP15 history and the canonical event before BP41 notification."""

    def __init__(self, reader):
        if not callable(getattr(reader, "get_assignment", None)):
            raise TypeError("reader must expose get_assignment")
        self.reader = reader

    def handle(self, work: EventWork, world_tick: int) -> HandlerReceipt:
        match = _CASE_REF.fullmatch(work.source_ref or "")
        key = work.idempotency_key[len(_WORK_KEY):] if (
            isinstance(work.idempotency_key, str)
            and work.idempotency_key.startswith(_WORK_KEY)
        ) else ""
        if (
            work.owner_domain != "police"
            or work.handler_key != "bp15:case:owner:assigned"
            or work.handler_version != 1
            or work.schema_version != 1
            or work.source_division != "bp15"
            or work.event_code != "CASE_OWNER_ASSIGNED"
            or match is None
            or not key
            or work.causation_event_id is None
        ):
            return HandlerReceipt(
                False, error_code="case_owner_assigned_contract_invalid",
                retry_after_tick=world_tick, retryable=False,
            )
        record = self.reader.get_assignment(match.group(1), key, work.causation_event_id)
        if record is None:
            return HandlerReceipt(
                False, error_code="case_owner_assignment_not_found",
                retry_after_tick=world_tick, retryable=False,
            )
        attributes = record.get("attributes")
        if not isinstance(attributes, Mapping):
            return HandlerReceipt(
                False, error_code="case_owner_assignment_event_invalid",
                retry_after_tick=world_tick, retryable=False,
            )
        expected = {
            "case_event_id": record["case_event_id"],
            "prior_owner_ref": record["prior_owner_ref"],
            "owner_ref": record["owner_ref"],
            "actor_ref": record["actor_ref"],
            "tick": record["tick"],
            "reason": record["reason"],
            "source_ref": record["source_ref"],
            "idempotency_key": key,
        }
        if (
            record["case_id"] != match.group(1)
            or record["event_id"] != work.causation_event_id
            or record["event_code"] != "CASE_OWNER_ASSIGNED"
            or record["subject_kind"] != "case"
            or record["subject_ref"] != record["case_id"]
            or record["event_source_ref"] != record["source_ref"]
            or record["event_tick"] != record["tick"]
            or record["idempotency_key"] != key
            or record["actor_ref"] != work.actor_ref
            or any(attributes.get(name) != value for name, value in expected.items())
        ):
            return HandlerReceipt(
                False, error_code="case_owner_assignment_provenance_mismatch",
                retry_after_tick=world_tick, retryable=False,
            )
        return HandlerReceipt(
            True, outcome_ref=f"bp15:case-owner:{record['case_id']}:{record['case_event_id']}"
        )


def bp15_case_owner_assigned_handler_spec(reader) -> HandlerSpec:
    reconciler = BP15CaseOwnerAssignedReconciler(reader)
    return HandlerSpec(
        owner_domain="police",
        handler_key="bp15:case:owner:assigned",
        handler_version=1,
        event_codes=frozenset({"CASE_OWNER_ASSIGNED"}),
        schema_versions=frozenset({1}),
        permission_action="reconcile_case_owner_assignment",
        handle=reconciler.handle,
    )
