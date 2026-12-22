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
        if len(key) > 100:
            raise ValueError("idempotency_key must be at most 100 characters for BP35 event linkage")
        source_event_key = f"bp15:case-owner:event:{key}"
        work_key = f"bp15:case-owner:work:{key}"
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
                    cur.execute(
                        """
                        SELECT case_event_id,case_id,prior_owner_ref,resulting_owner_ref,
                               actor_ref,effective_tick,reason,source_ref,idempotency_key
                        FROM sw_police.case_event
                        WHERE idempotency_key=%s AND event_kind='CASE_OWNER_ASSIGNED'
                        """,
                        (key,),
                    )
                    event = cur.fetchone()
                    if event is None:
                        raise PostgresCasePortError("BP15 owner history returned no assignment event")
                    (case_event_id,event_case_id,prior_owner,new_owner_recorded,
                     event_actor,event_tick,event_reason,event_source,event_key) = event
                    if (
                        event_case_id != case_id or prior_owner != expected
                        or new_owner_recorded != new_owner or event_actor != actor
                        or event_tick != tick or event_reason != reason
                        or event_source != source or event_key != key
                    ):
                        raise PostgresCasePortError("BP15 owner history does not match the requested assignment")
                    attributes = {
                        "case_event_id": case_event_id,
                        "prior_owner_ref": prior_owner,
                        "owner_ref": new_owner_recorded,
                        "actor_ref": event_actor,
                        "tick": event_tick,
                        "reason": event_reason,
                        "source_ref": event_source,
                        "idempotency_key": key,
                    }
                    cur.execute(
                        """
                        INSERT INTO sw_core.simulation_event(
                          event_type_id,occurred_at,world_tick,subject_kind,subject_ref,
                          source_ref,attributes,idempotency_key
                        )
                        SELECT et.event_type_id,now(),rs.world_tick,'case',%s,%s,%s::jsonb,%s
                        FROM sw_core.event_type et CROSS JOIN sw_runtime.state rs
                        WHERE et.event_code='CASE_OWNER_ASSIGNED'
                          AND rs.singleton=1 AND rs.world_tick=%s
                        ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL
                        DO NOTHING
                        RETURNING event_id
                        """,
                        (case_id, source, json.dumps(attributes, sort_keys=True),
                         source_event_key, tick),
                    )
                    source_event = cur.fetchone()
                    if source_event is None:
                        cur.execute(
                            """
                            SELECT se.event_id,et.event_code,se.subject_kind,se.subject_ref,
                                   se.source_ref,se.world_tick,se.attributes
                            FROM sw_core.simulation_event se
                            JOIN sw_core.event_type et USING(event_type_id)
                            WHERE se.idempotency_key=%s
                            """,
                            (source_event_key,),
                        )
                        source_event = cur.fetchone()
                        if source_event is None:
                            raise PostgresCasePortError(
                                "BP35 case-owner event type is not registered or runtime tick is unavailable"
                            )
                        (source_event_id,source_code,subject_kind,subject_ref,
                         source_event_ref,source_tick,source_attributes) = source_event
                        if isinstance(source_attributes, str):
                            source_attributes = json.loads(source_attributes)
                        if (
                            source_code != "CASE_OWNER_ASSIGNED" or subject_kind != "case"
                            or subject_ref != case_id or source_event_ref != source
                            or source_tick != tick or source_attributes != attributes
                        ):
                            raise PostgresCasePortError("BP35 case-owner event idempotency conflict")
                    else:
                        source_event_id = source_event[0]
                    cur.execute(
                        """
                        SELECT sw_runtime.submit_event_work(
                          %s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s
                        )
                        """,
                        (
                            "CASE_OWNER_ASSIGNED", "police", "bp15:case:owner:assigned",
                            1, 1, tick, 0, work_key, actor, "bp15",
                            f"case:{case_id}", source_event_id, None, "internal", 5,
                        ),
                    )
                    queued = cur.fetchone()
                    if queued is None or type(queued[0]) is not int or queued[0] < 1:
                        raise PostgresCasePortError("BP35 case-owner notification work was not queued")
            return dict(zip(("case_id", "owner_ref", "replayed"), row))
        except PostgresCasePortError:
            raise
        except Exception as exc:
            raise PostgresCasePortError("BP15 case owner transfer failed") from exc
