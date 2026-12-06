"""Deterministic, knowledge-bounded NPC patrol task selection for BP10."""
from __future__ import annotations

from dataclasses import dataclass
from typing import Iterable


class NPCPatrolDecisionError(ValueError):
    """Candidate patrol inputs are incomplete or contradictory."""


@dataclass(frozen=True, slots=True)
class PatrolOpportunity:
    beat_ref: str
    priority: int
    coverage_deficit: float
    known_demand: float
    estimated_workload: float
    required_capabilities: frozenset[str] = frozenset()
    route_feasible: bool = True
    active_commitment: bool = False
    coverage_source_ref: str | None = None
    demand_source_ref: str | None = None


@dataclass(frozen=True, slots=True)
class NPCPatrolDecision:
    action: str
    beat_ref: str | None
    reason: str
    score: float | None


class NPCPatrolDecisionEngine:
    """Select only opportunities supported by current NPC knowledge/state.

    This is a decision proposal, not an execution authority. The caller must
    still use BP08/BP09/BP37 and the BP10 command writer before acting.
    """

    def decide(
        self,
        opportunities: Iterable[PatrolOpportunity],
        *,
        officer_present: bool,
        officer_qualified: bool,
        unit_available: bool,
        resources_ready: bool,
        known_information_refs: Iterable[str],
        available_capabilities: Iterable[str] = (),
        workload_limit: float = 1.0,
    ) -> NPCPatrolDecision:
        if any(type(v) is not bool for v in
               (officer_present, officer_qualified, unit_available, resources_ready)):
            raise NPCPatrolDecisionError("eligibility inputs must be boolean")
        if workload_limit <= 0:
            raise NPCPatrolDecisionError("workload_limit must be positive")
        if not officer_present or not officer_qualified or not unit_available or not resources_ready:
            return NPCPatrolDecision("remain_available", None,
                                     "attendance, qualification, unit availability or resource readiness gate failed", None)
        known = frozenset(known_information_refs)
        capabilities = frozenset(available_capabilities)
        candidates = []
        seen = set()
        for item in opportunities:
            if not isinstance(item, PatrolOpportunity):
                raise NPCPatrolDecisionError("opportunities must contain PatrolOpportunity records")
            if not item.beat_ref or item.beat_ref in seen:
                raise NPCPatrolDecisionError("beat references must be non-empty and unique")
            seen.add(item.beat_ref)
            values = (item.coverage_deficit, item.known_demand, item.estimated_workload)
            if any(not isinstance(v, (int, float)) or v < 0 for v in values):
                raise NPCPatrolDecisionError("opportunity measures must be non-negative")
            if type(item.priority) is not int or item.priority < 1:
                raise NPCPatrolDecisionError("priority must be a positive integer")
            if not item.route_feasible or item.active_commitment:
                continue
            if not item.required_capabilities.issubset(capabilities):
                continue
            # Unknown demand is never invented: only explicitly supplied
            # known_demand contributes to the decision.
            if item.estimated_workload >= workload_limit:
                continue
            coverage = item.coverage_deficit if item.coverage_source_ref in known else 0.0
            demand = item.known_demand if item.demand_source_ref in known else 0.0
            score = (item.priority * 10.0) + (coverage * 5.0) + (demand * 2.0) - (item.estimated_workload * 8.0)
            candidates.append((score, item.beat_ref))
        if not candidates:
            return NPCPatrolDecision("remain_available", None,
                                     "no feasible, uncommitted patrol opportunity is supported by current knowledge", None)
        score, beat_ref = sorted(candidates, key=lambda x: (-x[0], x[1]))[0]
        return NPCPatrolDecision("propose_patrol", beat_ref,
                                 "highest-scoring feasible opportunity within current authority and workload", score)
