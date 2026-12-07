"""Read-only BP11 restart reconciliation for the NPC Director."""

from __future__ import annotations

from typing import Any, Callable


class BP11RecoverySnapshotError(RuntimeError):
    """Raised when the durable restart queue is missing or malformed."""


class PostgresBP11RecoveryReader:
    """Read unfinished BP11 work without mutating or auto-resuming it."""

    def __init__(self, connect: Callable[[], Any]) -> None:
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    def snapshot(self) -> dict:
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    SELECT work_item_kind,work_item_ref,actor_ref,work_state,
                           effective_tick,recovery_action,source_ref
                    FROM sw_comms.bp11_recovery_work_item_extended
                    ORDER BY effective_tick,work_item_kind,work_item_ref
                    """
                )
                rows = cur.fetchall()
        items = []
        for row in rows:
            if not isinstance(row, (tuple, list)) or len(row) != 7:
                raise BP11RecoverySnapshotError("Recovery view returned a malformed row.")
            kind, ref, actor, state, tick, action, source = row
            if not all(isinstance(value, str) and value.strip() for value in (
                kind, ref, state, action, source
            )):
                raise BP11RecoverySnapshotError("Recovery view omitted a required work reference.")
            if actor is not None and (not isinstance(actor, str) or not actor.strip()):
                raise BP11RecoverySnapshotError("Recovery view returned an invalid actor reference.")
            if type(tick) is not int or tick < 0:
                raise BP11RecoverySnapshotError("Recovery view returned an invalid effective tick.")
            items.append({
                "work_item_kind": kind,
                "work_item_ref": ref,
                "actor_ref": actor,
                "work_state": state,
                "effective_tick": tick,
                "recovery_action": action,
                "source_ref": source,
                "requires_owner_reconciliation": True,
            })
        return {
            "status": "reconciliation_required" if items else "clear",
            "item_count": len(items),
            "items": tuple(items),
            "automatic_resume": False,
        }
