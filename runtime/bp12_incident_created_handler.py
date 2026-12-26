"""BP12 read-only verification for newly reported incidents before BP41 notice delivery."""
from __future__ import annotations

import re
from typing import Callable

from runtime.event_engine import EventWork, HandlerReceipt, HandlerSpec


_INCIDENT_REF = re.compile(r"^incident:([1-9][0-9]{0,11})$")


class PostgresIncidentCreatedReader:
    """Read the canonical BP12 creation event associated with an incident."""

    def __init__(self, connect: Callable[[], object]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    def get_created_event(self, incident_id: int):
        if type(incident_id) is not int or incident_id < 1:
            raise ValueError("incident_id must be a positive integer")
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT incident_id, created_event_id, incident_ref,
                               category_code, created_tick
                        FROM sw_crime.bp13_incident_classification_source
                        WHERE incident_id=%s
                        """,
                        (incident_id,),
                    )
                    row = cur.fetchone()
                    if row is None:
                        return None
                    return {
                        "incident_id": row[0],
                        "created_event_id": row[1],
                        "incident_ref": row[2],
                        "category_code": row[3],
                        "created_tick": row[4],
                    }
        finally:
            conn.close()


class BP12IncidentCreatedReconciler:
    """Confirms the canonical incident and causation link; never recreates it."""

    def __init__(self, reader, classification_service=None):
        if not callable(getattr(reader, "get_created_event", None)):
            raise TypeError("reader must expose get_created_event")
        if classification_service is not None and any(
            not callable(getattr(classification_service, name, None))
            for name in ("get_decision", "record_npc_decision")
        ):
            raise TypeError("classification service must expose decision lookup and NPC writer")
        self.reader = reader
        self.classification_service = classification_service

    def handle(self, work: EventWork, world_tick: int) -> HandlerReceipt:
        match = _INCIDENT_REF.fullmatch(work.source_ref or "")
        if (
            work.owner_domain != "police"
            or work.handler_key != "bp12:incident:created"
            or work.handler_version != 1
            or work.schema_version != 1
            or work.source_division != "bp12"
            or work.event_code != "INCIDENT_CREATED"
            or match is None
            or work.causation_event_id is None
        ):
            return HandlerReceipt(
                False, error_code="incident_created_contract_invalid",
                retry_after_tick=world_tick, retryable=False,
            )
        incident_id = int(match.group(1))
        record = self.reader.get_created_event(incident_id)
        if record is None:
            return HandlerReceipt(
                False, error_code="incident_created_record_not_found",
                retry_after_tick=world_tick, retryable=False,
            )
        if (
            record["incident_id"] != incident_id
            or record["created_event_id"] != work.causation_event_id
            or not isinstance(record["incident_ref"], str)
            or not record["incident_ref"].strip()
        ):
            return HandlerReceipt(
                False, error_code="incident_created_provenance_mismatch",
                retry_after_tick=world_tick, retryable=False,
            )
        if self.classification_service is not None:
            category_code = record.get("category_code")
            category_code = category_code.upper() if isinstance(category_code, str) else None
            from runtime.bp13_crime_classification import CRIME_CATEGORIES, NON_CRIME_CATEGORIES
            if category_code not in CRIME_CATEGORIES and category_code not in NON_CRIME_CATEGORIES:
                category_code = None
            created_tick = record.get("created_tick")
            if type(created_tick) is not int or created_tick < 0:
                return HandlerReceipt(
                    False, error_code="bp13_classification_tick_unavailable",
                    retry_after_tick=world_tick, retryable=True,
                )
            decision_ref = f"BP13-INCIDENT-{incident_id}-INITIAL"
            expected = {
                "source_type": "incident", "source_ref": f"incident:{incident_id}",
                "incident_id": incident_id, "category_code": category_code,
                "family_code": None, "status": "PROVISIONAL",
                "actor_ref": "npc-director:main", "effective_tick": created_tick,
            }
            try:
                existing = self.classification_service.get_decision(decision_ref)
                if existing is None:
                    reason = (
                        "Initial NPC Director classification from the explicit BP12 category code."
                        if category_code is not None else
                        "BP12 supplied no recognised BP13 category code; retained as unclassified."
                    )
                    self.classification_service.record_npc_decision(
                        decision_ref=decision_ref, actor_ref="npc-director:main",
                        source_type="incident", source_ref=f"incident:{incident_id}",
                        incident_id=incident_id, category_code=category_code,
                        family_code=None, status="PROVISIONAL", reason=reason,
                        effective_tick=created_tick,
                    )
                elif any(existing.get(key) != value for key, value in expected.items()):
                    return HandlerReceipt(
                        False, error_code="bp13_initial_classification_conflict",
                        retry_after_tick=world_tick, retryable=False,
                    )
            except Exception:
                return HandlerReceipt(
                    False, error_code="bp13_initial_classification_unavailable",
                    retry_after_tick=world_tick, retryable=True,
                )
        return HandlerReceipt(
            True, outcome_ref=f"bp12:incident:{record['incident_ref']}"
        )


def bp12_incident_created_handler_spec(reader, classification_service=None) -> HandlerSpec:
    reconciler = BP12IncidentCreatedReconciler(reader, classification_service)
    return HandlerSpec(
        owner_domain="police",
        handler_key="bp12:incident:created",
        handler_version=1,
        event_codes=frozenset({"INCIDENT_CREATED"}),
        schema_versions=frozenset({1}),
        permission_action="reconcile_incident_created",
        handle=reconciler.handle,
    )
