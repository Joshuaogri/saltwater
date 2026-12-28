"""Compact BP38 canonical record contract and append-only reference store.

The in-memory adapter is for deterministic tests and previews only. It is not
presented as durable production persistence; BP39 owns durable persistence and
recovery. Domain modules retain ownership of their business rules.
"""
from __future__ import annotations

from dataclasses import dataclass
import json
import re
import hashlib
from threading import RLock
from typing import Any
from uuid import UUID, uuid4


class RecordStoreError(ValueError):
    """A record violates the shared BP38 structural contract."""


_DOMAIN = re.compile(r"^[a-z][a-z0-9_]{1,47}$")
_TYPE = re.compile(r"^[a-z][a-z0-9_.-]{1,63}$")
_REF = re.compile(r"^[a-z][a-z0-9_-]{1,31}:[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$")
_KEY = re.compile(r"^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$")
_MAX_PAYLOAD_BYTES = 64 * 1024


@dataclass(frozen=True, slots=True)
class CanonicalRecord:
    record_id: UUID
    owner_domain: str
    record_type: str
    schema_version: int
    version: int
    payload_json: str
    references: tuple[str, ...]
    source_ref: str
    actor_ref: str
    recorded_tick: int
    idempotency_key: str
    supersedes_record_id: UUID | None = None

    def payload(self) -> dict[str, Any]:
        """Return a fresh decoded value; callers cannot mutate the stored record."""
        return json.loads(self.payload_json)


@dataclass(frozen=True, slots=True)
class RecordEvent:
    event_id: UUID
    record_id: UUID
    event_type: str
    actor_ref: str
    tick: int
    reason: str
    idempotency_key: str


class InMemoryRecordStore:
    """Thread-safe append-only BP38 reference adapter; test/demo use only."""

    def __init__(self) -> None:
        self._records: dict[UUID, CanonicalRecord] = {}
        self._events: list[RecordEvent] = []
        self._idempotency: dict[str, tuple[str, UUID]] = {}
        self._latest: dict[UUID, UUID] = {}
        self._lock = RLock()

    @staticmethod
    def _text(value: str, field: str, pattern: re.Pattern[str] | None = None,
              maximum: int = 200) -> str:
        if not isinstance(value, str) or not value.strip() or len(value) > maximum:
            raise RecordStoreError(f"{field} must be non-empty text of at most {maximum} characters")
        value = value.strip()
        if pattern is not None and pattern.fullmatch(value) is None:
            raise RecordStoreError(f"{field} has an invalid format")
        return value

    @classmethod
    def _payload(cls, value: dict[str, Any]) -> str:
        if not isinstance(value, dict):
            raise RecordStoreError("record payload must be an object")
        try:
            encoded = json.dumps(value, ensure_ascii=False, sort_keys=True,
                                 separators=(",", ":"), allow_nan=False)
        except (TypeError, ValueError) as exc:
            raise RecordStoreError("payload must contain finite JSON-compatible values") from exc
        if len(encoded.encode("utf-8")) > _MAX_PAYLOAD_BYTES:
            raise RecordStoreError("record payload exceeds the 64 KiB compact limit")
        return encoded

    @staticmethod
    def _actor(actor_ref: str) -> str:
        if actor_ref == "player":
            return actor_ref
        if (isinstance(actor_ref, str)
                and re.fullmatch(r"player:[A-Za-z0-9][A-Za-z0-9:._/-]{0,114}", actor_ref)):
            return actor_ref
        if (isinstance(actor_ref, str)
                and re.fullmatch(r"npc-director:[A-Za-z0-9][A-Za-z0-9:._/-]{0,114}", actor_ref)):
            return actor_ref
        raise RecordStoreError("actor must be player, a player identity reference, or an NPC Director reference")

    @staticmethod
    def _tick(tick: int) -> int:
        if type(tick) is not int or tick < 0:
            raise RecordStoreError("recorded tick must be a non-negative integer")
        return tick

    @staticmethod
    def _refs(references: tuple[str, ...] | list[str]) -> tuple[str, ...]:
        if not isinstance(references, (tuple, list)):
            raise RecordStoreError("references must be a list or tuple")
        refs = tuple(references)
        if len(refs) != len(set(refs)):
            raise RecordStoreError("duplicate typed references are not allowed")
        for ref in refs:
            if not isinstance(ref, str) or _REF.fullmatch(ref) is None:
                raise RecordStoreError("each reference must use a typed namespace")
        return refs

    def create_record(
        self, *, owner_domain: str, record_type: str, schema_version: int,
        payload: dict[str, Any], references: tuple[str, ...] | list[str],
        source_ref: str, actor_ref: str, recorded_tick: int,
        idempotency_key: str, authorization_actor_ref: str | None = None,
    ) -> CanonicalRecord:
        owner = self._text(owner_domain, "owner_domain", _DOMAIN, 48)
        kind = self._text(record_type, "record_type", _TYPE, 64)
        if type(schema_version) is not int or schema_version < 1:
            raise RecordStoreError("schema_version must be a positive integer")
        encoded = self._payload(payload)
        refs = self._refs(references)
        source = self._text(source_ref, "source_ref", _REF, 160)
        actor = self._actor(actor_ref)
        tick = self._tick(recorded_tick)
        key = self._text(idempotency_key, "idempotency_key", _KEY, 128)
        with self._lock:
            prior = self._idempotency.get(key)
            if prior is not None:
                signature, record_id = prior
                candidate = json.dumps([owner, kind, schema_version, encoded, refs,
                                        source, actor, tick], separators=(",", ":"))
                if signature != candidate:
                    raise RecordStoreError("idempotency key conflicts with a different record")
                return self._records[record_id]
            record = CanonicalRecord(
                uuid4(), owner, kind, schema_version, 1, encoded, refs,
                source, actor, tick, key,
            )
            self._records[record.record_id] = record
            self._latest[record.record_id] = record.record_id
            signature = json.dumps([owner, kind, schema_version, encoded, refs,
                                    source, actor, tick], separators=(",", ":"))
            self._idempotency[key] = (signature, record.record_id)
            self._events.append(RecordEvent(
                uuid4(), record.record_id, "RECORD_CREATED", actor, tick,
                "initial record", key,
            ))
            return record

    def correct_record(
        self, record_id: UUID, *, payload: dict[str, Any],
        references: tuple[str, ...] | list[str] | None = None,
        source_ref: str, actor_ref: str, recorded_tick: int,
        reason: str, idempotency_key: str, authorization_actor_ref: str | None = None,
    ) -> CanonicalRecord:
        if not isinstance(record_id, UUID):
            raise RecordStoreError("record_id must be a UUID")
        encoded = self._payload(payload)
        source = self._text(source_ref, "source_ref", _REF, 160)
        actor = self._actor(actor_ref)
        tick = self._tick(recorded_tick)
        why = self._text(reason, "reason", maximum=500)
        key = self._text(idempotency_key, "idempotency_key", _KEY, 128)
        with self._lock:
            if record_id not in self._records:
                raise RecordStoreError("record does not exist")
            # Resolve any immutable version to the original root so every
            # correction updates the same canonical history head.
            root = self._records[record_id]
            while root.supersedes_record_id is not None:
                root = self._records[root.supersedes_record_id]
            root_id = root.record_id

            prior_event = self._idempotency.get(key)
            if prior_event is not None:
                signature, event_record_id = prior_event
                if not signature.startswith("correction:"):
                    raise RecordStoreError("idempotency key was already used for record creation")
                existing = self._records[event_record_id]
                existing_events = [
                    event for event in self._events
                    if event.record_id == event_record_id
                    and event.idempotency_key == key
                    and event.event_type == "RECORD_CORRECTED"
                ]
                try:
                    prior_signature = json.loads(signature[len("correction:"):])
                except (TypeError, ValueError):
                    prior_signature = None
                requested_refs = (
                    prior_signature[2]
                    if references is None and isinstance(prior_signature, list)
                    and len(prior_signature) == 7
                    else self._refs(references or ())
                )
                candidate_signature = [
                    root_id.hex, encoded, requested_refs, source, actor, tick, why
                ]
                if (prior_signature == candidate_signature
                        and len(existing_events) == 1
                        and existing_events[0].reason == why):
                    return existing
                raise RecordStoreError("idempotency key conflicts with a different correction")

            current_id = self._latest[root_id]
            current = self._records[current_id]
            if tick < current.recorded_tick:
                raise RecordStoreError("correction tick cannot precede the latest record version")
            refs = current.references if references is None else self._refs(references)
            corrected = CanonicalRecord(
                uuid4(), current.owner_domain, current.record_type,
                current.schema_version, current.version + 1, encoded, refs,
                source, actor, tick, key, current.record_id,
            )
            self._records[corrected.record_id] = corrected
            self._latest[root_id] = corrected.record_id
            signature = "correction:" + json.dumps(
                [root_id.hex, encoded, refs, source, actor, tick, why],
                separators=(",", ":"),
            )
            self._idempotency[key] = (signature, corrected.record_id)
            self._events.append(RecordEvent(
                uuid4(), corrected.record_id, "RECORD_CORRECTED",
                actor, tick, why, key,
            ))
            return corrected

    def get_record(self, record_id: UUID, *, latest: bool = True, actor_ref: str | None = None) -> CanonicalRecord:
        with self._lock:
            target = self._latest.get(record_id, record_id) if latest else record_id
            try:
                return self._records[target]
            except KeyError as exc:
                raise RecordStoreError("record does not exist") from exc

    def get_history(self, record_id: UUID) -> tuple[CanonicalRecord, ...]:
        with self._lock:
            if record_id not in self._latest:
                raise RecordStoreError("record does not exist")
            chain: list[CanonicalRecord] = []
            current_id = self._latest[record_id]
            while current_id is not None:
                current = self._records[current_id]
                chain.append(current)
                current_id = current.supersedes_record_id
            return tuple(reversed(chain))

    def events_for(self, record_id: UUID) -> tuple[RecordEvent, ...]:
        history_ids = {item.record_id for item in self.get_history(record_id)}
        with self._lock:
            return tuple(event for event in self._events if event.record_id in history_ids)

    def find_by_reference(self, typed_ref: str, *, actor_ref: str | None = None) -> tuple[CanonicalRecord, ...]:
        ref = self._text(typed_ref, "typed_ref", _REF, 160)
        with self._lock:
            latest = (
                self._records[record_id]
                for record_id in self._latest.values()
            )
            return tuple(sorted(
                (record for record in latest if ref in record.references),
                key=lambda record: (record.recorded_tick, str(record.record_id)),
            ))

    def list_records(self, owner_domain: str, record_type: str, *, actor_ref: str | None = None) -> tuple[CanonicalRecord, ...]:
        owner = self._text(owner_domain, "owner_domain", _DOMAIN, 48)
        kind = self._text(record_type, "record_type", _TYPE, 64)
        with self._lock:
            return tuple(sorted(
                (self._records[record_id] for record_id in self._latest.values()
                 if self._records[record_id].owner_domain == owner
                 and self._records[record_id].record_type == kind),
                key=lambda record: (record.recorded_tick, str(record.record_id)),
            ))



class PostgresRecordStore:
    """Durable BP38 adapter using an explicitly injected psycopg connection factory.

    The adapter never chooses a database or opens a connection until a method is
    called. The caller supplies the authorised database connection.
    """

    def __init__(self, connect, authorize):
        if not callable(connect):
            raise RecordStoreError("a PostgreSQL connection factory is required")
        if not callable(authorize):
            raise RecordStoreError("a trusted BP42 authorizer is required")
        self._connect = connect
        self._authorize = authorize

    @staticmethod
    def _policy_actor(actor_ref: str) -> str:
        if (isinstance(actor_ref, str)
                and (re.fullmatch(r"player:[A-Za-z0-9][A-Za-z0-9:._-]{0,114}", actor_ref)
                     or re.fullmatch(r"npc-director:[A-Za-z0-9][A-Za-z0-9:._-]{0,114}", actor_ref))):
            return actor_ref
        raise RecordStoreError("a canonical BP42 actor reference is required")

    @staticmethod
    def _record_resource(record: CanonicalRecord) -> str:
        base = f"record:{record.owner_domain}:{record.record_type}:{record.record_id}"
        # Academy Director authority is limited to Personnel Files that carry
        # the durable pending-review marker. A guessed record UUID without
        # that marker does not match the Director's BP42 grant.
        if "academy-hr-queue:pending" in record.references:
            return f"{base}/academy-queue/pending"
        return base

    def _require_read(self, actor_ref: str, record: CanonicalRecord) -> CanonicalRecord:
        actor = self._policy_actor(actor_ref)
        resource = self._record_resource(record)
        if self._authorize(actor, "read", resource,
                           "canonical_record_read") is not True:
            raise RecordStoreError("record access denied")
        if self._authorize(actor, "read", (record.source_ref if record.source_ref.startswith("source:") else f"source:{record.source_ref}"),
                           "canonical_record_source") is not True:
            raise RecordStoreError("record source access denied")
        payload = record.payload()
        if not isinstance(payload, dict):
            raise RecordStoreError("record payload is invalid")
        visible = {}
        for field_name, value in payload.items():
            if (not isinstance(field_name, str)
                    or re.fullmatch(r"[A-Za-z][A-Za-z0-9_]{0,63}", field_name) is None):
                raise RecordStoreError("record contains a non-canonical field")
            if self._authorize(actor, "read_field",
                               f"{resource}/field/{field_name}",
                               "canonical_record_field") is True:
                visible[field_name] = value
        visible_refs = tuple(
            ref for ref in record.references
            if self._authorize(actor, "read", f"reference:{ref}",
                               "canonical_record_reference") is True
        )
        return CanonicalRecord(
            record.record_id, record.owner_domain, record.record_type,
            record.schema_version, record.version,
            json.dumps(visible, ensure_ascii=False, sort_keys=True,
                       separators=(",", ":"), allow_nan=False),
            visible_refs, record.source_ref, record.actor_ref,
            record.recorded_tick, record.idempotency_key,
            record.supersedes_record_id,
        )

    def _require_list(self, actor_ref: str, action: str, resource: str,
                      purpose: str) -> str:
        actor = self._policy_actor(actor_ref)
        if self._authorize(actor, action, resource, purpose) is not True:
            raise RecordStoreError("record access denied")
        return actor

    def _require_write(self, actor_ref: str, action: str, resource: str,
                       purpose: str, source_ref: str,
                       references: tuple[str, ...]) -> str:
        actor = self._policy_actor(actor_ref)
        if self._authorize(actor, action, resource, purpose) is not True:
            raise RecordStoreError("record write access denied")
        source = source_ref if source_ref.startswith("source:") else f"source:{source_ref}"
        if self._authorize(actor, "read", source, "canonical_record_source") is not True:
            raise RecordStoreError("record source access denied")
        for reference in references:
            reference_resource = (
                reference if reference.startswith("reference:")
                else f"reference:{reference}"
            )
            if self._authorize(actor, "read", reference_resource,
                               "canonical_record_reference") is not True:
                raise RecordStoreError("record reference access denied")
        return actor

    def create_record(
        self, *, owner_domain, record_type, schema_version, payload,
        references, source_ref, actor_ref, authorization_actor_ref, recorded_tick, idempotency_key,
    ):
        owner = InMemoryRecordStore._text(owner_domain, "owner_domain", _DOMAIN, 48)
        kind = InMemoryRecordStore._text(record_type, "record_type", _TYPE, 64)
        if type(schema_version) is not int or schema_version < 1:
            raise RecordStoreError("schema_version must be a positive integer")
        encoded = InMemoryRecordStore._payload(payload)
        refs = InMemoryRecordStore._refs(references)
        source = InMemoryRecordStore._text(source_ref, "source_ref", _REF, 160)
        actor = InMemoryRecordStore._actor(actor_ref)
        tick = InMemoryRecordStore._tick(recorded_tick)
        key = InMemoryRecordStore._text(idempotency_key, "idempotency_key", _KEY, 128)
        self._require_write(authorization_actor_ref, "create",
                            f"record-set:{owner}:{kind}", "canonical_record_create",
                            source, refs)
        signature = json.dumps(
            [owner, kind, schema_version, encoded, refs, source, actor, tick],
            ensure_ascii=False, separators=(",", ":"),
        )
        digest = hashlib.sha256(signature.encode("utf-8")).hexdigest()
        record_id = uuid4()
        event_id = uuid4()
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        INSERT INTO sw_core.canonical_record(
                          record_id,owner_domain,record_type,schema_version,version,
                          payload_json,references_json,source_ref,actor_ref,recorded_tick,
                          idempotency_key,content_digest
                        ) VALUES (%s,%s,%s,%s,1,%s::jsonb,%s::jsonb,%s,%s,%s,%s,%s)
                        ON CONFLICT (idempotency_key) DO NOTHING
                        RETURNING record_id,owner_domain,record_type,schema_version,version,
                                  payload_json,references_json,source_ref,actor_ref,
                                  recorded_tick,idempotency_key,supersedes_record_id
                        """,
                        (record_id, owner, kind, schema_version, encoded,
                         json.dumps(refs), source, actor, tick, key, digest),
                    )
                    row = cur.fetchone()
                    if row is None:
                        cur.execute(
                            """
                            SELECT record_id,owner_domain,record_type,schema_version,version,
                                   payload_json,references_json,source_ref,actor_ref,
                                   recorded_tick,idempotency_key,supersedes_record_id,content_digest
                            FROM sw_core.canonical_record WHERE idempotency_key=%s
                            """, (key,),
                        )
                        prior = cur.fetchone()
                        if prior is None or prior[12] != digest:
                            raise RecordStoreError(
                                "idempotency key conflicts with a different record"
                            )
                        row = prior[:12]
                    else:
                        cur.execute(
                            """
                            INSERT INTO sw_core.canonical_record_event(
                              event_id,record_id,event_type,actor_ref,recorded_tick,
                              reason,idempotency_key
                            ) VALUES (%s,%s,'RECORD_CREATED',%s,%s,'initial record',%s)
                            """, (event_id, row[0], actor, tick, key),
                        )
            raw_payload = payload if row[0] == record_id else None
            if raw_payload is None:
                # The idempotent path returns the stored payload in row[5].
                stored_payload = row[5]
                if isinstance(stored_payload, str):
                    stored_payload = json.loads(stored_payload)
                raw_payload = stored_payload
            refs_value = row[6]
            if isinstance(refs_value, str):
                refs_value = json.loads(refs_value)
            return CanonicalRecord(
                row[0], row[1], row[2], row[3], row[4],
                json.dumps(raw_payload, ensure_ascii=False, sort_keys=True,
                           separators=(",", ":"), allow_nan=False),
                tuple(refs_value), row[7], row[8], row[9], row[10], row[11],
            )
        finally:
            conn.close()


    def correct_record(
        self, record_id: UUID, *, payload: dict[str, Any],
        references: tuple[str, ...] | list[str] | None = None,
        source_ref: str, actor_ref: str, recorded_tick: int,
        reason: str, idempotency_key: str, authorization_actor_ref: str,
    ) -> CanonicalRecord:
        """Append a durable correction; never update an existing record row."""
        if not isinstance(record_id, UUID):
            raise RecordStoreError("record_id must be a UUID")
        encoded = InMemoryRecordStore._payload(payload)
        source = InMemoryRecordStore._text(source_ref, "source_ref", _REF, 160)
        actor = InMemoryRecordStore._actor(actor_ref)
        tick = InMemoryRecordStore._tick(recorded_tick)
        why = InMemoryRecordStore._text(reason, "reason", maximum=500)
        refs = InMemoryRecordStore._refs(references) if references is not None else ()
        auth_actor = self._policy_actor(authorization_actor_ref)
        # Validate caller-supplied provenance before opening a database connection.
        # The record-type-scoped correction grant is checked after loading metadata.
        new_source_resource = source if source.startswith("source:") else f"source:{source}"
        if self._authorize(auth_actor, "read", new_source_resource,
                           "canonical_record_source") is not True:
            raise RecordStoreError("record source access denied")
        for new_ref in refs:
            new_ref_resource = new_ref if new_ref.startswith("reference:") else f"reference:{new_ref}"
            if self._authorize(auth_actor, "read", new_ref_resource,
                               "canonical_record_reference") is not True:
                raise RecordStoreError("record reference access denied")
        key = InMemoryRecordStore._text(idempotency_key, "idempotency_key", _KEY, 128)
        new_id, event_id = uuid4(), uuid4()
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT record_id,owner_domain,record_type,schema_version,version,"
                        "payload_json,references_json,source_ref,actor_ref,recorded_tick,"
                        "idempotency_key,supersedes_record_id FROM sw_core.canonical_record "
                        "WHERE record_id=%s FOR UPDATE", (record_id,),
                    )
                    base = cur.fetchone()
                    if base is None:
                        raise RecordStoreError("record does not exist")
                    base_record = CanonicalRecord(
                        base[0], base[1], base[2], base[3], base[4],
                        json.dumps(base[5] if not isinstance(base[5], str) else json.loads(base[5]),
                                   ensure_ascii=False, sort_keys=True, separators=(",", ":")),
                        tuple(base[6] if not isinstance(base[6], str) else json.loads(base[6])),
                        base[7], base[8], base[9], base[10], base[11],
                    )
                    scoped_resource = self._record_resource(base_record)
                    if self._authorize(auth_actor, "correct", scoped_resource,
                                       "canonical_record_correct") is not True:
                        raise RecordStoreError("record write access denied")
                    if self._authorize(auth_actor, "read", scoped_resource,
                                       "canonical_record_read") is not True:
                        raise RecordStoreError("record access denied")
                    prior_source = base[7]
                    prior_source_resource = (prior_source if prior_source.startswith("source:")
                                             else f"source:{prior_source}")
                    if self._authorize(auth_actor, "read", prior_source_resource,
                                       "canonical_record_source") is not True:
                        raise RecordStoreError("record source access denied")
                    prior_refs = base[6] if not isinstance(base[6], str) else json.loads(base[6])
                    for prior_ref in prior_refs:
                        prior_resource = (
                            prior_ref if prior_ref.startswith("reference:")
                            else f"reference:{prior_ref}"
                        )
                        if self._authorize(auth_actor, "read", prior_resource,
                                           "canonical_record_reference") is not True:
                            raise RecordStoreError("record reference access denied")
                    # Resolve the root, then lock it to serialize all corrections in this chain.
                    root_id = record_id
                    while True:
                        cur.execute(
                            "SELECT supersedes_record_id FROM sw_core.canonical_record "
                            "WHERE record_id=%s", (root_id,),
                        )
                        parent = cur.fetchone()
                        if parent is None or parent[0] is None:
                            break
                        root_id = parent[0]
                    cur.execute(
                        "SELECT record_id FROM sw_core.canonical_record "
                        "WHERE record_id=%s FOR UPDATE", (root_id,),
                    )
                    cur.fetchone()
                    # A creation key cannot be reused for a correction. Convert the
                    # database uniqueness collision into a stable domain-level error.
                    cur.execute(
                        "SELECT e.event_type FROM sw_core.canonical_record r "
                        "LEFT JOIN sw_core.canonical_record_event e "
                        "ON e.record_id=r.record_id AND e.idempotency_key=r.idempotency_key "
                        "WHERE r.idempotency_key=%s",
                        (key,),
                    )
                    existing_key = cur.fetchone()
                    if existing_key is not None and existing_key[0] != "RECORD_CORRECTED":
                        raise RecordStoreError(
                            "idempotency key conflicts with an existing record event"
                        )
                    signature_data = [str(root_id), encoded, None, source, actor, tick, why]
                    cur.execute(
                        "SELECT r.record_id,r.owner_domain,r.record_type,r.schema_version,r.version,"
                        "r.payload_json,r.references_json,r.source_ref,r.actor_ref,r.recorded_tick,"
                        "r.idempotency_key,r.supersedes_record_id,e.reason,r.content_digest "
                        "FROM sw_core.canonical_record r JOIN sw_core.canonical_record_event e "
                        "ON e.record_id=r.record_id AND e.idempotency_key=r.idempotency_key "
                        "WHERE r.idempotency_key=%s AND e.event_type='RECORD_CORRECTED'",
                        (key,),
                    )
                    prior = cur.fetchone()
                    if prior is not None:
                        prior_refs = prior[6] if not isinstance(prior[6], str) else json.loads(prior[6])
                        requested_refs = prior_refs if references is None else InMemoryRecordStore._refs(references)
                        signature_data[2] = list(requested_refs)
                        digest = hashlib.sha256(json.dumps(
                            signature_data, ensure_ascii=False, separators=(",", ":")
                        ).encode("utf-8")).hexdigest()
                        if prior[12] == why and prior[13] == digest:
                            row = prior[:12]
                        else:
                            raise RecordStoreError("idempotency key conflicts with a different correction")
                    else:
                        cur.execute(
                            "SELECT record_id,owner_domain,record_type,schema_version,version,"
                            "payload_json,references_json,source_ref,actor_ref,recorded_tick,"
                            "idempotency_key,supersedes_record_id FROM sw_core.canonical_record "
                            "WHERE record_id=%s OR supersedes_record_id=%s "
                            "ORDER BY version DESC LIMIT 1 FOR UPDATE",
                            (root_id, root_id),
                        )
                        current = cur.fetchone()
                        # Follow the chain to its leaf; the root lock serializes writers.
                        while current is not None:
                            cur.execute(
                                "SELECT record_id,owner_domain,record_type,schema_version,version,"
                                "payload_json,references_json,source_ref,actor_ref,recorded_tick,"
                                "idempotency_key,supersedes_record_id FROM sw_core.canonical_record "
                                "WHERE supersedes_record_id=%s", (current[0],),
                            )
                            child = cur.fetchone()
                            if child is None:
                                break
                            current = child
                        if current is None:
                            raise RecordStoreError("record history is unavailable")
                        if tick < current[9]:
                            raise RecordStoreError("correction tick cannot precede the latest record version")
                        current_refs = current[6] if not isinstance(current[6], str) else json.loads(current[6])
                        refs = tuple(current_refs) if references is None else InMemoryRecordStore._refs(references)
                        signature_data[2] = list(refs)
                        digest = hashlib.sha256(json.dumps(
                            signature_data, ensure_ascii=False, separators=(",", ":")
                        ).encode("utf-8")).hexdigest()
                        cur.execute(
                            "INSERT INTO sw_core.canonical_record("
                            "record_id,owner_domain,record_type,schema_version,version,payload_json,"
                            "references_json,source_ref,actor_ref,recorded_tick,idempotency_key,"
                            "content_digest,supersedes_record_id) "
                            "VALUES (%s,%s,%s,%s,%s,%s::jsonb,%s::jsonb,%s,%s,%s,%s,%s,%s) "
                            "RETURNING record_id,owner_domain,record_type,schema_version,version,"
                            "payload_json,references_json,source_ref,actor_ref,recorded_tick,"
                            "idempotency_key,supersedes_record_id",
                            (new_id,current[1],current[2],current[3],current[4]+1,encoded,
                             json.dumps(refs),source,actor,tick,key,digest,current[0]),
                        )
                        row = cur.fetchone()
                        cur.execute(
                            "INSERT INTO sw_core.canonical_record_event("
                            "event_id,record_id,event_type,actor_ref,recorded_tick,reason,idempotency_key"
                            ") VALUES (%s,%s,'RECORD_CORRECTED',%s,%s,%s,%s)",
                            (event_id,new_id,actor,tick,why,key),
                        )
            payload_value = row[5] if not isinstance(row[5], str) else json.loads(row[5])
            refs_value = row[6] if not isinstance(row[6], str) else json.loads(row[6])
            return CanonicalRecord(
                row[0],row[1],row[2],row[3],row[4],
                json.dumps(payload_value,ensure_ascii=False,sort_keys=True,separators=(",",":"),allow_nan=False),
                tuple(refs_value),row[7],row[8],row[9],row[10],row[11],
            )
        finally:
            conn.close()


    def get_record(self, record_id: UUID, *, latest: bool = True,
                   actor_ref: str) -> CanonicalRecord:
        """Read either the latest record version or one exact immutable version."""
        if not isinstance(record_id, UUID):
            raise RecordStoreError("record_id must be a UUID")
        if type(latest) is not bool:
            raise RecordStoreError("latest must be a boolean")
        conn = self._connect()
        try:
            with conn.cursor() as cur:
                if latest:
                    cur.execute(
                        """
                        WITH RECURSIVE history AS (
                          SELECT record_id,owner_domain,record_type,schema_version,version,
                                 payload_json,references_json,source_ref,actor_ref,recorded_tick,
                                 idempotency_key,supersedes_record_id
                          FROM sw_core.canonical_record WHERE record_id=%s
                          UNION ALL
                          SELECT child.record_id,child.owner_domain,child.record_type,
                                 child.schema_version,child.version,child.payload_json,
                                 child.references_json,child.source_ref,child.actor_ref,
                                 child.recorded_tick,child.idempotency_key,child.supersedes_record_id
                          FROM sw_core.canonical_record child
                          JOIN history parent ON child.supersedes_record_id=parent.record_id
                        )
                        SELECT record_id,owner_domain,record_type,schema_version,version,
                               payload_json,references_json,source_ref,actor_ref,recorded_tick,
                               idempotency_key,supersedes_record_id
                        FROM history ORDER BY version DESC LIMIT 1
                        """, (record_id,),
                    )
                else:
                    cur.execute(
                        """
                        SELECT record_id,owner_domain,record_type,schema_version,version,
                               payload_json,references_json,source_ref,actor_ref,recorded_tick,
                               idempotency_key,supersedes_record_id
                        FROM sw_core.canonical_record WHERE record_id=%s
                        """, (record_id,),
                    )
                row = cur.fetchone()
                if row is None:
                    raise RecordStoreError("record does not exist")
                payload = row[5] if not isinstance(row[5], str) else json.loads(row[5])
                refs = row[6] if not isinstance(row[6], str) else json.loads(row[6])
                record = CanonicalRecord(
                    row[0],row[1],row[2],row[3],row[4],
                    json.dumps(payload,ensure_ascii=False,sort_keys=True,
                               separators=(",",":"),allow_nan=False),
                    tuple(refs),row[7],row[8],row[9],row[10],row[11],
                )
                record = self._require_read(actor_ref, record)
                return record
        finally:
            conn.close()

    def find_by_reference(self, typed_ref: str, *, actor_ref: str) -> tuple[CanonicalRecord, ...]:
        """List latest canonical records carrying one exact typed reference."""
        ref = InMemoryRecordStore._text(typed_ref, "typed_ref", _REF, 160)
        actor = self._require_list(actor_ref, "find", f"reference:{ref}",
                                   "canonical_record_lookup")
        conn = self._connect()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    SELECT r.record_id,r.owner_domain,r.record_type,r.schema_version,r.version,
                           r.payload_json,r.references_json,r.source_ref,r.actor_ref,
                           r.recorded_tick,r.idempotency_key,r.supersedes_record_id
                    FROM sw_core.canonical_record r
                    WHERE r.references_json @> %s::jsonb
                      AND NOT EXISTS (
                        SELECT 1 FROM sw_core.canonical_record child
                        WHERE child.supersedes_record_id=r.record_id
                      )
                    ORDER BY r.recorded_tick,r.record_id
                    """, (json.dumps([ref]),),
                )
                rows = cur.fetchall()
                records = []
                for row in rows:
                    payload = row[5] if not isinstance(row[5], str) else json.loads(row[5])
                    refs = row[6] if not isinstance(row[6], str) else json.loads(row[6])
                    record = CanonicalRecord(
                        row[0],row[1],row[2],row[3],row[4],
                        json.dumps(payload,ensure_ascii=False,sort_keys=True,
                                   separators=(",",":"),allow_nan=False),
                        tuple(refs),row[7],row[8],row[9],row[10],row[11],
                    )
                    try:
                        record = self._require_read(actor, record)
                    except RecordStoreError:
                        continue
                    records.append(record)
                return tuple(records)
        finally:
            conn.close()


    def list_records(self, owner_domain: str, record_type: str, *, actor_ref: str) -> tuple[CanonicalRecord, ...]:
        """List latest records for one owner/type without exposing historical duplicates."""
        owner = InMemoryRecordStore._text(owner_domain, "owner_domain", _DOMAIN, 48)
        kind = InMemoryRecordStore._text(record_type, "record_type", _TYPE, 64)
        actor = self._require_list(actor_ref, "list",
                                   f"record-set:{owner}:{kind}",
                                   "canonical_record_list")
        conn = self._connect()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    SELECT r.record_id,r.owner_domain,r.record_type,r.schema_version,r.version,
                           r.payload_json,r.references_json,r.source_ref,r.actor_ref,
                           r.recorded_tick,r.idempotency_key,r.supersedes_record_id
                    FROM sw_core.canonical_record r
                    WHERE r.owner_domain=%s AND r.record_type=%s
                      AND NOT EXISTS (
                        SELECT 1 FROM sw_core.canonical_record child
                        WHERE child.supersedes_record_id=r.record_id
                      )
                    ORDER BY r.recorded_tick,r.record_id
                    """, (owner, kind),
                )
                rows = cur.fetchall()
                records = []
                for row in rows:
                    payload = row[5] if not isinstance(row[5], str) else json.loads(row[5])
                    refs = row[6] if not isinstance(row[6], str) else json.loads(row[6])
                    record = CanonicalRecord(
                        row[0],row[1],row[2],row[3],row[4],
                        json.dumps(payload,ensure_ascii=False,sort_keys=True,
                                   separators=(",",":"),allow_nan=False),
                        tuple(refs),row[7],row[8],row[9],row[10],row[11],
                    )
                    try:
                        records.append(self._require_read(actor, record))
                    except RecordStoreError:
                        continue
                return tuple(records)
        finally:
            conn.close()
