"""Controlled PostgreSQL adapter for BP11 operator console sessions."""
from __future__ import annotations

from typing import Any
from uuid import UUID


class PostgresOperatorConsoleSessionPort:
    def __init__(self, connect):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    def _execute(self, sql: str, params: tuple[Any, ...]):
        conn = self._connect()
        try:
            with conn.cursor() as cur:
                cur.execute(sql, params)
                row = cur.fetchone()
            conn.commit()
            return row
        except Exception:
            conn.rollback()
            raise
        finally:
            conn.close()

    def open_session(self, **payload: Any) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.open_operator_console_session(%s,%s,%s,%s::bigint,%s,%s)",
            (
                payload["console_ref"], payload["actor_ref"], payload["role_code"],
                payload["effective_tick"], payload["reason"], payload["idempotency_key"],
            ),
        )
        return {"session_id": row[0], "state": row[1], "replayed": bool(row[2])}

    def resume_session(self, **payload: Any) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.resume_operator_console_session(%s,%s,%s,%s::bigint,%s,%s)",
            (
                payload["actor_ref"], payload["console_ref"], payload["role_code"],
                payload["effective_tick"], payload["reason"], payload["idempotency_key"],
            ),
        )
        return {
            "session_id": row[0], "console_ref": row[1], "role_code": row[2],
            "state": row[3], "replayed": bool(row[4]),
        }

    def close_session(self, session_id: UUID, **payload: Any) -> dict:
        row = self._execute(
            "SELECT * FROM sw_comms.close_operator_console_session(%s,%s,%s::bigint,%s,%s)",
            (
                session_id, payload["actor_ref"], payload["effective_tick"],
                payload["reason"], payload["idempotency_key"],
            ),
        )
        return {"session_id": row[0], "state": row[1], "replayed": bool(row[2])}
