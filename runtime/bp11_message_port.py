"""PostgreSQL adapter for BP11 text-message, interagency and outage commands."""
from __future__ import annotations

import json
from typing import Any, Callable
from uuid import UUID


class PostgresMessagePortError(RuntimeError):
    """The BP11 message transport database command failed."""


class PostgresMessagePort:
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
                raise PostgresMessagePortError("BP11 transport writer returned no row")
            connection.commit()
            return row
        except Exception:
            connection.rollback()
            raise
        finally:
            connection.close()

    def send_message(self, **payload: Any) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.send_message(%s,%s,%s,%s,%s::smallint,%s,%s::bigint,%s,%s)",
            (
                payload["channel_ref"], payload["sender_ref"],
                payload["recipient_refs"], payload["body_text"],
                payload["priority"], payload["access_class"],
                payload["effective_tick"], payload["idempotency_key"],
                payload["actor_ref"],
            ),
        )
        return {"message_id": row[0], "delivery_state": row[1], "replayed": bool(row[2])}

    def record_message_delivery(self, message_id: UUID, **payload: Any) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.record_message_delivery(%s,%s,%s,%s::bigint,%s,%s,%s)",
            (
                message_id, payload["recipient_ref"], payload["delivery_state"],
                payload["effective_tick"], payload["source_ref"],
                payload["idempotency_key"], payload["actor_ref"],
            ),
        )
        return {
            "message_id": row[0], "delivery_state": row[1],
            "event_id": row[2], "replayed": bool(row[3]),
        }

    def acknowledge_message(self, message_id: UUID, **payload: Any) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.acknowledge_message(%s,%s,%s::bigint,%s,%s,%s)",
            (
                message_id, payload["recipient_ref"], payload["effective_tick"],
                payload.get("acknowledgement_text"), payload["idempotency_key"],
                payload["actor_ref"],
            ),
        )
        return {
            "message_id": row[0], "state": row[1],
            "event_id": row[2], "replayed": bool(row[3]),
        }

    def relay_message(self, message_id: UUID, **payload: Any) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.relay_message(%s,%s,%s,%s,%s::bigint,%s,%s)",
            (
                message_id, payload["relay_actor_ref"], payload["channel_ref"],
                payload["recipient_refs"], payload["effective_tick"],
                payload["idempotency_key"], payload["actor_ref"],
            ),
        )
        return {
            "message_id": row[0], "parent_message_id": row[1],
            "delivery_state": row[2], "replayed": bool(row[3]),
        }

    def record_message_misdirection(self, message_id: UUID, **payload: Any) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.record_message_misdirection(%s,%s,%s,%s,%s::bigint,%s,%s,%s)",
            (
                message_id, payload["actual_recipient_ref"],
                payload["intended_recipient_ref"], payload["actor_ref"],
                payload["effective_tick"], payload["reason"],
                payload["source_ref"], payload["idempotency_key"],
            ),
        )
        return {
            "misdirection_id": row[0], "message_id": row[1],
            "disclosure_flagged": bool(row[2]), "replayed": bool(row[3]),
        }

    def record_message_misdirection_correction(
        self, misdirection_id: UUID, correction_message_id: UUID, **payload: Any
    ) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.record_message_misdirection_correction(%s,%s,%s,%s::bigint,%s,%s,%s)",
            (
                misdirection_id, correction_message_id, payload["actor_ref"],
                payload["effective_tick"], payload["reason"],
                payload["source_ref"], payload["idempotency_key"],
            ),
        )
        return {
            "misdirection_id": row[0],
            "correction_message_id": row[1],
            "replayed": bool(row[2]),
        }

    def create_interagency_request(self, **payload: Any) -> dict:
        disclosed = json.dumps(payload["disclosed_refs"], separators=(",", ":"))
        row = self._execute(
            "SELECT * FROM sw_comms.create_interagency_request(%s,%s,%s,%s,%s::smallint,%s::jsonb,%s::bigint,%s,%s)",
            (
                payload["requester_ref"], payload["service_ref"],
                payload["request_text"], payload.get("location_ref"),
                payload["priority"], disclosed, payload["effective_tick"],
                payload["idempotency_key"], payload["actor_ref"],
            ),
        )
        return {"request_id": row[0], "state": row[1], "eta": row[2], "replayed": bool(row[3])}

    def transition_interagency_request(self, request_id: UUID, **payload: Any) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.transition_interagency_request(%s,%s,%s,%s,%s::bigint,%s,%s,%s)",
            (
                request_id, payload["expected_state"], payload["event_type"],
                payload["recipient_ref"], payload["effective_tick"],
                payload["response_text"], payload["idempotency_key"],
                payload["actor_ref"],
            ),
        )
        return {
            "request_id": row[0], "state": row[1],
            "responsibility_transfers": bool(row[2]), "replayed": bool(row[3]),
        }

    def record_outage(self, **payload: Any) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.record_service_outage(%s,%s,%s,%s,%s::bigint,%s,%s)",
            (
                payload["service_code"], payload["affected_scope"],
                payload["source_ref"], payload["impact_text"],
                payload["effective_tick"], payload["idempotency_key"],
                payload["actor_ref"],
            ),
        )
        return {"outage_id": row[0], "state": row[1], "replayed": bool(row[2])}

    def record_recovery_provisional(self, outage_id: UUID, **payload: Any) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.record_service_recovery_provisional(%s,%s,%s,%s::bigint,%s,%s)",
            (
                outage_id, payload["actor_ref"], payload["source_ref"],
                payload["effective_tick"], payload["reason"],
                payload["idempotency_key"],
            ),
        )
        return {"outage_id": row[0], "state": row[1], "replayed": bool(row[2])}

    def recover_outage(self, outage_id: UUID, **payload: Any) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.confirm_service_recovery(%s,%s,%s,%s::bigint,%s,%s)",
            (
                outage_id, payload["confirmer_ref"],
                payload["confirmation_source_ref"], payload["effective_tick"],
                payload["idempotency_key"], payload["actor_ref"],
            ),
        )
        return {"outage_id": row[0], "state": row[1], "replayed": bool(row[2])}
