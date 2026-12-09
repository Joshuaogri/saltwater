"""BP36 compact social relationships and household context.

Records link canonical BP03 people and BP04 premises/organisation refs; they do
not create identities or infer legal authority, guilt, consent or knowledge.
"""
from __future__ import annotations

from dataclasses import dataclass, replace
from typing import Literal
from uuid import UUID, uuid4

ActorKind = Literal["player", "npc_director"]
RELATIONSHIP_STATES = frozenset({"ASSERTED", "ACTIVE", "DISPUTED", "ENDED", "SUPERSEDED"})
VERIFICATION_STATES = frozenset({"UNVERIFIED", "VERIFIED", "DISPUTED"})
HOUSEHOLD_STATES = frozenset({"ACTIVE", "DISSOLVED"})
MEMBERSHIP_STATES = frozenset({"ACTIVE", "ENDED"})


class SocialContextError(ValueError):
    """A social-context record violates a BP36 rule."""


def _ref(value: str, label: str) -> str:
    if not isinstance(value, str) or not value.strip() or len(value) > 200:
        raise SocialContextError(f"invalid {label} reference")
    return value.strip()


def _tick(value: int) -> int:
    if type(value) is not int or value < 0:
        raise SocialContextError("simulation tick must be a non-negative integer")
    return value


def _actor(kind: str, ref: str) -> tuple[str, str]:
    if kind not in {"player", "npc_director"}:
        raise SocialContextError("actor must be the player or NPC Director")
    return kind, _ref(ref, "actor")


@dataclass(frozen=True, slots=True)
class SocialEvent:
    event_id: UUID
    kind: str
    tick: int
    actor_kind: str
    actor_ref: str
    source_ref: str
    reason: str


@dataclass(frozen=True, slots=True)
class Relationship:
    relationship_id: UUID
    relationship_type: str
    party_refs: tuple[str, ...]
    directionality: str
    status: str
    verification: str
    source_ref: str
    basis: str
    confidence: str
    visibility: str
    created_tick: int
    last_tick: int
    events: tuple[SocialEvent, ...]


@dataclass(frozen=True, slots=True)
class Household:
    household_id: UUID
    premises_ref: str | None
    temporary_basis: str | None
    status: str
    source_ref: str
    created_tick: int
    events: tuple[SocialEvent, ...]


@dataclass(frozen=True, slots=True)
class HouseholdMembership:
    membership_id: UUID
    household_id: UUID
    person_ref: str
    role: str
    status: str
    source_ref: str
    start_tick: int
    end_tick: int | None
    events: tuple[SocialEvent, ...]


def _event(kind: str, tick: int, actor_kind: str, actor_ref: str,
           source_ref: str, reason: str) -> SocialEvent:
    return SocialEvent(uuid4(), kind, tick, actor_kind, actor_ref,
                       source_ref, reason.strip())


def create_relationship(*, relationship_type: str, party_refs: tuple[str, ...],
                         source_ref: str, basis: str, actor_kind: str,
                         actor_ref: str, tick: int, directionality: str = "RECIPROCAL",
                         confidence: str = "UNASSESSED", visibility: str = "RESTRICTED"
                         ) -> Relationship:
    tick = _tick(tick)
    actor_kind, actor_ref = _actor(actor_kind, actor_ref)
    if not isinstance(relationship_type, str) or not relationship_type.strip() or len(relationship_type) > 64:
        raise SocialContextError("relationship type is required")
    if not isinstance(party_refs, tuple) or len(party_refs) < 2:
        raise SocialContextError("a relationship requires at least two parties")
    parties = tuple(_ref(x, "party") for x in party_refs)
    if len(set(parties)) != len(parties):
        raise SocialContextError("relationship parties must be unique")
    if directionality not in {"RECIPROCAL", "DIRECTED", "MULTI_PARTY"}:
        raise SocialContextError("invalid relationship directionality")
    if directionality == "DIRECTED" and len(parties) != 2:
        raise SocialContextError("directed relationships require exactly two parties")
    if confidence not in {"UNASSESSED", "LOW", "MEDIUM", "HIGH"}:
        raise SocialContextError("invalid confidence")
    if visibility not in {"PUBLIC", "INTERNAL", "RESTRICTED", "CONFIDENTIAL"}:
        raise SocialContextError("invalid visibility")
    basis = _ref(basis, "relationship basis")
    source_ref = _ref(source_ref, "source")
    event = _event("RELATIONSHIP_ASSERTED", tick, actor_kind, actor_ref, source_ref, basis)
    return Relationship(uuid4(), relationship_type.strip().upper(), parties,
                        directionality, "ASSERTED", "UNVERIFIED", source_ref,
                        basis, confidence, visibility, tick, tick, (event,))


def transition_relationship(record: Relationship, *, status: str,
                            verification: str | None = None, source_ref: str,
                            reason: str, actor_kind: str, actor_ref: str,
                            tick: int) -> Relationship:
    tick = _tick(tick)
    actor_kind, actor_ref = _actor(actor_kind, actor_ref)
    source_ref = _ref(source_ref, "source")
    reason = _ref(reason, "reason")
    if not isinstance(record, Relationship):
        raise SocialContextError("relationship record is required")
    allowed = {
        "ASSERTED": {"ACTIVE", "DISPUTED", "ENDED", "SUPERSEDED"},
        "ACTIVE": {"DISPUTED", "ENDED", "SUPERSEDED"},
        "DISPUTED": {"ACTIVE", "ENDED", "SUPERSEDED"},
        "ENDED": {"SUPERSEDED"},
        "SUPERSEDED": set(),
    }
    if status not in allowed[record.status] or tick < record.last_tick:
        raise SocialContextError("invalid relationship transition or earlier tick")
    next_verification = verification or record.verification
    if next_verification not in VERIFICATION_STATES:
        raise SocialContextError("invalid verification state")
    if status == "ACTIVE" and next_verification == "UNVERIFIED":
        raise SocialContextError("active relationship requires an explicit verification state")
    event = _event(f"RELATIONSHIP_{status}", tick, actor_kind, actor_ref, source_ref, reason)
    return replace(record, status=status, verification=next_verification,
                   last_tick=tick, events=record.events + (event,))


def create_household(*, source_ref: str, actor_kind: str, actor_ref: str,
                     tick: int, premises_ref: str | None = None,
                     temporary_basis: str | None = None) -> Household:
    tick = _tick(tick)
    actor_kind, actor_ref = _actor(actor_kind, actor_ref)
    source_ref = _ref(source_ref, "source")
    if (premises_ref is None) == (temporary_basis is None):
        raise SocialContextError("provide exactly one premises reference or temporary/no-fixed-address basis")
    premises = _ref(premises_ref, "premises") if premises_ref is not None else None
    temporary = _ref(temporary_basis, "temporary household basis") if temporary_basis is not None else None
    event = _event("HOUSEHOLD_CREATED", tick, actor_kind, actor_ref, source_ref, "household formed")
    return Household(uuid4(), premises, temporary, "ACTIVE", source_ref, tick, (event,))


def add_household_member(household: Household, *, person_ref: str, role: str,
                         source_ref: str, actor_kind: str, actor_ref: str,
                         tick: int, existing_memberships: tuple[HouseholdMembership, ...] = ()
                         ) -> HouseholdMembership:
    tick = _tick(tick)
    actor_kind, actor_ref = _actor(actor_kind, actor_ref)
    if not isinstance(household, Household) or household.status != "ACTIVE":
        raise SocialContextError("an active household is required")
    person_ref = _ref(person_ref, "person")
    source_ref = _ref(source_ref, "source")
    role = _ref(role, "membership role").upper()
    if any(m.person_ref == person_ref and m.status == "ACTIVE" and m.household_id == household.household_id
           for m in existing_memberships):
        raise SocialContextError("person already has active membership in this household")
    event = _event("HOUSEHOLD_MEMBER_ADDED", tick, actor_kind, actor_ref, source_ref, role)
    return HouseholdMembership(uuid4(), household.household_id, person_ref, role,
                               "ACTIVE", source_ref, tick, None, (event,))


def end_household_membership(membership: HouseholdMembership, *, source_ref: str,
                             reason: str, actor_kind: str, actor_ref: str,
                             tick: int) -> HouseholdMembership:
    tick = _tick(tick)
    actor_kind, actor_ref = _actor(actor_kind, actor_ref)
    if not isinstance(membership, HouseholdMembership) or membership.status != "ACTIVE":
        raise SocialContextError("only an active membership can be ended")
    if tick < membership.start_tick:
        raise SocialContextError("membership cannot end before it starts")
    source_ref = _ref(source_ref, "source")
    reason = _ref(reason, "reason")
    event = _event("HOUSEHOLD_MEMBER_ENDED", tick, actor_kind, actor_ref, source_ref, reason)
    return replace(membership, status="ENDED", end_tick=tick,
                   events=membership.events + (event,))



def require_social_context_access(*, authorize, actor_kind: str, actor_ref: str,
                                  action: str, resource: str, purpose: str) -> None:
    """Delegate every protected BP36 read to BP42; never infer access from labels.

    The callback must be a trusted adapter to the authoritative BP42 policy and
    must return the literal boolean True. Missing, failing or ambiguous adapters
    fail closed. This module deliberately does not duplicate BP42 grant logic.
    """
    actor_kind, actor_ref = _actor(actor_kind, actor_ref)
    action = _ref(action, "access action")
    resource = _ref(resource, "access resource")
    purpose = _ref(purpose, "access purpose")
    if not callable(authorize):
        raise SocialContextError("BP42 social-context authorization provider is not connected")
    try:
        allowed = authorize(actor_kind, actor_ref, action, resource, purpose)
    except Exception as exc:
        raise SocialContextError("BP42 social-context authorization is unavailable") from exc
    if allowed is not True:
        raise SocialContextError("social-context access denied")


def read_relationship(record: Relationship, *, actor_kind: str, actor_ref: str,
                      authorize) -> Relationship:
    """Return a relationship only after a BP42 decision for this exact record."""
    if not isinstance(record, Relationship):
        raise SocialContextError("relationship record is required")
    require_social_context_access(
        authorize=authorize, actor_kind=actor_kind, actor_ref=actor_ref,
        action="social_context.relationship.read",
        resource=f"relationship:{record.relationship_id}",
        purpose="social_context_access",
    )
    return record


def read_household(household: Household, *, actor_kind: str, actor_ref: str,
                   authorize) -> Household:
    """Return household context only after a BP42 decision for this exact record."""
    if not isinstance(household, Household):
        raise SocialContextError("household record is required")
    require_social_context_access(
        authorize=authorize, actor_kind=actor_kind, actor_ref=actor_ref,
        action="social_context.household.read",
        resource=f"household:{household.household_id}",
        purpose="social_context_access",
    )
    return household


def read_household_membership(membership: HouseholdMembership, *, actor_kind: str,
                              actor_ref: str, authorize) -> HouseholdMembership:
    """Return membership history only after a BP42 decision for this exact record."""
    if not isinstance(membership, HouseholdMembership):
        raise SocialContextError("household membership record is required")
    require_social_context_access(
        authorize=authorize, actor_kind=actor_kind, actor_ref=actor_ref,
        action="social_context.membership.read",
        resource=f"membership:{membership.membership_id}",
        purpose="social_context_access",
    )
    return membership



def bp42_social_context_authorizer(policy):
    """Adapt the existing BP42 policy engine to BP36's narrow read callback.

    This is an adapter, not a second permission engine. The supplied policy
    remains authoritative and its normal decision audit is retained.
    """
    from runtime.bp42_game_access import (
        GameAccessPolicy, GameActor, GameActorKind,
    )
    if not isinstance(policy, GameAccessPolicy):
        raise SocialContextError("an authoritative BP42 GameAccessPolicy is required")

    def authorize(actor_kind: str, actor_ref: str, action: str,
                  resource: str, purpose: str) -> bool:
        kind = {
            "player": GameActorKind.PLAYER,
            "npc_director": GameActorKind.NPC_DIRECTOR,
        }.get(actor_kind)
        if kind is None:
            raise SocialContextError("unsupported BP36 actor kind")
        decision = policy.decide(
            GameActor(actor_ref, kind), action=action,
            resource=resource, purpose=purpose,
        )
        return decision.allowed

    return authorize



@dataclass(frozen=True, slots=True)
class PersonKnowledgeProjection:
    """Minimum-necessary BP03 knowledge metadata for one canonical person."""
    knowledge_id: int
    person_id: int
    knowledge_kind: str
    information_ref: str
    source_event_id: int
    source_person_id: int | None
    acquired_tick: int
    confidence: float
    source_ref: str


class PostgresBP03PersonKnowledgeReader:
    """Read an NPC's existing BP03 knowledge through BP42 and BP36 chronology.

    This adapter reuses sw_people.person_knowledge_item. It does not create a
    second knowledge store, copy hidden truth, or expose the referenced content.
    """
    def __init__(self, connect, authorize):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        if not callable(authorize):
            raise TypeError("a trusted BP42 authorizer is required")
        self._connect = connect
        self._authorize = authorize

    def read_for_person(self, person_id: int, *, actor_kind: str,
                        actor_ref: str, as_of_tick: int) -> tuple[PersonKnowledgeProjection, ...]:
        if type(person_id) is not int or person_id < 1:
            raise SocialContextError("canonical BP03 person ID is required")
        as_of_tick = _tick(as_of_tick)
        require_social_context_access(
            authorize=self._authorize, actor_kind=actor_kind, actor_ref=actor_ref,
            action="social_context.person_knowledge.read",
            resource=f"person:{person_id}", purpose="npc_knowledge_projection",
        )
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT knowledge_id, person_id, knowledge_kind,
                               information_ref, source_event_id, source_person_id,
                               acquired_tick, confidence, source_ref
                        FROM sw_people.person_knowledge_item
                        WHERE person_id=%s
                          AND acquired_tick<=%s
                          AND recorded_tick<=%s
                        ORDER BY acquired_tick, knowledge_id
                        """,
                        (person_id, as_of_tick, as_of_tick),
                    )
                    rows = cur.fetchall()
            return tuple(
                PersonKnowledgeProjection(
                    knowledge_id=row[0], person_id=row[1],
                    knowledge_kind=row[2], information_ref=row[3],
                    source_event_id=row[4], source_person_id=row[5],
                    acquired_tick=row[6], confidence=float(row[7]),
                    source_ref=row[8],
                )
                for row in rows
            )
        except SocialContextError:
            raise
        except Exception as exc:
            raise SocialContextError("BP03 person knowledge could not be read") from exc



def bp36_bp03_knowledge_restore_validator(connect, checkpoint_tick: int):
    """Build a read-only BP39 restore gate for BP03's authoritative knowledge ledger.

    The caller must bind connect to the isolated restore target, not production.
    This validates BP03 chronology and source-event integrity at the checkpoint;
    it does not validate referenced content visibility or NPC dialogue behaviour.
    """
    if not callable(connect):
        raise TypeError("connect must be a trusted isolated-restore connection factory")
    checkpoint_tick = _tick(checkpoint_tick)

    def validate(_checkpoint_report: dict) -> dict:
        conn = connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT count(*)::bigint,
                               count(*) FILTER (
                                 WHERE k.acquired_tick>%s
                                    OR k.recorded_tick>%s
                                    OR e.event_id IS NULL
                                    OR e.world_tick>k.acquired_tick
                               )::bigint
                        FROM sw_people.person_knowledge_item k
                        LEFT JOIN sw_core.simulation_event e
                          ON e.event_id=k.source_event_id
                        """,
                        (checkpoint_tick, checkpoint_tick),
                    )
                    row = cur.fetchone()
            total, invalid = int(row[0]), int(row[1])
            return {
                "status": "pass" if invalid == 0 else "fail",
                "record_type": "bp03_person_knowledge",
                "checkpoint_tick": checkpoint_tick,
                "record_count": total,
                "invalid_chronology_or_source_count": invalid,
                "source": "sw_people.person_knowledge_item",
            }
        except Exception as exc:
            return {
                "status": "fail",
                "record_type": "bp03_person_knowledge",
                "checkpoint_tick": checkpoint_tick,
                "reason": "bp03_knowledge_restore_validation_failed",
                "detail": type(exc).__name__,
            }
        finally:
            conn.close()

    return validate
