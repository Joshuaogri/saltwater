"""PostgreSQL adapter for BP11-to-BP12 contact incident linkage."""
from __future__ import annotations

from typing import Any, Callable
from uuid import UUID


class PostgresCadPortError(RuntimeError):
    """The BP11/BP12 CAD bridge database command failed."""


class PostgresCadPort:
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
                raise PostgresCadPortError("BP11/BP12 bridge returned no row")
            connection.commit()
            return row
        except Exception:
            connection.rollback()
            raise
        finally:
            connection.close()

    def create_incident_from_contact(self, contact_id: UUID, **payload: Any) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.create_incident_from_contact("
            "%s,%s,%s,%s::smallint,%s,%s,%s,%s::bigint,%s)",
            (
                contact_id, payload["actor_ref"], payload["category_code"],
                payload["priority"], payload["severity_code"],
                payload.get("operator_summary"), payload["reason"],
                payload["effective_tick"], payload["idempotency_key"],
            ),
        )
        return {"contact_id": row[0], "incident_id": row[1], "replayed": bool(row[2])}

    def link_contact_to_incident(
        self, contact_id: UUID, incident_id: int, **payload: Any
    ) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.link_contact_to_incident("
            "%s,%s,%s,%s,%s,%s::bigint,%s)",
            (
                contact_id, incident_id, payload["link_type"],
                payload["actor_ref"], payload["reason"],
                payload["effective_tick"], payload["idempotency_key"],
            ),
        )
        return {
            "contact_id": row[0], "incident_id": row[1],
            "link_type": row[2], "replayed": bool(row[3]),
        }
