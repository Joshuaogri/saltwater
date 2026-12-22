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


def _require_source_and_link_access(*, authorize, actor_kind: str,
                                    actor_ref: str, source_ref: str,
                                    linked_refs: tuple[str, ...],
                                    purpose: str) -> None:
    """Recheck source and linked-identity grants before returning a projection."""
    source_resource = source_ref if source_ref.startswith("source:") else f"source:{source_ref}"
    require_social_context_access(
        authorize=authorize, actor_kind=actor_kind, actor_ref=actor_ref,
        action="read", resource=source_resource, purpose=purpose,
    )
    for linked_ref in linked_refs:
        require_social_context_access(
            authorize=authorize, actor_kind=actor_kind, actor_ref=actor_ref,
            action="read", resource=linked_ref, purpose=purpose,
        )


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
    _require_source_and_link_access(
        authorize=authorize, actor_kind=actor_kind, actor_ref=actor_ref,
        source_ref=record.source_ref, linked_refs=record.party_refs,
        purpose="social_context_relationship_source",
    )
    if record.visibility != "PUBLIC":
        require_social_context_access(
            authorize=authorize, actor_kind=actor_kind, actor_ref=actor_ref,
            action="social_context.relationship.read_classified",
            resource=f"relationship:{record.relationship_id}/visibility:{record.visibility.lower()}",
            purpose="social_context_classified_access",
        )
    for event in record.events:
        _require_source_and_link_access(
            authorize=authorize, actor_kind=actor_kind, actor_ref=actor_ref,
            source_ref=event.source_ref, linked_refs=(),
            purpose="social_context_relationship_history",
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
    linked = (household.premises_ref,) if household.premises_ref else ()
    _require_source_and_link_access(
        authorize=authorize, actor_kind=actor_kind, actor_ref=actor_ref,
        source_ref=household.source_ref, linked_refs=linked,
        purpose="social_context_household_source",
    )
    for event in household.events:
        _require_source_and_link_access(
            authorize=authorize, actor_kind=actor_kind, actor_ref=actor_ref,
            source_ref=event.source_ref, linked_refs=(),
            purpose="social_context_household_history",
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
    _require_source_and_link_access(
        authorize=authorize, actor_kind=actor_kind, actor_ref=actor_ref,
        source_ref=membership.source_ref,
        linked_refs=(membership.person_ref, f"household:{membership.household_id}"),
        purpose="social_context_membership_source",
    )
    for event in membership.events:
        _require_source_and_link_access(
            authorize=authorize, actor_kind=actor_kind, actor_ref=actor_ref,
            source_ref=event.source_ref, linked_refs=(),
            purpose="social_context_membership_history",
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
            visible = []
            for row in rows:
                information_ref = _ref(row[3], "knowledge information reference")
                source_ref = _ref(row[8], "knowledge source reference")
                checks = (
                    ("read", information_ref, "npc_knowledge_projection:information"),
                    ("read", f"source:{source_ref}", "npc_knowledge_projection:source"),
                    ("read", f"event:{row[4]}", "npc_knowledge_projection:source"),
                )
                if row[5] is not None:
                    checks += (("read", f"person:{row[5]}", "npc_knowledge_projection:source_person"),)
                try:
                    permitted = all(
                        self._authorize(actor_kind, actor_ref, action, resource, purpose) is True
                        for action, resource, purpose in checks
                    )
                except Exception as exc:
                    raise SocialContextError("BP03 person knowledge could not be read") from exc
                if not permitted:
                    # Inaccessible source items are omitted without revealing
                    # their existence, count, information reference or source.
                    continue
                visible.append(PersonKnowledgeProjection(
                    knowledge_id=row[0], person_id=row[1],
                    knowledge_kind=row[2], information_ref=information_ref,
                    source_event_id=row[4], source_person_id=row[5],
                    acquired_tick=row[6], confidence=float(row[7]),
                    source_ref=source_ref,
                ))
            return tuple(visible)
        except SocialContextError:
            raise
        except Exception as exc:
            raise SocialContextError("BP03 person knowledge could not be read") from exc



def create_bp03_npc_source_authorizer(connect, authorize, resolve_person_id, *,
                                      director_actor_ref: str):
    """Build the BP19 NPC source gate from BP03's canonical per-person knowledge.

    The resolver is a trusted identity mapping supplied by the NPC Director
    composition. This adapter deliberately does not guess a person ID from an
    NPC reference or trust the responder's self-declared known-source list.
    """
    if not callable(resolve_person_id):
        raise TypeError("a trusted NPC-to-BP03 person resolver is required")
    if not isinstance(director_actor_ref, str) or not director_actor_ref.startswith("npc-director:"):
        raise TypeError("a canonical NPC Director service actor is required")
    try:
        director_id = UUID(director_actor_ref[len("npc-director:"):])
    except (ValueError, TypeError, AttributeError) as exc:
        raise TypeError("a canonical NPC Director service principal UUID is required") from exc
    if str(director_id) != director_actor_ref[len("npc-director:"):]:
        raise TypeError("a canonical NPC Director service principal UUID is required")
    reader = PostgresBP03PersonKnowledgeReader(connect, authorize)

    def can_cite(npc_ref: str, source_ref: str, tick: int) -> bool:
        if not isinstance(npc_ref, str) or not npc_ref.startswith("npc:"):
            return False
        if not isinstance(source_ref, str) or not source_ref.strip() or len(source_ref) > 200:
            return False
        canonical_source = source_ref.strip()
        while canonical_source.casefold().startswith("source:"):
            canonical_source = canonical_source[len("source:"):].strip()
        folded = canonical_source.casefold()
        if folded.startswith(("bp14:", "hidden_truth", "hidden-truth")):
            return False
        try:
            person_id = resolve_person_id(npc_ref)
            if type(person_id) is not int or person_id < 1:
                return False
            knowledge = reader.read_for_person(
                person_id, actor_kind="npc_director", actor_ref=director_actor_ref,
                as_of_tick=tick,
            )
        except Exception:
            return False
        def is_hidden(value: str) -> bool:
            candidate = value.strip()
            while candidate.casefold().startswith("source:"):
                candidate = candidate[len("source:"):].strip()
            lowered = candidate.casefold()
            return lowered.startswith(("bp14:", "hidden_truth", "hidden-truth"))

        return any(
            not is_hidden(item.information_ref)
            and not is_hidden(item.source_ref)
            and canonical_source in {item.information_ref, item.source_ref}
            for item in knowledge
        )

    return can_cite



def bp36_social_context_restore_validator(connect, checkpoint_tick: int):
    """Build a read-only BP39 owner gate for BP36 relationships and households.

    The caller must bind connect to the isolated restore target. This validates
    append-only state chains, canonical-party links, household membership chains,
    source events and effective ticks; it never repairs or mutates restored data.
    """
    if not callable(connect):
        raise TypeError("connect must be a trusted isolated-restore connection factory")
    checkpoint_tick = _tick(checkpoint_tick)

    def validate(checkpoint_report: dict) -> dict:
        if not isinstance(checkpoint_report, dict):
            return {
                "status": "fail",
                "record_type": "bp36_social_context",
                "checkpoint_tick": checkpoint_tick,
                "reason": "invalid_bp39_checkpoint_report",
            }
        conn = connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        WITH relationship_issues AS (
                          SELECT 'future_relationship' AS issue
                          FROM sw_social.relationship_record WHERE created_tick>%s
                          UNION ALL
                          SELECT 'relationship_party_count'
                          FROM sw_social.relationship_record r
                          WHERE (SELECT count(*) FROM sw_social.relationship_party p
                                 WHERE p.relationship_id=r.relationship_id)<2
                          UNION ALL
                          SELECT 'relationship_root_count'
                          FROM sw_social.relationship_record r
                          WHERE (SELECT count(*) FROM sw_social.relationship_state_version v
                                 WHERE v.relationship_id=r.relationship_id
                                   AND v.supersedes_version_id IS NULL)<>1
                          UNION ALL
                          SELECT 'relationship_leaf_count'
                          FROM sw_social.relationship_record r
                          WHERE (SELECT count(*) FROM sw_social.relationship_state_version v
                                 WHERE v.relationship_id=r.relationship_id
                                   AND NOT EXISTS (
                                     SELECT 1 FROM sw_social.relationship_state_version n
                                     WHERE n.supersedes_version_id=v.version_id
                                   ))<>1
                          UNION ALL
                          SELECT 'relationship_version_chronology'
                          FROM sw_social.relationship_state_version v
                          WHERE v.effective_tick>%s
                             OR (v.supersedes_version_id IS NOT NULL AND NOT EXISTS (
                               SELECT 1 FROM sw_social.relationship_state_version p
                               WHERE p.version_id=v.supersedes_version_id
                                 AND p.relationship_id=v.relationship_id
                                 AND p.effective_tick<=v.effective_tick
                             ))
                          UNION ALL
                          SELECT 'relationship_version_event'
                          FROM sw_social.relationship_state_version v
                          WHERE NOT EXISTS (
                            SELECT 1 FROM sw_social.social_context_event e
                            WHERE e.aggregate_kind='relationship'
                              AND e.aggregate_id=v.relationship_id
                              AND e.source_ref=v.source_ref
                              AND e.effective_tick=v.effective_tick
                          )
                          UNION ALL
                          SELECT 'relationship_assertion_event'
                          FROM sw_social.relationship_record r
                          WHERE NOT EXISTS (
                            SELECT 1 FROM sw_social.social_context_event e
                            WHERE e.aggregate_kind='relationship'
                              AND e.aggregate_id=r.relationship_id
                              AND e.event_kind='RELATIONSHIP_ASSERTED'
                              AND e.source_ref=r.source_ref
                              AND e.effective_tick=r.created_tick
                          )
                        ),
                        membership_chain_issues AS (
                          SELECT 'membership_root_count' AS issue
                          FROM sw_social.household_membership
                          GROUP BY household_id,person_id
                          HAVING count(*) FILTER (WHERE supersedes_membership_id IS NULL)<>1
                          UNION ALL
                          SELECT 'membership_leaf_count'
                          FROM sw_social.household_membership m
                          GROUP BY household_id,person_id
                          HAVING count(*) FILTER (WHERE NOT EXISTS (
                            SELECT 1 FROM sw_social.household_membership n
                            WHERE n.supersedes_membership_id=m.membership_id
                          ))<>1
                        ),
                        household_issues AS (
                          SELECT 'future_household' AS issue
                          FROM sw_social.household_record WHERE created_tick>%s
                          UNION ALL
                          SELECT 'household_creation_event'
                          FROM sw_social.household_record h
                          WHERE NOT EXISTS (
                            SELECT 1 FROM sw_social.social_context_event e
                            WHERE e.aggregate_kind='household'
                              AND e.aggregate_id=h.household_id
                              AND e.event_kind='HOUSEHOLD_CREATED'
                              AND e.source_ref=h.source_ref
                              AND e.effective_tick=h.created_tick
                          )
                          UNION ALL
                          SELECT 'membership_tick'
                          FROM sw_social.household_membership m
                          WHERE m.start_tick>%s OR m.end_tick>%s
                          UNION ALL
                          SELECT 'membership_successor'
                          FROM sw_social.household_membership m
                          WHERE m.supersedes_membership_id IS NOT NULL
                            AND NOT EXISTS (
                              SELECT 1 FROM sw_social.household_membership p
                              WHERE p.membership_id=m.supersedes_membership_id
                                AND p.household_id=m.household_id
                                AND p.person_id=m.person_id
                                AND (
                                  (m.status='ENDED' AND p.status='ACTIVE'
                                   AND p.end_tick IS NULL
                                   AND p.start_tick=m.start_tick
                                   AND p.start_tick<=m.end_tick)
                                  OR
                                  (m.status='ACTIVE' AND p.status='ENDED'
                                   AND p.end_tick IS NOT NULL
                                   AND p.end_tick<=m.start_tick)
                                )
                            )
                          UNION ALL
                          SELECT 'membership_event'
                          FROM sw_social.household_membership m
                          WHERE NOT EXISTS (
                            SELECT 1 FROM sw_social.social_context_event e
                            WHERE e.aggregate_kind='membership'
                              AND e.aggregate_id=m.membership_id
                              AND e.source_ref=m.source_ref
                              AND e.effective_tick=CASE
                                WHEN m.status='ENDED' THEN m.end_tick ELSE m.start_tick END
                              AND e.event_kind=CASE
                                WHEN m.status='ENDED' THEN 'HOUSEHOLD_MEMBER_ENDED'
                                ELSE 'HOUSEHOLD_MEMBER_ADDED' END
                          )
                        ),
                        event_issues AS (
                          SELECT 'future_event' AS issue
                          FROM sw_social.social_context_event WHERE effective_tick>%s
                          UNION ALL
                          SELECT 'orphan_relationship_event'
                          FROM sw_social.social_context_event e
                          WHERE e.aggregate_kind='relationship'
                            AND NOT EXISTS (SELECT 1 FROM sw_social.relationship_record r
                                            WHERE r.relationship_id=e.aggregate_id)
                          UNION ALL
                          SELECT 'orphan_household_event'
                          FROM sw_social.social_context_event e
                          WHERE e.aggregate_kind='household'
                            AND NOT EXISTS (SELECT 1 FROM sw_social.household_record h
                                            WHERE h.household_id=e.aggregate_id)
                          UNION ALL
                          SELECT 'orphan_membership_event'
                          FROM sw_social.social_context_event e
                          WHERE e.aggregate_kind='membership'
                            AND NOT EXISTS (SELECT 1 FROM sw_social.household_membership m
                                            WHERE m.membership_id=e.aggregate_id)
                        ),
                        all_issues AS (
                          SELECT issue FROM relationship_issues
                          UNION ALL SELECT issue FROM membership_chain_issues
                          UNION ALL SELECT issue FROM household_issues
                          UNION ALL SELECT issue FROM event_issues
                        )
                        SELECT
                          (SELECT count(*) FROM sw_social.relationship_record),
                          (SELECT count(*) FROM sw_social.relationship_state_version),
                          (SELECT count(*) FROM sw_social.relationship_party),
                          (SELECT count(*) FROM sw_social.household_record),
                          (SELECT count(*) FROM sw_social.household_membership),
                          (SELECT count(*) FROM sw_social.social_context_event),
                          (SELECT count(*) FROM all_issues),
                          (SELECT COALESCE(jsonb_object_agg(issue,issue_count), '{}'::jsonb)
                           FROM (SELECT issue,count(*)::bigint AS issue_count
                                 FROM all_issues GROUP BY issue) issue_counts)
                        """,
                        (checkpoint_tick, checkpoint_tick, checkpoint_tick,
                         checkpoint_tick, checkpoint_tick, checkpoint_tick),
                    )
                    row = cur.fetchone()
            relationship_count, version_count, party_count, household_count, membership_count, event_count, invalid = map(int, row[:7])
            issue_counts = row[7] or {}
            return {
                "status": "pass" if invalid == 0 else "fail",
                "record_type": "bp36_social_context",
                "checkpoint_tick": checkpoint_tick,
                "relationship_count": relationship_count,
                "relationship_state_version_count": version_count,
                "relationship_party_count": party_count,
                "household_count": household_count,
                "household_membership_count": membership_count,
                "event_count": event_count,
                "invalid_record_count": invalid,
                "invalid_issue_counts": issue_counts,
                "source": "sw_social",
            }
        except Exception as exc:
            return {
                "status": "fail",
                "record_type": "bp36_social_context",
                "checkpoint_tick": checkpoint_tick,
                "reason": "bp36_social_context_restore_validation_failed",
                "detail": type(exc).__name__,
            }
        finally:
            conn.close()

    return validate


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



def bp36_social_context_restore_gate(connect):
    """Build a BP39 domain-owner callback for BP36 checkpoint restoration.

    The callback resolves the immutable checkpoint tick from the BP39 manifest,
    then runs the BP36 owner validator against that exact tick. Pass the returned
    callback to PostgresRecoveryStore.validate_checkpoint_with_domains().
    """
    if not callable(connect):
        raise TypeError("connect must be a trusted PostgreSQL connection factory")

    def validate(report):
        from uuid import UUID

        checkpoint_id = report.get("checkpoint_id") if isinstance(report, dict) else None
        try:
            checkpoint_uuid = UUID(str(checkpoint_id))
            conn = connect()
            try:
                with conn:
                    with conn.cursor() as cur:
                        cur.execute(
                            "SELECT world_tick FROM sw_runtime.checkpoint_manifest WHERE checkpoint_id=%s",
                            (checkpoint_uuid,),
                        )
                        row = cur.fetchone()
                if not row or type(row[0]) is not int or row[0] < 0:
                    raise ValueError("BP39 checkpoint tick is missing or invalid")
            finally:
                conn.close()
            return bp36_social_context_restore_validator(connect, row[0])(report)
        except Exception as exc:
            return {
                "status": "fail",
                "record_type": "bp36_social_context",
                "reason": "checkpoint_owner_validation_failed",
                "detail": type(exc).__name__,
            }

    return validate
