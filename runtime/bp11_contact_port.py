"""PostgreSQL adapter for the BP11 contact intake command service."""
from __future__ import annotations

import json
from typing import Any, Callable
from uuid import UUID


class PostgresContactPortError(RuntimeError):
    """The BP11 contact database command failed."""


class PostgresContactPort:
    """Thin adapter to sw_comms controlled functions; no direct table DML."""

    _RESULTING_STATE = {
        "ContactQueued": "queued",
        "ContactAnswered": "answered",
        "CallAssessed": "assessed",
        "ContactTransferRequested": "transfer_pending",
        "ContactTransferAcknowledged": "transferred",
        "ContactEnded": "ended",
        "ContactAbandoned": "abandoned",
        "ContactClosed": "closed",
    }

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted connection factory")
        self._connect = connect

    def _execute(self, sql: str, params: tuple) -> tuple:
        connection = self._connect()
        try:
            with connection.cursor() as cursor:
                cursor.execute(sql, params)
                row = cursor.fetchone()
            if row is None:
                raise PostgresContactPortError("BP11 contact writer returned no row")
            connection.commit()
            return row
        except Exception:
            connection.rollback()
            raise
        finally:
            connection.close()

    def _execute_mappings(self, sql: str, params: tuple, *, many: bool) -> list[dict]:
        connection = self._connect()
        try:
            with connection.cursor() as cursor:
                cursor.execute(sql, params)
                names = [
                    item.name if hasattr(item, "name") else item[0]
                    for item in cursor.description
                ]
                rows = cursor.fetchall() if many else [cursor.fetchone()]
            if not many and (not rows or rows[0] is None):
                raise PostgresContactPortError("BP11 contact reader returned no row")
            connection.commit()
            return [dict(zip(names, row)) for row in rows if row is not None]
        except Exception:
            connection.rollback()
            raise
        finally:
            connection.close()

    def read_contact(
        self, contact_id: UUID, *, actor_ref: str, purpose: str,
        effective_tick: int, idempotency_key: str,
    ) -> dict:
        rows = self._execute_mappings(
            "SELECT * FROM sw_comms.read_contact(%s,%s,%s,%s,%s)",
            (contact_id, actor_ref, purpose, effective_tick, idempotency_key),
            many=False,
        )
        return rows[0]

    def list_contact_queue(
        self, *, actor_ref: str, purpose: str, effective_tick: int,
        idempotency_key: str, limit: int,
    ) -> list[dict]:
        return self._execute_mappings(
            "SELECT * FROM sw_comms.read_contact_queue(%s,%s,%s,%s,%s)",
            (actor_ref, purpose, effective_tick, idempotency_key, limit),
            many=True,
        )

    def record_callback_attempt(self, contact_id: UUID, **payload: Any) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.record_callback_attempt(%s,%s,%s,%s,%s,%s::bigint,%s,%s)",
            (
                contact_id, payload["callback_ref"], payload["actor_ref"],
                payload["outcome"], payload["source_ref"],
                payload["effective_tick"], payload["reason"],
                payload["idempotency_key"],
            ),
        )
        return {
            "callback_attempt_id": row[0], "outcome": row[1],
            "replayed": bool(row[2]),
        }

    def link_business_caller(
        self, contact_id: UUID, *, business_id: str, actor_ref: str,
        effective_tick: int, reason: str, idempotency_key: str,
    ) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.link_contact_business_caller(%s,%s,%s,%s::bigint,%s,%s)",
            (contact_id, business_id, actor_ref, effective_tick, reason, idempotency_key),
        )
        return {"contact_id": row[0], "business_id": row[1], "replayed": bool(row[2])}

    def link_person_caller(
        self, contact_id: UUID, *, person_id: int, actor_ref: str,
        effective_tick: int, reason: str, idempotency_key: str,
    ) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.link_contact_person_caller(%s,%s::integer,%s,%s::bigint,%s,%s)",
            (contact_id, person_id, actor_ref, effective_tick, reason, idempotency_key),
        )
        return {"contact_id": row[0], "person_id": row[1], "replayed": bool(row[2])}

    def record_test_traffic_disposition(
        self, contact_id: UUID, *, actor_ref: str, effective_tick: int,
        reason: str, source_ref: str, idempotency_key: str,
    ) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.record_test_traffic_disposition(%s,%s,%s::bigint,%s,%s,%s)",
            (contact_id, actor_ref, effective_tick, reason, source_ref, idempotency_key),
        )
        return {"contact_id": row[0], "disposition_code": row[1], "replayed": bool(row[2])}

    def create_contact(self, **payload: Any) -> dict:
        params = (
            payload["channel"], payload["source_ref"], payload["received_tick"],
            payload["idempotency_key"], payload["actor_ref"],
            payload.get("caller_ref"), payload.get("caller_claim"),
            payload["anonymous"], payload.get("callback_ref"),
            payload.get("raw_location"), payload["location_confidence"],
            payload.get("canonical_location_ref"), payload.get("body_text"),
            payload.get("language_code"), payload.get("accessibility_need"),
            payload["test_contact"], payload["command_fingerprint"],
        )
        row = self._execute(
            "SELECT * FROM sw_comms.create_contact("
            "%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)",
            params,
        )
        return {
            "contact_id": row[0],
            "state": row[1],
            "replayed": bool(row[2]),
        }

    def transition_contact(self, contact_id: UUID, **command: Any) -> dict:
        event_type = command["event_type"]
        resulting_state = self._RESULTING_STATE.get(event_type)
        if resulting_state is None:
            raise PostgresContactPortError("unsupported BP11 contact event type")
        payload = json.dumps(command.get("attributes") or {}, sort_keys=True, separators=(",", ":"))
        row = self._execute(
            "SELECT * FROM sw_comms.transition_contact("
            "%s,%s,%s,%s,%s,%s,%s,%s,%s::jsonb)",
            (
                contact_id, command["expected_state"], event_type, resulting_state,
                command["actor_ref"], command["effective_tick"], command["reason"],
                command["idempotency_key"], payload,
            ),
        )
        return {
            "contact_id": row[0],
            "state": row[1],
            "event_id": row[2],
            "replayed": bool(row[3]),
        }

    def correct_contact_location(self, contact_id: UUID, **command: Any) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.correct_contact_location("
            "%s,%s,%s,%s,%s,%s,%s,%s)",
            (
                contact_id, command["actor_ref"], command["raw_location"],
                command["confidence"], command.get("canonical_location_ref"),
                command["reason"], command["effective_tick"],
                command["idempotency_key"],
            ),
        )
        return {
            "contact_id": row[0],
            "versioned": bool(row[1]),
            "event_id": row[2],
            "replayed": bool(row[3]),
        }
