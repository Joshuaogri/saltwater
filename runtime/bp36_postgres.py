"""BP36 PostgreSQL write boundary.

The caller must supply a trusted connection factory bound to the intended
(disposable/test or explicitly approved) database and the authoritative BP42
authorization callback. Authorization is evaluated before opening a connection.
This adapter never creates people or premises and never owns BP42 policy.
"""
from __future__ import annotations

import json
from typing import Callable

from runtime.bp36_social_context import SocialContextError, require_social_context_access


class BP36PostgresError(RuntimeError):
    """A BP36 PostgreSQL operation failed or violated its contract."""


def _required(value: str, name: str, limit: int = 200) -> str:
    if not isinstance(value, str) or not value.strip() or len(value.strip()) > limit:
        raise SocialContextError(f"invalid {name}")
    return value.strip()


def _tick(value: int) -> int:
    if type(value) is not int or value < 0:
        raise SocialContextError("simulation tick must be a non-negative integer")
    return value


def _existing_event(cur, *, idempotency_key: str, event_kind: str,
                    actor_kind: str, actor_ref: str, source_ref: str, tick: int,
                    payload: dict) -> str | None:
    """Return the prior aggregate for an exact replay; reject key reuse."""
    # Serialize the key check with every writer using this shared keyspace.
    # The unique constraint remains the final integrity backstop.
    cur.execute(
        "SELECT pg_advisory_xact_lock(hashtextextended(%s,0))",
        (f"bp36:idempotency:{idempotency_key}",),
    )
    cur.execute(
        """
        SELECT event_kind,aggregate_id::text,actor_kind,actor_ref,source_ref,
               effective_tick,event_payload
        FROM sw_social.social_context_event
        WHERE idempotency_key=%s
        """,
        (idempotency_key,),
    )
    row = cur.fetchone()
    if not row:
        return None
    stored_payload = row[6]
    if isinstance(stored_payload, str):
        try:
            stored_payload = json.loads(stored_payload)
        except ValueError as exc:
            raise BP36PostgresError("stored idempotency event payload is invalid") from exc
    expected = (event_kind, actor_kind, actor_ref, source_ref, tick, payload)
    actual = (row[0], row[2], row[3], row[4], row[5], stored_payload)
    if actual != expected:
        raise BP36PostgresError("idempotency key conflicts with an existing event")
    return str(row[1])


def _source_resource(value: str) -> str:
    source = _required(value, "source reference")
    return source if source.startswith("source:") else f"source:{source}"


def _require_linked_read(authorize: Callable, *, actor_kind: str, actor_ref: str,
                         resource: str, purpose: str) -> None:
    require_social_context_access(
        authorize=authorize, actor_kind=actor_kind, actor_ref=actor_ref,
        action="read", resource=resource, purpose=purpose,
    )

class BP36PostgresWriter:
    """Append-only BP36 writer gated by the real BP42 policy adapter.

    Only initial assertion/creation operations are provided here. Later state
    transitions must append a new version/event under a reviewed schema contract;
    this class deliberately does not UPDATE or DELETE social history.
    """

    def __init__(self, connect: Callable, authorize: Callable):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        if not callable(authorize):
            raise TypeError("a trusted BP42 authorization callback is required")
        self._connect = connect
        self._authorize = authorize

    def create_relationship(
        self, *, relationship_type: str, person_ids: tuple[int, ...],
        directionality: str, source_ref: str, basis: str, confidence: str,
        visibility: str, actor_kind: str, actor_ref: str, tick: int,
        idempotency_key: str,
    ) -> str:
        relationship_type = _required(relationship_type, "relationship type", 64).upper()
        source_ref = _required(source_ref, "source reference")
        basis = _required(basis, "relationship basis", 200)
        actor_ref = _required(actor_ref, "actor reference")
        idempotency_key = _required(idempotency_key, "idempotency key", 128)
        tick = _tick(tick)
        if not isinstance(person_ids, tuple) or len(person_ids) < 2:
            raise SocialContextError("at least two canonical BP03 person IDs are required")
        if any(type(person_id) is not int or person_id < 1 for person_id in person_ids):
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

        require_social_context_access(
            authorize=self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
            action="social_context.relationship.create",
            resource="social_context:relationships",
            purpose="social_context_recording",
        )
        _require_linked_read(
            self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
            resource=_source_resource(source_ref), purpose="social_context_relationship_source",
        )
        for person_id in person_ids:
            _require_linked_read(
                self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
                resource=f"person:{person_id}", purpose="social_context_relationship_party",
            )
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    replay = _existing_event(
                        cur, idempotency_key=idempotency_key,
                        event_kind="RELATIONSHIP_ASSERTED", actor_kind=actor_kind, actor_ref=actor_ref,
                        source_ref=source_ref, tick=tick,
                        payload={
                            "relationship_type": relationship_type,
                            "person_ids": list(person_ids),
                            "basis": basis,
                            "directionality": directionality,
                            "confidence": confidence,
                            "visibility": visibility,
                        },
                    )
                    if replay is not None:
                        return replay
                    cur.execute(
                        """
                        INSERT INTO sw_social.relationship_record
                          (relationship_type,directionality,status,verification,
                           confidence,visibility,basis,source_ref,created_tick,last_tick)
                        VALUES (%s,%s,'ASSERTED','UNVERIFIED',%s,%s,%s,%s,%s,%s)
                        RETURNING relationship_id::text
                        """,
                        (relationship_type, directionality, confidence, visibility,
                         basis, source_ref, tick, tick),
                    )
                    row = cur.fetchone()
                    if not row or not row[0]:
                        raise BP36PostgresError("relationship insert returned no identifier")
                    relationship_id = str(row[0])
                    for position, person_id in enumerate(person_ids, start=1):
                        cur.execute(
                            """
                            INSERT INTO sw_social.relationship_party
                              (relationship_id,person_id,party_position)
                            VALUES (%s,%s,%s)
                            """,
                            (relationship_id, person_id, position),
                        )
                    cur.execute(
                        """
                        INSERT INTO sw_social.relationship_state_version
                          (relationship_id,status,verification,effective_tick,
                           actor_kind,actor_ref,source_ref,reason)
                        VALUES (%s::uuid,'ASSERTED','UNVERIFIED',%s,%s,%s,%s,%s)
                        """,
                        (relationship_id, tick, actor_kind, actor_ref, source_ref, basis),
                    )
                    cur.execute(
                        """
                        INSERT INTO sw_social.social_context_event
                          (aggregate_kind,aggregate_id,event_kind,effective_tick,
                           actor_kind,actor_ref,source_ref,reason,idempotency_key,
                           event_payload)
                        VALUES ('relationship',%s::uuid,'RELATIONSHIP_ASSERTED',%s,
                                %s,%s,%s,%s,%s,%s::jsonb)
                        """,
                        (relationship_id, tick, actor_kind, actor_ref, source_ref,
                         basis, idempotency_key,
                         json.dumps({
                             "relationship_type": relationship_type,
                             "person_ids": list(person_ids),
                             "directionality": directionality,
                             "confidence": confidence,
                             "visibility": visibility,
                             "basis": basis,
                         })),
                    )
            return relationship_id
        except (SocialContextError, BP36PostgresError):
            raise
        except Exception as exc:
            raise BP36PostgresError("BP36 relationship transaction failed") from exc


    def transition_relationship(
        self, *, relationship_id: str, status: str, source_ref: str,
        reason: str, actor_kind: str, actor_ref: str, tick: int,
        idempotency_key: str, verification: str | None = None,
    ) -> str:
        """Append a verified/disputed/ended successor; never rewrite prior state."""
        relationship_id = _required(relationship_id, "relationship ID", 64)
        status = _required(status, "relationship status", 16).upper()
        source_ref = _required(source_ref, "source reference")
        reason = _required(reason, "transition reason", 500)
        actor_ref = _required(actor_ref, "actor reference")
        idempotency_key = _required(idempotency_key, "idempotency key", 128)
        tick = _tick(tick)
        if status not in {"ACTIVE", "DISPUTED", "ENDED", "SUPERSEDED"}:
            raise SocialContextError("invalid relationship transition status")
        if verification is not None:
            verification = _required(verification, "verification state", 16).upper()
            if verification not in {"UNVERIFIED", "VERIFIED", "DISPUTED"}:
                raise SocialContextError("invalid relationship verification state")
        if status == "ACTIVE" and verification != "VERIFIED":
            raise SocialContextError("activating a relationship requires explicit VERIFIED status")
        if status == "DISPUTED" and verification != "DISPUTED":
            raise SocialContextError("disputing a relationship requires explicit DISPUTED verification")
        require_social_context_access(
            authorize=self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
            action="social_context.relationship.transition",
            resource=f"relationship:{relationship_id}",
            purpose="social_context_recording",
        )
        _require_linked_read(
            self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
            resource=_source_resource(source_ref), purpose="social_context_relationship_source",
        )
        event_kind = f"RELATIONSHIP_{status}"
        payload = {"relationship_id": relationship_id, "status": status,
                   "verification": verification, "reason": reason}
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    replay = _existing_event(
                        cur, idempotency_key=idempotency_key,
                        event_kind=event_kind, actor_kind=actor_kind,
                        actor_ref=actor_ref, source_ref=source_ref,
                        tick=tick, payload=payload,
                    )
                    if replay is not None:
                        return replay
                    cur.execute(
                        "SELECT relationship_id FROM sw_social.relationship_record "
                        "WHERE relationship_id=%s::uuid FOR UPDATE",
                        (relationship_id,),
                    )
                    if not cur.fetchone():
                        raise BP36PostgresError("relationship does not exist")
                    cur.execute(
                        """
                        SELECT version_id::text,status,verification,effective_tick
                        FROM sw_social.relationship_state_version v
                        WHERE relationship_id=%s::uuid
                          AND NOT EXISTS (
                            SELECT 1 FROM sw_social.relationship_state_version s
                            WHERE s.supersedes_version_id=v.version_id
                          )
                        FOR UPDATE
                        """,
                        (relationship_id,),
                    )
                    prior = cur.fetchone()
                    if not prior:
                        raise BP36PostgresError("relationship has no current state version")
                    prior_id, prior_status, prior_verification, prior_tick = prior
                    allowed = {
                        "ASSERTED": {"ACTIVE", "DISPUTED", "ENDED", "SUPERSEDED"},
                        "ACTIVE": {"DISPUTED", "ENDED", "SUPERSEDED"},
                        "DISPUTED": {"ACTIVE", "ENDED", "SUPERSEDED"},
                        "ENDED": {"SUPERSEDED"},
                        "SUPERSEDED": set(),
                    }
                    if status not in allowed.get(prior_status, set()):
                        raise BP36PostgresError("invalid relationship state transition")
                    if tick < prior_tick:
                        raise SocialContextError("relationship transition tick cannot move backwards")
                    next_verification = verification or prior_verification
                    if status == "ACTIVE" and next_verification != "VERIFIED":
                        raise SocialContextError("active relationship requires VERIFIED status")
                    if status == "DISPUTED" and next_verification != "DISPUTED":
                        raise SocialContextError("disputed relationship requires DISPUTED verification")
                    cur.execute(
                        """
                        INSERT INTO sw_social.relationship_state_version
                          (relationship_id,status,verification,effective_tick,
                           actor_kind,actor_ref,source_ref,reason,supersedes_version_id)
                        VALUES (%s::uuid,%s,%s,%s,%s,%s,%s,%s,%s::uuid)
                        """,
                        (relationship_id, status, next_verification, tick,
                         actor_kind, actor_ref, source_ref, reason, prior_id),
                    )
                    cur.execute(
                        """
                        INSERT INTO sw_social.social_context_event
                          (aggregate_kind,aggregate_id,event_kind,effective_tick,
                           actor_kind,actor_ref,source_ref,reason,idempotency_key,event_payload)
                        VALUES ('relationship',%s::uuid,%s,%s,%s,%s,%s,%s,%s,%s::jsonb)
                        """,
                        (relationship_id, event_kind, tick, actor_kind, actor_ref,
                         source_ref, reason, idempotency_key, json.dumps(payload)),
                    )
            return relationship_id
        except (SocialContextError, BP36PostgresError):
            raise
        except Exception as exc:
            raise BP36PostgresError("BP36 relationship transition transaction failed") from exc

    def add_household_member(
        self, *, household_id: str, person_id: int, role: str,
        source_ref: str, actor_kind: str, actor_ref: str, tick: int,
        idempotency_key: str,
    ) -> str:
        household_id = _required(household_id, "household ID", 64)
        role = _required(role, "membership role", 80)
        source_ref = _required(source_ref, "source reference")
        actor_ref = _required(actor_ref, "actor reference")
        idempotency_key = _required(idempotency_key, "idempotency key", 128)
        tick = _tick(tick)
        if type(person_id) is not int or person_id < 1:
            raise SocialContextError("canonical positive BP03 person ID is required")
        require_social_context_access(
            authorize=self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
            action="social_context.membership.create",
            resource=f"household:{household_id}",
            purpose="social_context_recording",
        )
        _require_linked_read(
            self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
            resource=f"person:{person_id}", purpose="social_context_membership_source",
        )
        _require_linked_read(
            self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
            resource=_source_resource(source_ref), purpose="social_context_membership_source",
        )
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    replay = _existing_event(
                        cur, idempotency_key=idempotency_key,
                        event_kind="HOUSEHOLD_MEMBER_ADDED", actor_kind=actor_kind, actor_ref=actor_ref,
                        source_ref=source_ref, tick=tick,
                        payload={"household_id": household_id, "person_id": person_id, "role": role},
                    )
                    if replay is not None:
                        return replay
                    cur.execute(
                        "SELECT status FROM sw_social.household_record "
                        "WHERE household_id=%s::uuid FOR UPDATE",
                        (household_id,),
                    )
                    household = cur.fetchone()
                    if not household or household[0] != "ACTIVE":
                        raise BP36PostgresError("active household does not exist")
                    cur.execute(
                        "SELECT pg_advisory_xact_lock(hashtextextended(%s,0))",
                        (f"{household_id}:{person_id}",),
                    )
                    cur.execute(
                        """
                        SELECT membership_id,status,end_tick
                        FROM sw_social.household_membership m
                        WHERE household_id=%s::uuid AND person_id=%s
                          AND NOT EXISTS (
                            SELECT 1 FROM sw_social.household_membership successor
                            WHERE successor.supersedes_membership_id=m.membership_id
                          )
                        ORDER BY start_tick DESC,membership_id DESC
                        LIMIT 1
                        """,
                        (household_id, person_id),
                    )
                    prior_leaf = cur.fetchone()
                    supersedes_id = None
                    if prior_leaf:
                        prior_id, prior_status, prior_end_tick = prior_leaf
                        if prior_status == "ACTIVE":
                            raise BP36PostgresError("person already has an active household membership")
                        if prior_status != "ENDED":
                            raise BP36PostgresError("prior membership leaf has an invalid status")
                        if prior_end_tick is not None and tick < prior_end_tick:
                            raise SocialContextError("new membership cannot start before prior membership ended")
                        supersedes_id = prior_id
                    cur.execute(
                        """
                        INSERT INTO sw_social.household_membership
                          (household_id,person_id,role,status,source_ref,
                           supersedes_membership_id,start_tick,end_tick)
                        VALUES (%s::uuid,%s,%s,'ACTIVE',%s,%s::uuid,%s,NULL)
                        RETURNING membership_id::text
                        """,
                        (household_id, person_id, role, source_ref,
                         supersedes_id, tick),
                    )
                    row = cur.fetchone()
                    if not row or not row[0]:
                        raise BP36PostgresError("membership insert returned no identifier")
                    membership_id = str(row[0])
                    cur.execute(
                        """
                        INSERT INTO sw_social.social_context_event
                          (aggregate_kind,aggregate_id,event_kind,effective_tick,
                           actor_kind,actor_ref,source_ref,reason,idempotency_key,event_payload)
                        VALUES ('membership',%s::uuid,'HOUSEHOLD_MEMBER_ADDED',%s,
                                %s,%s,%s,'household membership added',%s,%s::jsonb)
                        """,
                        (membership_id, tick, actor_kind, actor_ref, source_ref,
                         idempotency_key, json.dumps({
                             "household_id": household_id, "person_id": person_id,
                             "role": role,
                         })),
                    )
            return membership_id
        except (SocialContextError, BP36PostgresError):
            raise
        except Exception as exc:
            raise BP36PostgresError("BP36 membership creation transaction failed") from exc

    def end_household_membership(
        self, *, membership_id: str, source_ref: str, reason: str,
        actor_kind: str, actor_ref: str, tick: int, idempotency_key: str,
    ) -> str:
        membership_id = _required(membership_id, "membership ID", 64)
        source_ref = _required(source_ref, "source reference")
        reason = _required(reason, "membership end reason", 500)
        actor_ref = _required(actor_ref, "actor reference")
        idempotency_key = _required(idempotency_key, "idempotency key", 128)
        tick = _tick(tick)
        require_social_context_access(
            authorize=self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
            action="social_context.membership.end",
            resource=f"membership:{membership_id}",
            purpose="social_context_recording",
        )
        _require_linked_read(
            self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
            resource=_source_resource(source_ref), purpose="social_context_membership_source",
        )
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    replay = _existing_event(
                        cur, idempotency_key=idempotency_key,
                        event_kind="HOUSEHOLD_MEMBER_ENDED", actor_kind=actor_kind, actor_ref=actor_ref,
                        source_ref=source_ref, tick=tick,
                        payload={"membership_id": membership_id, "reason": reason},
                    )
                    if replay is not None:
                        return replay
                    cur.execute(
                        """
                        SELECT household_id::text,person_id,role,start_tick,status
                        FROM sw_social.household_membership
                        WHERE household_membership.membership_id=%s::uuid AND household_membership.status='ACTIVE'
                          AND NOT EXISTS (
                            SELECT 1 FROM sw_social.household_membership successor
                            WHERE successor.supersedes_membership_id=household_membership.membership_id
                          )
                        FOR UPDATE
                        """,
                        (membership_id,),
                    )
                    prior = cur.fetchone()
                    if not prior or prior[4] != "ACTIVE":
                        raise BP36PostgresError("active membership does not exist")
                    household_id, person_id, role, start_tick, _ = prior
                    if tick < start_tick:
                        raise SocialContextError("membership cannot end before it starts")
                    cur.execute(
                        """
                        INSERT INTO sw_social.household_membership
                          (household_id,person_id,role,status,source_ref,
                           supersedes_membership_id,start_tick,end_tick)
                        VALUES (%s::uuid,%s,%s,'ENDED',%s,%s::uuid,%s,%s)
                        RETURNING membership_id::text
                        """,
                        (household_id, person_id, role, source_ref,
                         membership_id, start_tick, tick),
                    )
                    row = cur.fetchone()
                    if not row or not row[0]:
                        raise BP36PostgresError("ended membership version returned no identifier")
                    ended_id = str(row[0])
                    cur.execute(
                        """
                        INSERT INTO sw_social.social_context_event
                          (aggregate_kind,aggregate_id,event_kind,effective_tick,
                           actor_kind,actor_ref,source_ref,reason,idempotency_key,event_payload)
                        VALUES ('membership',%s::uuid,'HOUSEHOLD_MEMBER_ENDED',%s,
                                %s,%s,%s,%s,%s,%s::jsonb)
                        """,
                        (ended_id, tick, actor_kind, actor_ref, source_ref, reason,
                         idempotency_key, json.dumps({
                             "membership_id": membership_id, "reason": reason,
                         })),
                    )
            return ended_id
        except (SocialContextError, BP36PostgresError):
            raise
        except Exception as exc:
            raise BP36PostgresError("BP36 membership ending transaction failed") from exc

    def get_relationship(self, relationship_id: str, *, actor_kind: str,
                         actor_ref: str) -> dict | None:
        relationship_id = _required(relationship_id, "relationship ID", 64)
        actor_ref = _required(actor_ref, "actor reference")
        require_social_context_access(
            authorize=self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
            action="social_context.relationship.read",
            resource=f"relationship:{relationship_id}",
            purpose="social_context_access",
        )
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT r.relationship_id::text,r.relationship_type,r.directionality,
                               v.status,v.verification,r.confidence,r.visibility,r.basis,
                               r.source_ref,r.created_tick,v.effective_tick
                        FROM sw_social.relationship_record r
                        JOIN sw_social.relationship_state_version v
                          ON v.relationship_id=r.relationship_id
                         AND NOT EXISTS (
                           SELECT 1 FROM sw_social.relationship_state_version successor
                           WHERE successor.supersedes_version_id=v.version_id
                         )
                        WHERE r.relationship_id=%s::uuid
                        """,
                        (relationship_id,),
                    )
                    row = cur.fetchone()
                    if not row:
                        return None
                    cur.execute(
                        """
                        SELECT person_id,party_position
                        FROM sw_social.relationship_party
                        WHERE relationship_id=%s::uuid
                        ORDER BY party_position
                        """,
                        (relationship_id,),
                    )
                    parties = cur.fetchall()
            _require_linked_read(
                self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
                resource=_source_resource(row[8]), purpose="social_context_relationship_source",
            )
            for person_id, _position in parties:
                _require_linked_read(
                    self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
                    resource=f"person:{person_id}", purpose="social_context_relationship_party",
                )
            if row[6] != "PUBLIC":
                require_social_context_access(
                    authorize=self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
                    action="social_context.relationship.read_classified",
                    resource=f"relationship:{relationship_id}/visibility:{str(row[6]).lower()}",
                    purpose="social_context_classified_access",
                )
            return {
                "relationship_id": row[0], "relationship_type": row[1],
                "directionality": row[2], "status": row[3],
                "verification": row[4], "confidence": row[5],
                "visibility": row[6], "basis": row[7], "source_ref": row[8],
                "created_tick": row[9], "last_tick": row[10],
                "person_ids": tuple(item[0] for item in parties),
            }
        except SocialContextError:
            raise
        except Exception as exc:
            raise BP36PostgresError("BP36 relationship read failed") from exc

    def get_household(self, household_id: str, *, actor_kind: str,
                      actor_ref: str) -> dict | None:
        household_id = _required(household_id, "household ID", 64)
        actor_ref = _required(actor_ref, "actor reference")
        require_social_context_access(
            authorize=self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
            action="social_context.household.read",
            resource=f"household:{household_id}",
            purpose="social_context_access",
        )
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT household_id::text,premises_ref,temporary_basis,
                               status,source_ref,created_tick
                        FROM sw_social.household_record
                        WHERE household_id=%s::uuid
                        """,
                        (household_id,),
                    )
                    row = cur.fetchone()
                    if not row:
                        return None
                    _require_linked_read(
                        self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
                        resource=_source_resource(row[4]),
                        purpose="social_context_household_source",
                    )
                    if row[1] is not None:
                        _require_linked_read(
                            self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
                            resource=row[1] if ":" in row[1] else f"premises:{row[1]}",
                            purpose="social_context_household_source",
                        )
                    # Household authorization does not implicitly grant access
                    # to each linked membership record. Discover IDs only, authorize
                    # every membership, then fetch protected membership details.
                    cur.execute(
                        """
                        SELECT m.membership_id::text,m.person_id,m.source_ref
                        FROM sw_social.household_membership m
                        WHERE m.household_id=%s::uuid
                          AND NOT EXISTS (
                            SELECT 1 FROM sw_social.household_membership successor
                            WHERE successor.supersedes_membership_id=m.membership_id
                          )
                        ORDER BY m.start_tick,m.membership_id
                        """,
                        (household_id,),
                    )
                    membership_rows = cur.fetchall()
                    membership_ids = []
                    for membership_id, person_id, membership_source_ref in membership_rows:
                        require_social_context_access(
                            authorize=self._authorize, actor_kind=actor_kind,
                            actor_ref=actor_ref,
                            action="social_context.membership.read",
                            resource=f"membership:{membership_id}",
                            purpose="social_context_access",
                        )
                        _require_linked_read(
                            self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
                            resource=_source_resource(membership_source_ref),
                            purpose="social_context_membership_source",
                        )
                        _require_linked_read(
                            self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
                            resource=f"person:{person_id}",
                            purpose="social_context_membership_source",
                        )
                        membership_ids.append(membership_id)
                    if membership_ids:
                        cur.execute(
                            """
                            SELECT membership_id::text,person_id,role,status,
                                   start_tick,end_tick
                            FROM sw_social.household_membership
                            WHERE membership_id = ANY(%s::uuid[])
                            ORDER BY start_tick,membership_id
                            """,
                            (membership_ids,),
                        )
                        memberships = cur.fetchall()
                    else:
                        memberships = []
            return {
                "household_id": row[0], "premises_ref": row[1],
                "temporary_basis": row[2], "status": row[3],
                "source_ref": row[4], "created_tick": row[5],
                "memberships": tuple({
                    "membership_id": item[0], "person_id": item[1],
                    "role": item[2], "status": item[3],
                    "start_tick": item[4], "end_tick": item[5],
                } for item in memberships),
            }
        except SocialContextError:
            raise
        except Exception as exc:
            raise BP36PostgresError("BP36 household read failed") from exc

    def get_household_membership(self, membership_id: str, *,
                                 actor_kind: str, actor_ref: str) -> dict | None:
        membership_id = _required(membership_id, "membership ID", 64)
        actor_ref = _required(actor_ref, "actor reference")
        require_social_context_access(
            authorize=self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
            action="social_context.membership.read",
            resource=f"membership:{membership_id}",
            purpose="social_context_access",
        )
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT membership_id::text,household_id::text,person_id,
                               role,status,source_ref,supersedes_membership_id::text,
                               start_tick,end_tick
                        FROM sw_social.household_membership
                        WHERE membership_id=%s::uuid
                        """,
                        (membership_id,),
                    )
                    row = cur.fetchone()
            if not row:
                return None
            _require_linked_read(
                self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
                resource=_source_resource(row[5]),
                purpose="social_context_membership_source",
            )
            _require_linked_read(
                self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
                resource=f"person:{row[2]}",
                purpose="social_context_membership_source",
            )
            _require_linked_read(
                self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
                resource=f"household:{row[1]}",
                purpose="social_context_membership_source",
            )
            if row[6] is not None:
                require_social_context_access(
                    authorize=self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
                    action="social_context.membership.read",
                    resource=f"membership:{row[6]}",
                    purpose="social_context_membership_history",
                )
            return {
                "membership_id": row[0], "household_id": row[1],
                "person_id": row[2], "role": row[3], "status": row[4],
                "source_ref": row[5], "supersedes_membership_id": row[6],
                "start_tick": row[7], "end_tick": row[8],
            }
        except SocialContextError:
            raise
        except Exception as exc:
            raise BP36PostgresError("BP36 membership read failed") from exc

    def create_household(
        self, *, source_ref: str, actor_kind: str, actor_ref: str, tick: int,
        idempotency_key: str, premises_ref: str | None = None,
        temporary_basis: str | None = None,
    ) -> str:
        source_ref = _required(source_ref, "source reference")
        actor_ref = _required(actor_ref, "actor reference")
        idempotency_key = _required(idempotency_key, "idempotency key", 128)
        tick = _tick(tick)
        if (premises_ref is None) == (temporary_basis is None):
            raise SocialContextError("provide exactly one BP04 premises reference or temporary basis")
        if premises_ref is not None:
            premises_ref = _required(premises_ref, "premises reference", 240)
        if temporary_basis is not None:
            temporary_basis = _required(temporary_basis, "temporary household basis", 240)
        require_social_context_access(
            authorize=self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
            action="social_context.household.create",
            resource="social_context:households",
            purpose="social_context_recording",
        )
        _require_linked_read(
            self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
            resource=_source_resource(source_ref), purpose="social_context_household_source",
        )
        if premises_ref is not None:
            _require_linked_read(
                self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
                resource=premises_ref if ":" in premises_ref else f"premises:{premises_ref}",
                purpose="social_context_household_source",
            )
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    replay = _existing_event(
                        cur, idempotency_key=idempotency_key,
                        event_kind="HOUSEHOLD_CREATED", actor_kind=actor_kind, actor_ref=actor_ref,
                        source_ref=source_ref, tick=tick,
                        payload={"premises_ref": premises_ref, "temporary_basis": temporary_basis},
                    )
                    if replay is not None:
                        return replay
                    cur.execute(
                        """
                        INSERT INTO sw_social.household_record
                          (premises_ref,temporary_basis,status,source_ref,created_tick)
                        VALUES (%s,%s,'ACTIVE',%s,%s)
                        RETURNING household_id::text
                        """,
                        (premises_ref, temporary_basis, source_ref, tick),
                    )
                    row = cur.fetchone()
                    if not row or not row[0]:
                        raise BP36PostgresError("household insert returned no identifier")
                    household_id = str(row[0])
                    cur.execute(
                        """
                        INSERT INTO sw_social.social_context_event
                          (aggregate_kind,aggregate_id,event_kind,effective_tick,
                           actor_kind,actor_ref,source_ref,reason,idempotency_key,event_payload)
                        VALUES ('household',%s::uuid,'HOUSEHOLD_CREATED',%s,
                                %s,%s,%s,'household formed',%s,%s::jsonb)
                        """,
                        (household_id, tick, actor_kind, actor_ref, source_ref, idempotency_key,
                         json.dumps({"premises_ref": premises_ref, "temporary_basis": temporary_basis})),
                    )
            return household_id
        except (SocialContextError, BP36PostgresError):
            raise
        except Exception as exc:
            raise BP36PostgresError("BP36 household transaction failed") from exc
