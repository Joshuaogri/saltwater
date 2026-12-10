"""Durable typed snapshots for BP16 specialist owner records (BP17-BP27)."""
from __future__ import annotations

from dataclasses import dataclass, fields, is_dataclass
import hashlib
import json
import math
from typing import Any, Callable

from runtime import (
    bp17_victims_witnesses as bp17,
    bp18_suspects_offenders as bp18,
    bp19_interviews as bp19,
    bp20_surveillance as bp20,
    bp21_intelligence as bp21,
    bp22_crime_scenes as bp22,
    bp23_evidence_management as bp23,
    bp24_forensic_examination as bp24,
    bp25_arrests_warrants as bp25,
    bp26_custody_detention as bp26,
    bp27_legal_processes as bp27,
)
from runtime.bp16_specialist_bridge import SpecialistDispatch, SpecialistRegistry
from runtime.bp16_access import require_source_read


OWNER_MODULES = {
    "BP17": bp17, "BP18": bp18, "BP19": bp19, "BP20": bp20,
    "BP21": bp21, "BP22": bp22, "BP23": bp23, "BP24": bp24,
    "BP25": bp25, "BP26": bp26, "BP27": bp27,
}
RECORD_TYPES = {
    f"{module.__name__}.{value.__name__}": value
    for module in OWNER_MODULES.values()
    for value in vars(module).values()
    if isinstance(value, type) and is_dataclass(value)
}


class PostgresSpecialistOwnerPortError(RuntimeError):
    """A durable BP16 specialist owner record could not be saved or restored."""


@dataclass(frozen=True)
class PersistedSpecialistOwnerRecord:
    dispatch: SpecialistDispatch
    record_version: int
    updated_by: str
    updated_tick: int


def _encode(value: Any) -> Any:
    if is_dataclass(value) and not isinstance(value, type):
        type_name = f"{value.__class__.__module__}.{value.__class__.__name__}"
        if type_name not in RECORD_TYPES:
            raise ValueError("specialist source record type is not in the BP17-BP27 allowlist")
        return {"$type": type_name, "$fields": {
            field.name: _encode(getattr(value, field.name)) for field in fields(value)
        }}
    if isinstance(value, tuple):
        return {"$tuple": [_encode(item) for item in value]}
    if isinstance(value, list):
        return {"$list": [_encode(item) for item in value]}
    if isinstance(value, dict):
        if any(not isinstance(key, str) for key in value):
            raise ValueError("specialist record mapping keys must be strings")
        return {"$map": [[key, _encode(item)] for key, item in sorted(value.items())]}
    if value is None or isinstance(value, (str, bool, int)):
        return value
    if isinstance(value, float) and math.isfinite(value):
        return value
    raise ValueError(f"unsupported specialist source-record value: {type(value).__name__}")


def _decode(value: Any) -> Any:
    if isinstance(value, list):
        raise ValueError("untyped lists are not valid specialist record snapshots")
    if not isinstance(value, dict):
        if value is None or isinstance(value, (str, bool, int, float)):
            return value
        raise ValueError("invalid specialist record snapshot value")
    if set(value) == {"$type", "$fields"}:
        cls = RECORD_TYPES.get(value["$type"])
        if cls is None or not isinstance(value["$fields"], dict):
            raise ValueError("specialist source-record type is not allowlisted")
        return cls(**{key: _decode(item) for key, item in value["$fields"].items()})
    if set(value) == {"$tuple"} and isinstance(value["$tuple"], list):
        return tuple(_decode(item) for item in value["$tuple"])
    if set(value) == {"$list"} and isinstance(value["$list"], list):
        return [_decode(item) for item in value["$list"]]
    if set(value) == {"$map"} and isinstance(value["$map"], list):
        result = {}
        for pair in value["$map"]:
            if not isinstance(pair, list) or len(pair) != 2 or not isinstance(pair[0], str):
                raise ValueError("invalid specialist record mapping snapshot")
            if pair[0] in result:
                raise ValueError("duplicate specialist record mapping key")
            result[pair[0]] = _decode(pair[1])
        return result
    raise ValueError("invalid typed specialist source-record snapshot")


class PostgresBP16SpecialistOwnerPort:
    """Versioned append-only persistence for the actual BP17-BP27 owner object."""

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    @staticmethod
    def _text(value: str, field: str, maximum: int = 200) -> str:
        if not isinstance(value, str) or not value.strip() or len(value) > maximum:
            raise ValueError(f"{field} must be non-empty text of at most {maximum} characters")
        return value.strip()

    def save_dispatch_in_transaction(
        self, conn, investigation_id: str, dispatch: SpecialistDispatch, *,
        expected_version: int, actor_ref: str, tick: int, reason: str,
        event_id: str, idempotency_key: str,
    ) -> dict:
        investigation_id = self._text(investigation_id, "investigation_id", 128)
        if not isinstance(dispatch, SpecialistDispatch):
            raise ValueError("dispatch must be a BP16 SpecialistDispatch")
        module = OWNER_MODULES.get(dispatch.owner_division)
        source_record = dispatch.source_record
        if module is None or not is_dataclass(source_record) or isinstance(source_record, type):
            raise ValueError("dispatch must contain a typed BP17-BP27 source record")
        if source_record.__class__.__module__ != module.__name__:
            raise ValueError("specialist source record does not match its owner division")
        if type(expected_version) is not int or expected_version < 0:
            raise ValueError("expected_version must be a non-negative integer")
        if type(tick) is not int or tick < dispatch.dispatched_tick:
            raise ValueError("owner record tick cannot precede dispatch")
        actor = self._text(actor_ref, "actor_ref")
        reason = self._text(reason, "reason", 1000)
        event_id = self._text(event_id, "event_id", 160)
        key = self._text(idempotency_key, "idempotency_key", 160)
        digest = self._text(dispatch.payload_digest, "payload_digest", 64)
        if len(digest) != 64 or any(ch not in "0123456789abcdef" for ch in digest):
            raise ValueError("payload_digest must be a lowercase SHA-256 digest")
        encoded_snapshot = json.dumps(_encode(source_record), sort_keys=True,
                                      separators=(",", ":"), allow_nan=False)
        if len(encoded_snapshot.encode("utf-8")) > 1048576:
            raise ValueError("specialist owner snapshot exceeds 1 MiB")
        record_type = f"{source_record.__class__.__module__}.{source_record.__class__.__name__}"
        try:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT record_version,replayed
                       FROM sw_police.save_investigation_specialist_owner_record(
                         %s,%s,%s,%s,%s,%s,%s,%s,%s,%s::jsonb,
                         %s,%s,%s,%s,%s
                       )""",
                    (investigation_id, self._text(dispatch.request_id, "request_id", 160),
                     dispatch.owner_division, self._text(dispatch.record_ref, "record_ref", 160),
                     record_type, digest, self._text(dispatch.dispatched_by, "dispatched_by"),
                     dispatch.dispatched_tick, expected_version, encoded_snapshot,
                     actor, tick, reason, event_id, key),
                )
                row = cur.fetchone()
            if row is None:
                raise PostgresSpecialistOwnerPortError("BP16 specialist owner writer returned no result")
            return {"record_version": row[0], "replayed": row[1]}
        except PostgresSpecialistOwnerPortError:
            raise
        except Exception as exc:
            raise PostgresSpecialistOwnerPortError(
                "BP16 specialist owner persistence failed"
            ) from exc

    def save_dispatch(
        self, investigation_id: str, dispatch: SpecialistDispatch, *,
        expected_version: int, actor_ref: str, tick: int, reason: str,
        event_id: str, idempotency_key: str,
    ) -> dict:
        try:
            with self._connect() as conn:
                return self.save_dispatch_in_transaction(conn, investigation_id, dispatch,
                    expected_version=expected_version, actor_ref=actor_ref, tick=tick,
                    reason=reason, event_id=event_id, idempotency_key=idempotency_key)
        except PostgresSpecialistOwnerPortError:
            raise
        except Exception as exc:
            raise PostgresSpecialistOwnerPortError(
                "BP16 specialist owner persistence failed"
            ) from exc

    def get_dispatches(
        self, investigation_id: str, *, access_policy: Any = None,
        actor_ref: str | None = None,
        purpose: str = "specialist_owner_record_read",
    ) -> tuple[PersistedSpecialistOwnerRecord, ...]:
        if (access_policy is None) != (actor_ref is None):
            raise ValueError("access_policy and actor_ref must be supplied together")
        if access_policy is None:
            raise PostgresSpecialistOwnerPortError(
                "BP42 authorization context is required to restore specialist owner records"
            )
        if not isinstance(actor_ref, str) or not actor_ref.strip():
            raise PostgresSpecialistOwnerPortError("BP42 actor reference is required")
        investigation_id = self._text(investigation_id, "investigation_id", 128)
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT owner_record.request_id,owner_record.owner_division,
                                  owner_record.record_ref,owner_record.payload_digest,
                                  owner_record.dispatched_by,owner_record.dispatched_tick,
                                  owner_record.record_version,owner_record.snapshot,
                                  owner_record.updated_by,owner_record.updated_tick,
                                  owner_record.record_type,
                                  md5(owner_record.snapshot::text)=owner_record.snapshot_digest,
                                  history.event_count,history.latest_version,
                                  COALESCE(history.digests_valid,FALSE),
                                  history.latest_snapshot
                           FROM sw_police.investigation_specialist_owner_record AS owner_record
                           LEFT JOIN LATERAL (
                             SELECT count(*) AS event_count,
                                    max(event.record_version) AS latest_version,
                                    bool_and(md5(event.snapshot::text)=event.snapshot_digest)
                                      AS digests_valid,
                                    (SELECT latest.snapshot
                                     FROM sw_police.investigation_specialist_owner_event AS latest
                                     WHERE latest.investigation_id=owner_record.investigation_id
                                       AND latest.request_id=owner_record.request_id
                                     ORDER BY latest.record_version DESC LIMIT 1)
                                      AS latest_snapshot
                             FROM sw_police.investigation_specialist_owner_event AS event
                             WHERE event.investigation_id=owner_record.investigation_id
                               AND event.request_id=owner_record.request_id
                           ) AS history ON TRUE
                           WHERE owner_record.investigation_id=%s
                           ORDER BY owner_record.dispatched_tick,
                                    owner_record.owner_division,owner_record.request_id""",
                        (investigation_id,),
                    )
                    rows = cur.fetchall()
            result = []
            for (request_id, owner, record_ref, payload_digest, dispatched_by,
                 dispatched_tick, version, snapshot, updated_by, updated_tick,
                 record_type, snapshot_digest_valid, event_count, latest_version,
                 history_digests_valid, latest_snapshot) in rows:
                # Authorize each typed owner record before decoding or returning its payload.
                require_source_read(
                    access_policy, actor_ref=actor_ref,
                    source_ref=record_ref, purpose=purpose,
                )
                if isinstance(snapshot, str):
                    snapshot = json.loads(snapshot)
                if isinstance(latest_snapshot, str):
                    latest_snapshot = json.loads(latest_snapshot)
                if (not snapshot_digest_valid or event_count != version
                        or latest_version != version or not history_digests_valid
                        or latest_snapshot != snapshot):
                    raise ValueError("specialist owner snapshot and append-only event history do not reconcile")
                source_record = _decode(snapshot)
                if owner == "BP17" and getattr(source_record, "confidentiality_state", "OPEN") in {"RESTRICTED", "SEALED"}:
                    required_purpose = (
                        "participant_sealed_read"
                        if source_record.confidentiality_state == "SEALED"
                        else "participant_confidential_read"
                    )
                    require_source_read(
                        access_policy, actor_ref=actor_ref,
                        source_ref=record_ref, purpose=required_purpose,
                    )
                actual_type = f"{source_record.__class__.__module__}.{source_record.__class__.__name__}"
                if actual_type != record_type or OWNER_MODULES[owner].__name__ != source_record.__class__.__module__:
                    raise ValueError("stored specialist source record type does not match its owner")
                dispatch = SpecialistDispatch(
                    request_id, owner, record_ref, payload_digest,
                    dispatched_by, dispatched_tick, source_record,
                )
                result.append(PersistedSpecialistOwnerRecord(
                    dispatch, version, updated_by, updated_tick
                ))
            return tuple(result)
        except PermissionError:
            raise
        except Exception as exc:
            raise PostgresSpecialistOwnerPortError(
                "BP16 specialist owner record restore failed"
            ) from exc

    def load_registry(
        self, investigation_id: str, *, access_policy: Any = None,
        actor_ref: str | None = None,
        purpose: str = "specialist_owner_record_read",
    ) -> tuple[SpecialistRegistry, dict[str, int]]:
        records = self.get_dispatches(
            investigation_id, access_policy=access_policy,
            actor_ref=actor_ref, purpose=purpose,
        )
        return (
            SpecialistRegistry(tuple(item.dispatch for item in records)),
            {item.dispatch.request_id: item.record_version for item in records},
        )
