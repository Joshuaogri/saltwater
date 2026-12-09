"""Trusted PostgreSQL adapter for the BP15 persistent case ledger."""
from __future__ import annotations

import json
from typing import Any, Callable, Mapping


class PostgresCasePortError(RuntimeError):
    """The BP15 case writer or reader could not complete."""


class PostgresCasePort:
    """Thin adapter; BP15 SQL functions remain the atomic lifecycle authority."""

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted connection factory")
        self._connect = connect

    @staticmethod
    def _text(value: str, field: str, maximum: int = 200) -> str:
        if not isinstance(value, str) or not value.strip() or len(value) > maximum:
            raise ValueError(f"{field} must be non-empty text of at most {maximum} characters")
        return value.strip()

    @staticmethod
    def _tick(value: int) -> int:
        if type(value) is not int or value < 0:
            raise ValueError("tick must be a non-negative integer")
        return value

    def register_case(
        self, *, case_id: str, title: str, creation_basis: str,
        actor_ref: str, tick: int, source_ref: str, idempotency_key: str,
        owner_ref: str | None = None, incident_refs: tuple[str, ...] | list[str] = (),
        classification_decision_ref: str | None = None,
    ) -> dict:
        case_id = self._text(case_id, "case_id", 64)
        title = self._text(title, "title", 300)
        basis = self._text(creation_basis, "creation_basis", 500)
        actor = self._text(actor_ref, "actor_ref")
        source = self._text(source_ref, "source_ref")
        key = self._text(idempotency_key, "idempotency_key", 128)
        tick = self._tick(tick)
        owner = self._text(owner_ref, "owner_ref") if owner_ref is not None else None
        refs = tuple(incident_refs)
        if any(not isinstance(ref, str) or not ref.strip() for ref in refs):
            raise ValueError("incident_refs must contain non-empty typed references")
        if len(refs) != len(set(refs)):
            raise ValueError("incident_refs must be unique")
        classification = (
            self._text(classification_decision_ref, "classification_decision_ref")
            if classification_decision_ref is not None else None
        )
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT case_id,case_state,owner_ref,replayed
                           FROM sw_police.register_case_record(
                             %s,%s,%s,%s,%s::text[],%s,%s,%s,%s,%s
                           )""",
                        (case_id, title, basis, owner, list(refs), classification,
                         actor, tick, source, key),
                    )
                    row = cur.fetchone()
            if row is None:
                raise PostgresCasePortError("BP15 registration writer returned no result")
            return dict(zip(("case_id", "case_state", "owner_ref", "replayed"), row))
        except PostgresCasePortError:
            raise
        except Exception as exc:
            raise PostgresCasePortError("BP15 case registration failed") from exc

    def get_case(self, case_id: str) -> dict | None:
        case_id = self._text(case_id, "case_id", 64)
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT case_id,title,case_state,owner_ref,creation_basis,
                                  incident_refs,classification_decision_ref,created_by,
                                  created_tick,last_event_tick,source_ref,
                                  case_admin_version,case_admin_payload
                           FROM sw_police.case_record WHERE case_id=%s""",
                        (case_id,),
                    )
                    row = cur.fetchone()
            if row is None:
                return None
            return dict(zip(
                ("case_id", "title", "case_state", "owner_ref", "creation_basis",
                 "incident_refs", "classification_decision_ref", "created_by",
                 "created_tick", "last_event_tick", "source_ref",
                 "case_admin_version", "case_admin_payload"),
                row,
            ))
        except Exception as exc:
            raise PostgresCasePortError("BP15 case lookup failed") from exc

    def get_case_history(self, case_id: str) -> tuple[dict, ...]:
        case_id = self._text(case_id, "case_id", 64)
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT case_event_id,event_kind,prior_state,resulting_state,
                                  prior_owner_ref,resulting_owner_ref,actor_ref,
                                  effective_tick,reason,source_ref,idempotency_key,
                                  case_admin_payload
                           FROM sw_police.case_event
                           WHERE case_id=%s ORDER BY effective_tick,case_event_id""",
                        (case_id,),
                    )
                    rows = cur.fetchall()
            fields = ("case_event_id", "event_kind", "prior_state", "resulting_state",
                      "prior_owner_ref", "resulting_owner_ref", "actor_ref",
                      "effective_tick", "reason", "source_ref", "idempotency_key",
                      "case_admin_payload")
            return tuple(dict(zip(fields, row)) for row in rows)
        except Exception as exc:
            raise PostgresCasePortError("BP15 case history lookup failed") from exc

    def save_case_administration(
        self, *, case_id: str, expected_version: int,
        payload: Mapping[str, Any], actor_ref: str, tick: int,
        reason: str, source_ref: str, idempotency_key: str,
    ) -> dict:
        """Persist a complete BP15 administration snapshot with optimistic concurrency."""
        case_id = self._text(case_id, "case_id", 64)
        if type(expected_version) is not int or expected_version < 0:
            raise ValueError("expected_version must be a non-negative integer")
        if not isinstance(payload, Mapping):
            raise ValueError("payload must be a mapping")
        try:
            encoded = json.dumps(dict(payload), sort_keys=True, separators=(",", ":"), allow_nan=False)
        except (TypeError, ValueError) as exc:
            raise ValueError("payload must contain JSON-compatible values") from exc
        if len(encoded.encode("utf-8")) > 32768:
            raise ValueError("case administration payload exceeds 32 KiB")
        actor = self._text(actor_ref, "actor_ref")
        tick = self._tick(tick)
        reason = self._text(reason, "reason", 500)
        source = self._text(source_ref, "source_ref")
        key = self._text(idempotency_key, "idempotency_key", 128)
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT case_id,case_admin_version,replayed
                           FROM sw_police.update_case_administration(
                             %s,%s,%s::jsonb,%s,%s,%s,%s,%s
                           )""",
                        (case_id, expected_version, encoded, actor, tick,
                         reason, source, key),
                    )
                    row = cur.fetchone()
            if row is None:
                raise PostgresCasePortError("BP15 administration writer returned no result")
            return dict(zip(("case_id", "case_admin_version", "replayed"), row))
        except PostgresCasePortError:
            raise
        except Exception as exc:
            raise PostgresCasePortError("BP15 case administration persistence failed") from exc

    def transition_case(
        self, *, case_id: str, expected_state: str, new_state: str,
        actor_ref: str, tick: int, reason: str, source_ref: str,
        idempotency_key: str,
    ) -> dict:
        values = (
            self._text(case_id, "case_id", 64),
            self._text(expected_state, "expected_state", 32),
            self._text(new_state, "new_state", 32),
            self._text(actor_ref, "actor_ref"), self._tick(tick),
            self._text(reason, "reason", 500),
            self._text(source_ref, "source_ref"),
            self._text(idempotency_key, "idempotency_key", 128),
        )
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT case_id,case_state,replayed
                           FROM sw_police.change_case_state(%s,%s,%s,%s,%s,%s,%s,%s)""",
                        values,
                    )
                    row = cur.fetchone()
            if row is None:
                raise PostgresCasePortError("BP15 state writer returned no result")
            return dict(zip(("case_id", "case_state", "replayed"), row))
        except PostgresCasePortError:
            raise
        except Exception as exc:
            raise PostgresCasePortError("BP15 case transition failed") from exc

    def assign_case_owner(
        self, *, case_id: str, expected_owner_ref: str | None,
        new_owner_ref: str, actor_ref: str, tick: int, reason: str,
        source_ref: str, idempotency_key: str,
    ) -> dict:
        case_id = self._text(case_id, "case_id", 64)
        expected = self._text(expected_owner_ref, "expected_owner_ref") if expected_owner_ref is not None else None
        new_owner = self._text(new_owner_ref, "new_owner_ref")
        actor = self._text(actor_ref, "actor_ref")
        tick = self._tick(tick)
        reason = self._text(reason, "reason", 500)
        source = self._text(source_ref, "source_ref")
        key = self._text(idempotency_key, "idempotency_key", 128)
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT case_id,owner_ref,replayed
                           FROM sw_police.assign_case_owner(%s,%s,%s,%s,%s,%s,%s,%s)""",
                        (case_id, expected, new_owner, actor, tick, reason, source, key),
                    )
                    row = cur.fetchone()
            if row is None:
                raise PostgresCasePortError("BP15 owner writer returned no result")
            return dict(zip(("case_id", "owner_ref", "replayed"), row))
        except PostgresCasePortError:
            raise
        except Exception as exc:
            raise PostgresCasePortError("BP15 case owner transfer failed") from exc
