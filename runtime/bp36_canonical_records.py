"""BP36 relationship/household persistence through BP38 canonical records.

BP36 owns the typed social-context payloads and BP42 disclosure rules. BP38
owns immutable record versions, provenance, idempotency and event history.
This adapter deliberately does not resurrect the retired sw_social schema.
"""
from __future__ import annotations

from uuid import uuid4

from runtime.bp36_social_context import SocialContextError, require_social_context_access


class BP36CanonicalRecordWriter:
    def __init__(self, record_store, authorize, storage_actor_ref: str):
        if record_store is None:
            raise TypeError("BP38 canonical record store is required")
        if not callable(authorize):
            raise TypeError("trusted BP42 authorization callback is required")
        if not isinstance(storage_actor_ref, str) or not storage_actor_ref.strip():
            raise TypeError("canonical storage actor is required")
        self._records = record_store
        self._authorize = authorize
        self._storage_actor_ref = storage_actor_ref

    @staticmethod
    def _required(value, name, limit=200):
        if not isinstance(value, str) or not value.strip() or len(value.strip()) > limit:
            raise SocialContextError(f"invalid {name}")
        return value.strip()

    @staticmethod
    def _tick(value):
        if type(value) is not int or value < 0:
            raise SocialContextError("simulation tick must be a non-negative integer")
        return value

    @staticmethod
    def _source(value):
        value = BP36CanonicalRecordWriter._required(value, "source reference")
        return value if value.startswith("source:") else f"source:{value}"

    @staticmethod
    def _payload(record):
        value = record.payload()
        if not isinstance(value, dict):
            raise SocialContextError("stored social-context payload is invalid")
        return value

    def _require(self, actor_kind, actor_ref, action, resource, purpose):
        require_social_context_access(
            authorize=self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
            action=action, resource=resource, purpose=purpose,
        )

    def _linked_read(self, actor_kind, actor_ref, resource, purpose):
        self._require(actor_kind, actor_ref, "read", resource, purpose)

    def _list(self, record_type):
        return self._records.list_records(
            "social_context", record_type, actor_ref=self._storage_actor_ref,
        )

    def _find(self, record_type, key, value):
        for record in self._list(record_type):
            if self._payload(record).get(key) == value:
                return record
        return None

    def _idempotent(self, record_type, key, field="created_idempotency_key"):
        for record in self._list(record_type):
            payload = self._payload(record)
            history = payload.get("transition_history", [])
            if (
                payload.get(field) == key
                or payload.get("last_transition_idempotency_key") == key
                or any(item.get("idempotency_key") == key for item in history if isinstance(item, dict))
            ):
                return record
        return None

    def create_relationship(
        self, *, relationship_type, person_ids, directionality, source_ref,
        basis, confidence, visibility, actor_kind, actor_ref, tick,
        idempotency_key,
    ) -> str:
        relationship_type = self._required(relationship_type, "relationship type", 64).upper()
        source_ref = self._required(source_ref, "source reference")
        basis = self._required(basis, "relationship basis", 200)
        actor_ref = self._required(actor_ref, "actor reference")
        idempotency_key = self._required(idempotency_key, "idempotency key", 128)
        tick = self._tick(tick)
        if not isinstance(person_ids, tuple) or len(person_ids) < 2:
            raise SocialContextError("at least two canonical BP03 person IDs are required")
        if any(type(value) is not int or value < 1 for value in person_ids):
            raise SocialContextError("relationship parties must be canonical positive BP03 IDs")
        if len(set(person_ids)) != len(person_ids):
            raise SocialContextError("relationship parties must be unique")
        if directionality not in {"RECIPROCAL", "DIRECTED", "MULTI_PARTY"}:
            raise SocialContextError("invalid relationship directionality")
        if directionality == "DIRECTED" and len(person_ids) != 2:
            raise SocialContextError("directed relationships require exactly two parties")
        if confidence not in {"UNASSESSED", "LOW", "MEDIUM", "HIGH"}:
            raise SocialContextError("invalid confidence")
        if visibility not in {"PUBLIC", "INTERNAL", "RESTRICTED", "CONFIDENTIAL"}:
            raise SocialContextError("invalid visibility")

        self._require(actor_kind, actor_ref, "social_context.relationship.create",
                      "social_context:relationships", "social_context_recording")
        self._linked_read(actor_kind, actor_ref, self._source(source_ref),
                          "social_context_relationship_source")
        for person_id in person_ids:
            self._linked_read(actor_kind, actor_ref, f"person:{person_id}",
                              "social_context_relationship_party")

        replay = self._idempotent("relationship", idempotency_key)
        if replay is not None:
            payload = self._payload(replay)
            expected = (relationship_type, list(person_ids), directionality, basis,
                        confidence, visibility, self._source(source_ref), tick)
            actual = (payload.get("relationship_type"), payload.get("person_ids"),
                      payload.get("directionality"), payload.get("basis"),
                      payload.get("confidence"), payload.get("visibility"),
                      payload.get("source_ref"), payload.get("created_tick"))
            if actual != expected:
                raise SocialContextError("relationship idempotency key conflicts with an existing record")
            return payload["relationship_id"]

        relationship_id = str(uuid4())
        payload = {
            "relationship_id": relationship_id,
            "relationship_type": relationship_type,
            "person_ids": list(person_ids),
            "directionality": directionality,
            "status": "ASSERTED",
            "verification": "UNVERIFIED",
            "confidence": confidence,
            "visibility": visibility,
            "basis": basis,
            "source_ref": self._source(source_ref),
            "created_tick": tick,
            "last_tick": tick,
            "created_idempotency_key": idempotency_key,
            "last_transition_idempotency_key": None,
            "transition_history": [],
        }
        refs = [f"bp03:person:{value}" for value in person_ids]
        refs.append(f"bp36:idempotency:{idempotency_key}")
        record = self._records.create_record(
            owner_domain="social_context", record_type="relationship", schema_version=1,
            payload=payload, references=tuple(refs), source_ref=self._source(source_ref),
            actor_ref=actor_ref, authorization_actor_ref=self._storage_actor_ref,
            recorded_tick=tick, idempotency_key=f"bp36:relationship:{idempotency_key}",
        )
        return self._payload(record)["relationship_id"]

    def transition_relationship(
        self, *, relationship_id, status, source_ref, reason, actor_kind,
        actor_ref, tick, idempotency_key, verification=None,
    ) -> str:
        relationship_id = self._required(relationship_id, "relationship ID", 64)
        status = self._required(status, "relationship status", 16).upper()
        source_ref = self._required(source_ref, "source reference")
        reason = self._required(reason, "transition reason", 500)
        actor_ref = self._required(actor_ref, "actor reference")
        idempotency_key = self._required(idempotency_key, "idempotency key", 128)
        tick = self._tick(tick)
        if status not in {"ACTIVE", "DISPUTED", "ENDED", "SUPERSEDED"}:
            raise SocialContextError("invalid relationship transition status")
        if verification is not None:
            verification = self._required(verification, "verification state", 16).upper()
            if verification not in {"UNVERIFIED", "VERIFIED", "DISPUTED"}:
                raise SocialContextError("invalid relationship verification state")
        if status == "ACTIVE" and verification != "VERIFIED":
            raise SocialContextError("activating a relationship requires explicit VERIFIED status")
        if status == "DISPUTED" and verification != "DISPUTED":
            raise SocialContextError("disputing a relationship requires explicit DISPUTED verification")

        self._require(actor_kind, actor_ref, "social_context.relationship.transition",
                      f"relationship:{relationship_id}", "social_context_recording")
        self._linked_read(actor_kind, actor_ref, self._source(source_ref),
                          "social_context_relationship_source")
        record = self._find("relationship", "relationship_id", relationship_id)
        if record is None:
            raise SocialContextError("relationship does not exist")
        payload = self._payload(record)
        if (
            payload.get("last_transition_idempotency_key") == idempotency_key
            or any(item.get("idempotency_key") == idempotency_key
                   for item in payload.get("transition_history", [])
                   if isinstance(item, dict))
        ):
            return relationship_id
        allowed = {
            "ASSERTED": {"ACTIVE", "DISPUTED", "ENDED", "SUPERSEDED"},
            "ACTIVE": {"DISPUTED", "ENDED", "SUPERSEDED"},
            "DISPUTED": {"ACTIVE", "ENDED", "SUPERSEDED"},
            "ENDED": {"SUPERSEDED"},
            "SUPERSEDED": set(),
        }
        if status not in allowed.get(payload.get("status"), set()):
            raise SocialContextError("invalid relationship state transition")
        if tick < int(payload["last_tick"]):
            raise SocialContextError("relationship transition tick cannot move backwards")
        next_verification = verification or payload["verification"]
        if status == "ACTIVE" and next_verification != "VERIFIED":
            raise SocialContextError("active relationship requires VERIFIED status")
        if status == "DISPUTED" and next_verification != "DISPUTED":
            raise SocialContextError("disputed relationship requires DISPUTED verification")
        updated = dict(payload)
        updated.update({
            "status": status, "verification": next_verification, "last_tick": tick,
            "source_ref": self._source(source_ref),
            "last_transition_idempotency_key": idempotency_key,
            "transition_history": list(payload.get("transition_history", [])) + [{
                "status": status, "verification": next_verification,
                "effective_tick": tick, "actor_ref": actor_ref,
                "source_ref": self._source(source_ref), "reason": reason,
                "idempotency_key": idempotency_key,
            }],
        })
        refs = tuple(dict.fromkeys((*record.references, f"bp36:idempotency:{idempotency_key}")))
        self._records.correct_record(
            record.record_id, payload=updated, references=refs,
            source_ref=self._source(source_ref), actor_ref=actor_ref,
            authorization_actor_ref=self._storage_actor_ref, recorded_tick=tick,
            reason=reason, idempotency_key=f"bp36:relationship-transition:{idempotency_key}",
        )
        return relationship_id

    def create_household(
        self, *, source_ref, actor_kind, actor_ref, tick, idempotency_key,
        premises_ref=None, temporary_basis=None,
    ) -> str:
        source_ref = self._required(source_ref, "source reference")
        actor_ref = self._required(actor_ref, "actor reference")
        idempotency_key = self._required(idempotency_key, "idempotency key", 128)
        tick = self._tick(tick)
        if (premises_ref is None) == (temporary_basis is None):
            raise SocialContextError("provide exactly one BP04 premises reference or temporary basis")
        if premises_ref is not None:
            premises_ref = self._required(premises_ref, "premises reference", 240)
        if temporary_basis is not None:
            temporary_basis = self._required(temporary_basis, "temporary household basis", 240)
        self._require(actor_kind, actor_ref, "social_context.household.create",
                      "social_context:households", "social_context_recording")
        self._linked_read(actor_kind, actor_ref, self._source(source_ref),
                          "social_context_household_source")
        if premises_ref is not None:
            self._linked_read(actor_kind, actor_ref,
                              premises_ref if ":" in premises_ref else f"premises:{premises_ref}",
                              "social_context_household_source")
        replay = self._idempotent("household", idempotency_key)
        if replay is not None:
            payload = self._payload(replay)
            if (payload.get("premises_ref"), payload.get("temporary_basis"),
                payload.get("source_ref"), payload.get("created_tick")) != (
                premises_ref, temporary_basis, self._source(source_ref), tick
            ):
                raise SocialContextError("household idempotency key conflicts with an existing record")
            return payload["household_id"]
        household_id = str(uuid4())
        payload = {
            "household_id": household_id, "premises_ref": premises_ref,
            "temporary_basis": temporary_basis, "status": "ACTIVE",
            "source_ref": self._source(source_ref), "created_tick": tick,
            "created_idempotency_key": idempotency_key,
        }
        refs = [f"bp36:idempotency:{idempotency_key}"]
        if premises_ref is not None:
            refs.append(premises_ref if premises_ref.startswith("bp04:")
                        else f"bp04:premises:{premises_ref}")
        record = self._records.create_record(
            owner_domain="social_context", record_type="household", schema_version=1,
            payload=payload, references=tuple(refs), source_ref=self._source(source_ref),
            actor_ref=actor_ref, authorization_actor_ref=self._storage_actor_ref,
            recorded_tick=tick, idempotency_key=f"bp36:household:{idempotency_key}",
        )
        return self._payload(record)["household_id"]

    def add_household_member(
        self, *, household_id, person_id, role, source_ref, actor_kind,
        actor_ref, tick, idempotency_key,
    ) -> str:
        household_id = self._required(household_id, "household ID", 64)
        role = self._required(role, "membership role", 80)
        source_ref = self._required(source_ref, "source reference")
        actor_ref = self._required(actor_ref, "actor reference")
        idempotency_key = self._required(idempotency_key, "idempotency key", 128)
        tick = self._tick(tick)
        if type(person_id) is not int or person_id < 1:
            raise SocialContextError("canonical positive BP03 person ID is required")
        self._require(actor_kind, actor_ref, "social_context.membership.create",
                      f"household:{household_id}", "social_context_recording")
        self._linked_read(actor_kind, actor_ref, f"person:{person_id}",
                          "social_context_membership_source")
        self._linked_read(actor_kind, actor_ref, self._source(source_ref),
                          "social_context_membership_source")
        household = self._find("household", "household_id", household_id)
        if household is None or self._payload(household).get("status") != "ACTIVE":
            raise SocialContextError("active household does not exist")
        replay = self._idempotent("household_membership", idempotency_key)
        if replay is not None:
            payload = self._payload(replay)
            if (payload.get("household_id"), payload.get("person_id"),
                payload.get("role"), payload.get("source_ref"), payload.get("start_tick")) != (
                household_id, person_id, role, self._source(source_ref), tick
            ):
                raise SocialContextError("membership idempotency key conflicts with an existing record")
            return payload["membership_id"]
        membership_id = str(uuid4())
        payload = {
            "membership_id": membership_id, "household_id": household_id,
            "person_id": person_id, "role": role, "status": "ACTIVE",
            "source_ref": self._source(source_ref), "start_tick": tick,
            "end_tick": None, "supersedes_membership_id": None,
            "created_idempotency_key": idempotency_key,
            "last_transition_idempotency_key": None,
            "transition_history": [],
        }
        refs = (
            f"bp36:household:{household_id}", f"bp03:person:{person_id}",
            f"bp36:idempotency:{idempotency_key}",
        )
        record = self._records.create_record(
            owner_domain="social_context", record_type="household_membership", schema_version=1,
            payload=payload, references=refs, source_ref=self._source(source_ref),
            actor_ref=actor_ref, authorization_actor_ref=self._storage_actor_ref,
            recorded_tick=tick, idempotency_key=f"bp36:membership:{idempotency_key}",
        )
        return self._payload(record)["membership_id"]

    def end_household_membership(
        self, *, membership_id, source_ref, reason, actor_kind, actor_ref,
        tick, idempotency_key,
    ) -> str:
        membership_id = self._required(membership_id, "membership ID", 64)
        source_ref = self._required(source_ref, "source reference")
        reason = self._required(reason, "ending reason", 500)
        actor_ref = self._required(actor_ref, "actor reference")
        idempotency_key = self._required(idempotency_key, "idempotency key", 128)
        tick = self._tick(tick)
        self._require(actor_kind, actor_ref, "social_context.membership.end",
                      f"membership:{membership_id}", "social_context_recording")
        self._linked_read(actor_kind, actor_ref, self._source(source_ref),
                          "social_context_membership_source")
        record = self._find("household_membership", "membership_id", membership_id)
        if record is None:
            raise SocialContextError("membership does not exist")
        payload = self._payload(record)
        if (
            payload.get("last_transition_idempotency_key") == idempotency_key
            or any(item.get("idempotency_key") == idempotency_key
                   for item in payload.get("transition_history", [])
                   if isinstance(item, dict))
        ):
            return membership_id
        if payload.get("status") != "ACTIVE":
            raise SocialContextError("active membership does not exist")
        if tick < int(payload["start_tick"]):
            raise SocialContextError("membership cannot end before it starts")
        updated = dict(payload)
        updated.update({
            "status": "ENDED", "end_tick": tick,
            "source_ref": self._source(source_ref),
            "end_reason": reason,
            "last_transition_idempotency_key": idempotency_key,
            "transition_history": list(payload.get("transition_history", [])) + [{
                "status": "ENDED", "effective_tick": tick, "actor_ref": actor_ref,
                "source_ref": self._source(source_ref), "reason": reason,
                "idempotency_key": idempotency_key,
            }],
        })
        refs = tuple(dict.fromkeys((*record.references, f"bp36:idempotency:{idempotency_key}")))
        self._records.correct_record(
            record.record_id, payload=updated, references=refs,
            source_ref=self._source(source_ref), actor_ref=actor_ref,
            authorization_actor_ref=self._storage_actor_ref, recorded_tick=tick,
            reason=reason, idempotency_key=f"bp36:membership-end:{idempotency_key}",
        )
        return membership_id

    def get_relationship(self, relationship_id: str, *, actor_kind: str, actor_ref: str):
        relationship_id = self._required(relationship_id, "relationship ID", 64)
        actor_ref = self._required(actor_ref, "actor reference")
        self._require(actor_kind, actor_ref, "social_context.relationship.read",
                      f"relationship:{relationship_id}", "social_context_access")
        record = self._find("relationship", "relationship_id", relationship_id)
        if record is None:
            return None
        p = self._payload(record)
        self._linked_read(actor_kind, actor_ref, p["source_ref"],
                          "social_context_relationship_source")
        for person_id in p["person_ids"]:
            self._linked_read(actor_kind, actor_ref, f"person:{person_id}",
                              "social_context_relationship_party")
        if p["visibility"] != "PUBLIC":
            self._require(actor_kind, actor_ref, "social_context.relationship.read_classified",
                          f"relationship:{relationship_id}/visibility:{p['visibility'].lower()}",
                          "social_context_classified_access")
        return {**p, "person_ids": tuple(p["person_ids"])}

    def get_household(self, household_id: str, *, actor_kind: str, actor_ref: str):
        household_id = self._required(household_id, "household ID", 64)
        actor_ref = self._required(actor_ref, "actor reference")
        self._require(actor_kind, actor_ref, "social_context.household.read",
                      f"household:{household_id}", "social_context_access")
        record = self._find("household", "household_id", household_id)
        if record is None:
            return None
        p = self._payload(record)
        self._linked_read(actor_kind, actor_ref, p["source_ref"],
                          "social_context_household_source")
        if p["premises_ref"] is not None:
            self._linked_read(actor_kind, actor_ref,
                              p["premises_ref"] if ":" in p["premises_ref"] else f"premises:{p['premises_ref']}",
                              "social_context_household_source")
        memberships = []
        for item in self._list("household_membership"):
            m = self._payload(item)
            if m.get("household_id") != household_id:
                continue
            self._require(actor_kind, actor_ref, "social_context.membership.read",
                          f"membership:{m['membership_id']}", "social_context_access")
            self._linked_read(actor_kind, actor_ref, m["source_ref"],
                              "social_context_membership_source")
            self._linked_read(actor_kind, actor_ref, f"person:{m['person_id']}",
                              "social_context_membership_source")
            memberships.append({
                "membership_id": m["membership_id"], "person_id": m["person_id"],
                "role": m["role"], "status": m["status"],
                "start_tick": m["start_tick"], "end_tick": m["end_tick"],
            })
        return {**p, "memberships": tuple(memberships)}

    def get_household_membership(self, membership_id: str, *, actor_kind: str, actor_ref: str):
        membership_id = self._required(membership_id, "membership ID", 64)
        actor_ref = self._required(actor_ref, "actor reference")
        self._require(actor_kind, actor_ref, "social_context.membership.read",
                      f"membership:{membership_id}", "social_context_access")
        record = self._find("household_membership", "membership_id", membership_id)
        if record is None:
            return None
        p = self._payload(record)
        self._linked_read(actor_kind, actor_ref, p["source_ref"],
                          "social_context_membership_source")
        self._linked_read(actor_kind, actor_ref, f"person:{p['person_id']}",
                          "social_context_membership_source")
        self._linked_read(actor_kind, actor_ref, f"household:{p['household_id']}",
                          "social_context_membership_source")
        return p
