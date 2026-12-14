"""BP07 Board of Promotions decision controls.

The NPC Director records an NPC institution's process. This module deliberately
uses reasoned human/NPC judgement, not scores, weights, quotas or automatic ranking.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Mapping, Sequence


class PromotionBoardError(ValueError):
    pass


@dataclass(frozen=True, slots=True)
class BoardMember:
    member_ref: str
    substantive_rank_order: int
    police_chief_rank_order: int
    appointment_start_tick: int
    appointment_end_tick: int
    renewal_count: int
    unit_ref: str
    expertise: tuple[str, ...]
    serving: bool = True
    substantive: bool = True


@dataclass(frozen=True, slots=True)
class BoardConflict:
    member_ref: str
    conflict_types: tuple[str, ...]
    declared_tick: int
    restricted_material_access_tick: int


@dataclass(frozen=True, slots=True)
class CandidateEvidence:
    evidence_ref: str
    source_owner: str
    verified: bool
    final: bool
    relevant: bool
    permitted_for_promotion: bool
    protected_or_irrelevant_personal_data: bool = False


@dataclass(frozen=True, slots=True)
class PromotionCandidate:
    candidate_ref: str
    mandatory_gates_met: bool
    notice_tick: int
    representation_deadline_tick: int
    response_status: str
    representation_refs: tuple[str, ...]
    factual_correction_refs: tuple[str, ...]
    accessibility_arrangement_ref: str | None
    evidence: tuple[CandidateEvidence, ...]


@dataclass(frozen=True, slots=True)
class PublishedCriterion:
    criterion_code: str
    policy_version_ref: str
    published_tick: int
    description: str


@dataclass(frozen=True, slots=True)
class CandidateBoardDecision:
    candidate_ref: str
    decision: str
    reasons_by_criterion: Mapping[str, str]
    evidence_refs: tuple[str, ...]



def promotion_board_record_for_candidate(
    proceeding: PromotionBoardProceeding,
    *,
    candidate_ref: str,
    candidate_personnel_id: str,
    eligibility_snapshot_id: str,
) -> Mapping[str, object]:
    """Create the one-candidate confidential ledger payload for an eligibility snapshot."""
    if not candidate_personnel_id.strip() or not eligibility_snapshot_id.strip():
        raise PromotionBoardError("candidate personnel and eligibility snapshot references are required")
    record = dict(proceeding.record_content)
    decisions = [d for d in record["candidate_decisions"] if d["candidate_ref"] == candidate_ref]
    fairness = [f for f in record["candidate_fairness_records"] if f["candidate_ref"] == candidate_ref]
    votes = [v for v in record["votes"] if v["candidate_ref"] == candidate_ref]
    if len(decisions) != 1 or len(fairness) != 1:
        raise PromotionBoardError("candidate must have one Board decision and one fairness record")
    record["candidate_ref"] = candidate_ref
    record["candidate_personnel_id"] = candidate_personnel_id
    record["eligibility_snapshot_id"] = eligibility_snapshot_id
    fairness[0] = {**fairness[0], "personnel_id": candidate_personnel_id}
    record["candidate_decisions"] = decisions
    record["candidate_fairness_records"] = fairness
    record["votes"] = votes
    return record


@dataclass(frozen=True, slots=True)
class PromotionBoardProceeding:
    board_ref: str
    meeting_ref: str
    policy_version_ref: str
    chair_ref: str
    voting_members: tuple[str, ...]
    secretary_ref: str
    adviser_refs: tuple[str, ...]
    attendance_refs: tuple[str, ...]
    recused_refs: tuple[str, ...]
    quorum: int
    decisions: tuple[CandidateBoardDecision, ...]
    comparative: bool
    outcome: str
    record_content: Mapping[str, object]


def record_promotion_board_proceeding(
    *,
    board_ref: str,
    meeting_ref: str,
    candidate_pool: Sequence[PromotionCandidate],
    voting_members: Sequence[BoardMember],
    chair_ref: str,
    secretary_ref: str,
    adviser_refs: Sequence[str],
    attendance_refs: Sequence[str],
    conflicts: Sequence[BoardConflict],
    votes: Mapping[str, Mapping[str, str]],
    criteria: Sequence[PublishedCriterion],
    assessment_start_tick: int,
    meeting_tick: int,
    decisions: Sequence[CandidateBoardDecision],
    actor_ref: str,
) -> PromotionBoardProceeding:
    """Validate and produce the canonical JSON-ready record for the BP42 panel ledger."""
    def req(value: str, field: str) -> str:
        if not isinstance(value, str) or not value.strip():
            raise PromotionBoardError(f"{field} is required")
        return value.strip()

    board = req(board_ref, "board_ref")
    meeting = req(meeting_ref, "meeting_ref")
    secretary = req(secretary_ref, "secretary_ref")
    actor = req(actor_ref, "actor_ref")
    if not actor.startswith("npc-director:"):
        raise PermissionError("NPC Board proceedings must be recorded by the NPC Director")
    if type(assessment_start_tick) is not int or type(meeting_tick) is not int or assessment_start_tick < 0 or meeting_tick < assessment_start_tick:
        raise PromotionBoardError("meeting must occur at or after the assessment start tick")

    members = tuple(voting_members)
    member_refs = tuple(req(m.member_ref, "Board member") for m in members)
    if any(not ref.startswith("npc:") for ref in member_refs):
        raise PromotionBoardError("all Board members must be NPCs")
    if len(members) != 5 or len(set(member_refs)) != 5:
        raise PromotionBoardError("the Board must have exactly five distinct voting members")
    if chair_ref not in member_refs:
        raise PromotionBoardError("the chair must be one of the five appointed voting members")
    if secretary in member_refs or secretary in adviser_refs:
        raise PromotionBoardError("the non-voting secretary must be separate from voting members and advisers")
    if len(set(adviser_refs)) != len(tuple(adviser_refs)) or set(adviser_refs) & (set(member_refs) | {secretary}):
        raise PromotionBoardError("specialist advisers must be distinct non-voting participants")
    if not candidate_pool:
        raise PromotionBoardError("a promotion exercise must identify its candidate pool")
    candidate_refs = tuple(req(c.candidate_ref, "candidate_ref") for c in candidate_pool)
    if len(set(candidate_refs)) != len(candidate_refs):
        raise PromotionBoardError("candidate pool contains duplicate NPCs")
    if not criteria or len({c.criterion_code for c in criteria}) != len(criteria):
        raise PromotionBoardError("published promotion criteria must be non-empty and unique")
    versions = {req(c.policy_version_ref, "criterion policy version") for c in criteria}
    if len(versions) != 1:
        raise PromotionBoardError("one promotion exercise must use one locked policy version")
    policy_version = next(iter(versions))
    if any(c.published_tick >= assessment_start_tick for c in criteria):
        raise PromotionBoardError("promotion criteria must be published before assessment begins")
    if any(not c.description.strip() for c in criteria):
        raise PromotionBoardError("each published criterion needs a description")

    unit_counts: dict[str, int] = {}
    expertise_seen: set[str] = set()
    for m in members:
        if not m.serving or not m.substantive:
            raise PromotionBoardError("all Board members must be serving officers holding substantive rank")
        if m.appointment_start_tick < 0 or m.appointment_end_tick <= m.appointment_start_tick:
            raise PromotionBoardError("Board appointments need a valid fixed term")
        if m.appointment_start_tick > meeting_tick or meeting_tick >= m.appointment_end_tick:
            raise PromotionBoardError("Board member appointment is not active at the meeting tick")
        if m.appointment_end_tick - m.appointment_start_tick > 1095:
            raise PromotionBoardError("a Board appointment term cannot exceed three in-game years")
        if m.renewal_count not in (0, 1):
            raise PromotionBoardError("a Board member may renew one consecutive term only")
        if m.member_ref == chair_ref and m.substantive_rank_order != m.police_chief_rank_order - 1:
            raise PromotionBoardError("the chair must hold substantive rank immediately below Police Chief")
        unit = req(m.unit_ref, "Board member unit")
        unit_counts[unit] = unit_counts.get(unit, 0) + 1
        expertise_seen.update(m.expertise)
    if max(unit_counts.values()) > 2:
        raise PromotionBoardError("the Board must not be dominated by one unit or command")
    if not {"command", "operational", "professional"}.issubset(expertise_seen):
        raise PromotionBoardError("Board appointments must provide command, operational and professional expertise")

    attendance = set(attendance_refs)
    if not attendance.issubset(set(member_refs)):
        raise PromotionBoardError("only appointed voting members may be counted as voting attendance")
    conflict_by_member: dict[str, BoardConflict] = {}
    for conflict in conflicts:
        if conflict.member_ref not in member_refs or conflict.member_ref in conflict_by_member:
            raise PromotionBoardError("conflict declaration must identify one appointed Board member")
        if not conflict.conflict_types:
            raise PromotionBoardError("a conflict declaration must state at least one conflict")
        if conflict.declared_tick < 0 or conflict.declared_tick > conflict.restricted_material_access_tick:
            raise PromotionBoardError("conflicts must be declared before restricted candidate material is accessed")
        conflict_by_member[conflict.member_ref] = conflict
    recused = set(conflict_by_member)
    if chair_ref in recused:
        raise PromotionBoardError("a conflicted chair cannot chair or vote; reconstitute with an eligible chair")
    eligible_attendees = attendance - recused
    if chair_ref not in eligible_attendees or len(eligible_attendees) < 3:
        raise PromotionBoardError("quorum requires three unconflicted voting members including the eligible chair")

    decision_by_candidate = {d.candidate_ref: d for d in decisions}
    if set(decision_by_candidate) != set(candidate_refs) or len(decision_by_candidate) != len(decisions):
        raise PromotionBoardError("every candidate requires exactly one explicit Board outcome")
    criterion_codes = {c.criterion_code for c in criteria}
    comparative = sum(1 for c in candidate_pool if c.mandatory_gates_met) > 1
    canonical_decisions: list[CandidateBoardDecision] = []
    for candidate in candidate_pool:
        if candidate.notice_tick < 0 or candidate.notice_tick > assessment_start_tick:
            raise PromotionBoardError("each candidate must receive criteria notice before assessment")
        if candidate.representation_deadline_tick < assessment_start_tick:
            raise PromotionBoardError("each candidate must receive a reasonable representation window")
        if candidate.response_status not in {"submitted", "declined", "no_response"}:
            raise PromotionBoardError("candidate response status must be explicit; silence is not consent")
        if candidate.response_status == "submitted" and not candidate.representation_refs:
            raise PromotionBoardError("a submitted representation must carry a source reference")
        for item in candidate.evidence:
            if (not item.verified or not item.final or not item.relevant
                    or not item.permitted_for_promotion
                    or item.protected_or_irrelevant_personal_data):
                raise PromotionBoardError("promotion evidence must be verified, final, relevant and lawfully usable")
        decision = decision_by_candidate[candidate.candidate_ref]
        if not candidate.mandatory_gates_met:
            if decision.decision != "ineligible":
                raise PromotionBoardError("mandatory eligibility gates must be decided before comparative merit")
            if votes.get(candidate.candidate_ref):
                raise PromotionBoardError("an ineligible candidate must not enter comparative Board voting")
        else:
            if decision.decision not in {"approved", "not_approved", "deferred"}:
                raise PromotionBoardError("eligible candidates require an explicit approved, not-approved or deferred decision")
            if set(decision.reasons_by_criterion) != criterion_codes:
                raise PromotionBoardError("each eligible candidate requires reasons against every pre-published criterion")
            if not all(isinstance(v, str) and v.strip() for v in decision.reasons_by_criterion.values()):
                raise PromotionBoardError("comparative reasons must be substantive and non-empty")
            evidence_refs = {e.evidence_ref for e in candidate.evidence}
            if not set(decision.evidence_refs).issubset(evidence_refs):
                raise PromotionBoardError("Board reasons may cite only the candidate's supplied evidence")
            if not decision.evidence_refs:
                raise PromotionBoardError("each eligible candidate decision must cite relevant evidence")
            candidate_votes = votes.get(candidate.candidate_ref, {})
            if set(candidate_votes) != eligible_attendees:
                raise PromotionBoardError("each unconflicted attendee must cast or record one abstention per candidate")
            if any(v not in {"approve", "not_approve", "abstain"} for v in candidate_votes.values()):
                raise PromotionBoardError("votes must be approve, not_approve or abstain; no proxy/casting vote")
            yes = sum(v == "approve" for v in candidate_votes.values())
            no = sum(v == "not_approve" for v in candidate_votes.values())
            expected = "deferred" if yes == no else ("approved" if yes > no else "not_approved")
            if decision.decision != expected:
                raise PromotionBoardError("outcome must follow the simple majority; a tie is deferred with no casting vote")
        canonical_decisions.append(decision)

    outcome = "deferred" if any(d.decision == "deferred" for d in canonical_decisions) else "recorded"
    record = {
        "record_type": "board_proceeding",
        "board_ref": board,
        "meeting_ref": meeting,
        "policy_version_ref": policy_version,
        "assessment_start_tick": assessment_start_tick,
        "meeting_tick": meeting_tick,
        "chair_ref": chair_ref,
        "voting_members": list(member_refs),
        "member_appointments": [
            {"member_ref": m.member_ref,
             "substantive_rank_order": m.substantive_rank_order,
             "police_chief_rank_order": m.police_chief_rank_order,
             "appointment_start_tick": m.appointment_start_tick,
             "appointment_end_tick": m.appointment_end_tick,
             "renewal_count": m.renewal_count,
             "unit_ref": m.unit_ref,
             "expertise": list(m.expertise),
             "serving": m.serving,
             "substantive": m.substantive}
            for m in members
        ],
        "secretary_ref": secretary,
        "adviser_refs": list(adviser_refs),
        "attendance_refs": sorted(attendance),
        "conflicts": [
            {"member_ref": c.member_ref, "conflict_types": list(c.conflict_types),
             "declared_tick": c.declared_tick,
             "restricted_material_access_tick": c.restricted_material_access_tick}
            for c in conflicts
        ],
        "recused_refs": sorted(recused),
        "quorum": len(eligible_attendees),
        "criteria": [
            {"criterion_code": c.criterion_code, "policy_version_ref": c.policy_version_ref,
             "published_tick": c.published_tick, "description": c.description}
            for c in criteria
        ],
        "comparative": comparative,
        "candidate_decisions": [
            {"candidate_ref": d.candidate_ref, "decision": d.decision,
             "reasons_by_criterion": dict(d.reasons_by_criterion),
             "evidence_refs": list(d.evidence_refs)}
            for d in canonical_decisions
        ],
        "candidate_fairness_records": [
            {"candidate_ref": candidate.candidate_ref,
             "mandatory_gates_met": candidate.mandatory_gates_met,
             "notice_tick": candidate.notice_tick,
             "representation_deadline_tick": candidate.representation_deadline_tick,
             "response_status": candidate.response_status,
             "representation_refs": list(candidate.representation_refs),
             "factual_correction_refs": list(candidate.factual_correction_refs),
             "accessibility_arrangement_ref": candidate.accessibility_arrangement_ref,
             "evidence": [
                 {"evidence_ref": e.evidence_ref, "source_owner": e.source_owner,
                  "verified": e.verified, "final": e.final, "relevant": e.relevant,
                  "permitted_for_promotion": e.permitted_for_promotion,
                  "protected_or_irrelevant_personal_data": e.protected_or_irrelevant_personal_data}
                 for e in candidate.evidence
             ]}
            for candidate in candidate_pool
        ],
        "votes": [
            {"candidate_ref": candidate_ref, "member_votes": dict(candidate_votes)}
            for candidate_ref, candidate_votes in votes.items()
        ],
        "npc_response_silence_is_consent": False,
        "automatic_scoring": False,
        "automatic_quota": False,
        "chair_casting_vote": False,
    }
    return PromotionBoardProceeding(
        board, meeting, policy_version, chair_ref, member_refs, secretary,
        tuple(adviser_refs), tuple(sorted(attendance)), tuple(sorted(recused)),
        len(eligible_attendees), tuple(canonical_decisions), comparative, outcome, record,
    )
