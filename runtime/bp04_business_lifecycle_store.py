"""Controlled persistence seam for BP04 NPC business lifecycle events.

The caller must pass BP42 authorisation before invoking this adapter. The
connection factory must use sw_game_command. No direct table DML is performed.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable, Mapping

from runtime.bp04_business_lifecycle import plan_business_lifecycle_event


class BP04BusinessLifecycleStoreError(RuntimeError):
    pass


@dataclass(frozen=True, slots=True)
class BusinessLifecycleWriteResult:
    event_id: str
    replayed: bool


class PostgresBusinessLifecycleWriter:
    _SQL = """
        SELECT event_id, replayed
        FROM sw_property.record_business_operational_event(
          %s, %s, %s, %s, %s, %s, %s, %s, %s
        )
    """

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    def record(self, event: Mapping[str, Any]) -> BusinessLifecycleWriteResult:
        required = (
            "business_id", "establishment_id", "event_type", "effective_tick",
            "recorded_tick", "actor_ref", "source_ref", "idempotency_key",
            "event_payload",
        )
        if not isinstance(event, Mapping) or any(key not in event for key in required):
            raise BP04BusinessLifecycleStoreError("incomplete BP04 lifecycle event")
        values = tuple(event[key] for key in required)
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(self._SQL, values)
                    row = cur.fetchone()
        except Exception as exc:
            raise BP04BusinessLifecycleStoreError(
                "BP04 lifecycle event writer unavailable or request rejected"
            ) from exc
        if (not row or len(row) != 2 or not isinstance(row[0], (str, bytes))
                or type(row[1]) is not bool):
            raise BP04BusinessLifecycleStoreError("invalid BP04 lifecycle writer response")
        event_id = row[0].decode() if isinstance(row[0], bytes) else row[0]
        if not event_id.strip():
            raise BP04BusinessLifecycleStoreError("empty BP04 lifecycle event ID")
        return BusinessLifecycleWriteResult(event_id, row[1])


class BP04BusinessLifecycleService:
    """NPC Director-only planner and BP42-gated persistence orchestration."""

    def __init__(self, *, writer: Any, authorize: Callable[[str, str, str], bool]):
        if not callable(getattr(writer, "record", None)):
            raise TypeError("writer must expose record(event)")
        if not callable(authorize):
            raise TypeError("authorize must be callable")
        self._writer = writer
        self._authorize = authorize

    def process(self, business: Mapping[str, Any], *, actor_kind: str,
                actor_ref: str, world_tick: int):
        if actor_kind != "npc_director" or not actor_ref.startswith("npc-director:"):
            raise PermissionError("only the NPC Director may process business lifecycle events")
        business_id = business.get("business_id") if isinstance(business, Mapping) else None
        if not isinstance(business_id, str) or not business_id.strip():
            raise ValueError("existing BP04 business_id is required")
        try:
            if self._authorize("npc.business.lifecycle.persist",
                               f"business:{business_id}", "bp04_business_lifecycle") is not True:
                raise PermissionError("BP42 denied BP04 business lifecycle persistence")
        except PermissionError:
            raise
        except Exception as exc:
            raise PermissionError("BP42 authorisation service unavailable") from exc
        event = plan_business_lifecycle_event(business, world_tick=world_tick)
        if event is None:
            return None
        if event["actor_ref"] != actor_ref:
            event = dict(event)
            event["actor_ref"] = actor_ref
        return self._writer.record(event)
