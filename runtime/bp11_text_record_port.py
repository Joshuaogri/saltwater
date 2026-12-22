"""PostgreSQL adapter for BP11 text-record/version/access commands."""
from __future__ import annotations

from typing import Any, Callable
from uuid import UUID


class PostgresTextRecordPortError(RuntimeError):
    """The BP11 text-record database command failed."""


class PostgresTextRecordPort:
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
                raise PostgresTextRecordPortError("BP11 text-record writer returned no row")
            connection.commit()
            return row
        except Exception:
            connection.rollback()
            raise
        finally:
            connection.close()

    def _execute_mapping(self, sql: str, params: tuple) -> dict:
        connection = self._connect()
        try:
            with connection.cursor() as cursor:
                cursor.execute(sql, params)
                names = [
                    item.name if hasattr(item, "name") else item[0]
                    for item in cursor.description
                ]
                row = cursor.fetchone()
            if row is None:
                raise PostgresTextRecordPortError("BP11 text-record reader returned no row")
            connection.commit()
            return dict(zip(names, row))
        except Exception:
            connection.rollback()
            raise
        finally:
            connection.close()

    def create_text_record(self, **payload: Any) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.create_text_record("
            "%s,%s,%s,%s,%s,%s::bigint,%s,%s,%s,%s,%s,%s)",
            (
                payload["source_ref"], payload["source_type"], payload["text_kind"],
                payload["content_text"], payload["actor_ref"], payload["effective_tick"],
                payload["idempotency_key"], payload.get("speaker_ref"),
                payload.get("speaker_claim"), payload["speaker_confidence"],
                payload.get("language_code"), payload["access_class"],
            ),
        )
        return {"text_record_id": row[0], "version": row[1], "replayed": bool(row[2])}

    def record_text_capture_gap(self, **payload: Any) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.record_text_capture_gap(%s,%s,%s,%s::bigint,%s::bigint,%s,%s::bigint,%s,%s)",
            (
                payload["source_ref"], payload["source_type"], payload["gap_kind"],
                payload["start_tick"], payload.get("end_tick"), payload["actor_ref"],
                payload["effective_tick"], payload["reason"], payload["idempotency_key"],
            ),
        )
        return {"gap_id": row[0], "gap_kind": row[1], "replayed": bool(row[2])}

    def correct_text_record(self, record_id: UUID, **payload: Any) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.correct_text_record(%s,%s,%s,%s,%s::bigint,%s)",
            (
                record_id, payload["corrected_text"], payload["editor_ref"],
                payload["reason"], payload["effective_tick"], payload["idempotency_key"],
            ),
        )
        return {"text_record_id": row[0], "version": row[1], "replayed": bool(row[2])}

    def read_text_record(self, record_id: UUID, **payload: Any) -> dict:
        return self._execute_mapping(
            "SELECT * FROM sw_comms.read_text_record(%s,%s,%s,%s::bigint,%s)",
            (
                record_id, payload["actor_ref"], payload["purpose"],
                payload["effective_tick"], payload["idempotency_key"],
            ),
        )

    def export_text_record(self, record_id: UUID, **payload: Any) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.export_text_record(%s,%s,%s,%s,%s::bigint,%s,%s)",
            (
                record_id, payload["purpose"], payload["recipient_ref"],
                payload["export_format"], payload["effective_tick"],
                payload["idempotency_key"], payload["actor_ref"],
            ),
        )
        return {"text_record_id": row[0], "exported": bool(row[1]), "export_event_id": row[2]}

    def get_retention_status(self, record_id: UUID, **payload: Any) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.get_text_retention_status(%s,%s,%s,%s::bigint,%s)",
            (
                record_id, payload["actor_ref"], payload["purpose"],
                payload["effective_tick"], payload["idempotency_key"],
            ),
        )
        return {
            "text_record_id": row[0], "policy_owner": row[1],
            "automatic_expiry": bool(row[2]), "status": row[3],
        }
