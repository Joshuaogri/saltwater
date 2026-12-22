"""Trusted PostgreSQL adapter for the BP16 investigation ledger."""
from __future__ import annotations

import json
import hashlib
from dataclasses import replace
from contextlib import contextmanager
from typing import Any, Callable, Iterator, Mapping

from runtime.bp16_investigation import Investigation, investigation_snapshot, restore_investigation


class PostgresInvestigationPortError(RuntimeError):
    """The BP16 investigation persistence boundary failed."""


class PostgresBP16LocationReferenceValidator:
    """Resolve in-city scenes through BP02; off-map references remain context only."""

    def validate_in_transaction(self, conn, location_ref: str) -> None:
        if not isinstance(location_ref, str) or not location_ref.strip():
            raise ValueError("scene location_ref is required")
        if location_ref.startswith("offmap:"):
            parts = location_ref.split(":", 2)
            if len(parts) != 3 or not parts[1].strip() or not parts[2].strip():
                raise ValueError("off-map scene context is malformed")
            return
        if not location_ref.startswith("bp02:"):
            raise ValueError("scene location must resolve through BP02 or be explicitly off-map")
        with conn.cursor() as cur:
            cur.execute("SELECT sw_geo.resolve_bp02_location(%s)", (location_ref,))
            row = cur.fetchone()
        if not row or type(row[0]) is not int or row[0] <= 0:
            raise ValueError("scene location does not resolve to a canonical BP02 spatial ID")


class PostgresInvestigationPort:
    """Small BP38/BP39-facing adapter; SQL owns atomicity and event append."""

    def __init__(self, connect: Callable[[], Any], location_validator: Any | None = None):
        if not callable(connect):
            raise TypeError("connect must be a trusted connection factory")
        if location_validator is None:
            location_validator = PostgresBP16LocationReferenceValidator()
        if not callable(getattr(location_validator, "validate_in_transaction", None)):
            raise TypeError("location_validator must provide validate_in_transaction")
        self._connect = connect
        self._location_validator = location_validator

    @staticmethod
    def _text(value: str, field: str, maximum: int = 200) -> str:
        if not isinstance(value, str) or not value.strip() or len(value) > maximum:
            raise ValueError(f"{field} must be non-empty text of at most {maximum} characters")
        return value.strip()

    def save_in_transaction(self, conn, investigation: Investigation, *, expected_version: int,
                            actor_ref: str, authority_ref: str, tick: int,
                            reason: str, idempotency_key: str) -> dict:
        """Persist BP16 snapshot and every BP15 chronology projection on a caller-owned transaction."""
        if not isinstance(investigation, Investigation):
            raise ValueError("investigation must be a BP16 Investigation")
        authority = self._text(authority_ref, "authority_ref")
        events = tuple(
            replace(event, authority_ref=(
                self._text(event.authority_ref, "event.authority_ref")
                if event.authority_ref is not None else authority
            ))
            for event in investigation.events
        )
        if not events or any(not event.authority_ref for event in events):
            raise ValueError("every persisted BP16 event requires an authority basis")
        investigation = replace(investigation, events=events)
        if type(expected_version) is not int or expected_version < 0:
            raise ValueError("expected_version must be a non-negative integer")
        if type(tick) is not int or tick < investigation.created_tick:
            raise ValueError("tick must be a non-negative tick at or after creation")
        for item in investigation.items:
            attributes = dict(item.attributes)
            if item.kind == "SCENE" or "location_ref" in attributes:
                self._location_validator.validate_in_transaction(
                    conn, attributes.get("location_ref")
                )
        snapshot = investigation_snapshot(investigation)
        try:
            encoded = json.dumps(snapshot, sort_keys=True, separators=(",", ":"), allow_nan=False)
        except (TypeError, ValueError) as exc:
            raise ValueError("investigation snapshot must be finite JSON") from exc
        if len(encoded.encode("utf-8")) > 1048576:
            raise ValueError("investigation snapshot exceeds 1 MiB")
        actor = self._text(actor_ref, "actor_ref")
        reason = self._text(reason, "reason", 1000)
        key = self._text(idempotency_key, "idempotency_key", 160)
        refs = list(investigation.source_refs)
        try:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT investigation_id,record_version,replayed
                       FROM sw_police.save_investigation_snapshot(
                         %s,%s,%s,%s::jsonb,%s,%s,%s,%s::text[],%s
                       )""",
                    (investigation.investigation_id, investigation.case_id,
                     expected_version, encoded, actor, tick, reason, refs, key),
                )
                row = cur.fetchone()
                if row is None:
                    raise PostgresInvestigationPortError("BP16 writer returned no result")
                for event in investigation.events:
                    projection_key = "bp16-projection:" + hashlib.sha256(
                        f"{investigation.investigation_id}:{event.event_id}".encode("utf-8")
                    ).hexdigest()
                    cur.execute(
                        """SELECT case_id,case_event_id,replayed
                           FROM sw_police.record_investigation_activity(
                             %s,%s,%s,%s,%s,%s,%s,%s::text[],%s
                           )""",
                        (investigation.case_id, investigation.investigation_id,
                         event.event_id, event.kind, event.actor_ref, event.tick,
                         event.reason, list(event.source_refs), projection_key),
                    )
                    if cur.fetchone() is None:
                        raise PostgresInvestigationPortError(
                            "BP15 chronology projection returned no result"
                        )
            return dict(zip(("investigation_id", "record_version", "replayed"), row))
        except PostgresInvestigationPortError:
            raise
        except Exception as exc:
            raise PostgresInvestigationPortError("BP16 investigation save failed") from exc

    @contextmanager
    def transaction(self) -> Iterator[Any]:
        """Yield one caller-owned transaction for coordinated BP16/BP09 writes.

        The caller must keep every participating write on this connection and
        allow the context to exit normally before reporting success. Exceptions
        propagate so the connection context rolls the transaction back.
        """
        try:
            with self._connect() as conn:
                yield conn
        except Exception as exc:
            if isinstance(exc, (ValueError, TypeError, PostgresInvestigationPortError)):
                raise
            raise PostgresInvestigationPortError("BP16 shared transaction failed") from exc

    def save(self, investigation: Investigation, *, expected_version: int,
             actor_ref: str, authority_ref: str, tick: int,
             reason: str, idempotency_key: str) -> dict:
        try:
            with self.transaction() as conn:
                return self.save_in_transaction(conn, investigation,
                    expected_version=expected_version, actor_ref=actor_ref,
                    authority_ref=authority_ref, tick=tick,
                    reason=reason, idempotency_key=idempotency_key)
        except PostgresInvestigationPortError:
            raise
        except (ValueError, TypeError):
            raise
        except Exception as exc:
            raise PostgresInvestigationPortError("BP16 investigation save failed") from exc

    def get_versioned(self, investigation_id: str) -> tuple[Investigation, int] | None:
        """Read the domain snapshot and its independent PostgreSQL optimistic version."""
        investigation_id = self._text(investigation_id, "investigation_id", 128)
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT record_version,snapshot FROM sw_police.investigation_record
                           WHERE investigation_id=%s""", (investigation_id,)
                    )
                    row = cur.fetchone()
            if row is None:
                return None
            snapshot = row[1]
            if isinstance(snapshot, str):
                snapshot = json.loads(snapshot)
            return restore_investigation(snapshot), int(row[0])
        except Exception as exc:
            raise PostgresInvestigationPortError("BP16 investigation read failed") from exc

    def get(self, investigation_id: str) -> Investigation | None:
        result = self.get_versioned(investigation_id)
        return result[0] if result is not None else None

    def bind_checkpoint(self, checkpoint_id: str, investigation_id: str,
                        expected_version: int) -> dict:
        """Bind the current BP16 snapshot to a BP39 checkpoint manifest."""
        if not isinstance(checkpoint_id, str) or not checkpoint_id.strip():
            raise ValueError("checkpoint_id is required")
        investigation_id = self._text(investigation_id, "investigation_id", 128)
        if type(expected_version) is not int or expected_version < 1:
            raise ValueError("expected_version must be positive")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT sw_police.bind_investigation_checkpoint(%s,%s,%s)",
                        (checkpoint_id, investigation_id, expected_version),
                    )
                    result = cur.fetchone()[0]
            if isinstance(result, str):
                result = json.loads(result)
            return result
        except Exception as exc:
            raise PostgresInvestigationPortError("BP16/BP39 checkpoint binding failed") from exc

    def validate_checkpoint_binding(self, checkpoint_id: str,
                                    investigation_id: str) -> dict:
        """Verify BP16 snapshot/version/event/source continuity after BP39 restore."""
        if not isinstance(checkpoint_id, str) or not checkpoint_id.strip():
            raise ValueError("checkpoint_id is required")
        investigation_id = self._text(investigation_id, "investigation_id", 128)
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT sw_police.validate_investigation_checkpoint(%s,%s)",
                        (checkpoint_id, investigation_id),
                    )
                    result = cur.fetchone()[0]
            if isinstance(result, str):
                result = json.loads(result)
            return result
        except Exception as exc:
            raise PostgresInvestigationPortError("BP16/BP39 checkpoint validation failed") from exc

    def find_idempotent_snapshot(self, investigation_id: str,
                                 idempotency_key: str) -> dict | None:
        """Find the exact durable snapshot written by an earlier command key."""
        investigation_id = self._text(investigation_id, "investigation_id", 128)
        key = self._text(idempotency_key, "idempotency_key", 160)
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT e.actor_ref,e.effective_tick,e.reason,e.source_refs,
                                  e.event_payload,r.record_version
                           FROM sw_police.investigation_event e
                           JOIN sw_police.investigation_record r
                             ON r.investigation_id=e.investigation_id
                           WHERE e.investigation_id=%s AND e.idempotency_key=%s""",
                        (investigation_id, key),
                    )
                    row = cur.fetchone()
            if row is None:
                return None
            snapshot = row[4]
            if isinstance(snapshot, str):
                snapshot = json.loads(snapshot)
            if not isinstance(snapshot, Mapping):
                raise PostgresInvestigationPortError(
                    "BP16 idempotent snapshot payload is not an object"
                )
            return {
                "actor_ref": row[0], "effective_tick": int(row[1]),
                "reason": row[2], "source_refs": tuple(row[3]),
                "snapshot": snapshot, "record_version": int(row[5]),
            }
        except PostgresInvestigationPortError:
            raise
        except Exception as exc:
            raise PostgresInvestigationPortError(
                "BP16 idempotent snapshot lookup failed"
            ) from exc

    def history(self, investigation_id: str) -> tuple[dict, ...]:
        investigation_id = self._text(investigation_id, "investigation_id", 128)
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT event_id,event_kind,actor_ref,effective_tick,reason,
                                  source_refs,idempotency_key,event_payload
                           FROM sw_police.investigation_event
                           WHERE investigation_id=%s ORDER BY effective_tick,event_id""",
                        (investigation_id,),
                    )
                    rows = cur.fetchall()
            fields = ("event_id", "event_kind", "actor_ref", "effective_tick", "reason",
                      "source_refs", "idempotency_key", "event_payload")
            return tuple(dict(zip(fields, row)) for row in rows)
        except Exception as exc:
            raise PostgresInvestigationPortError("BP16 investigation history read failed") from exc
