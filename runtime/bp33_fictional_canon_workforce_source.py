"""Deterministic fictional-canon civilian workforce participation cohort.

Selects a bounded subset of existing living civilian IDs supplied by BP03.
Police personnel and the player are excluded. The source assigns no age,
demographic, household, relationship, or employment facts and writes no rows.
"""
from __future__ import annotations

from dataclasses import dataclass
from hashlib import sha256
from typing import Iterable


SOURCE_DATASET_ID = "SW-CIVILIAN-FICTIONAL-CANON-WORKFORCE-V1"
SOURCE_VERSION = 1
SOURCE_SEED = "saltwater-civilian-workforce-cohort-2026-12-30-v1"
APPROVED_WORKFORCE_POLICY_REF = (
    "CHAT-AUTHORIZATION-2026-12-30-FICTIONAL-CANON-PROFILES"
)
MAX_INITIAL_WORKER_COHORT_SIZE = 4500


@dataclass(frozen=True, slots=True)
class EligibleWorkerCohort:
    person_ids: tuple[int, ...]
    eligibility_source_ref: str
    policy_approval_ref: str
    input_civilian_count: int
    excluded_police_count: int
    excluded_player: bool


def _rank(person_id: int) -> bytes:
    return sha256(
        f"{SOURCE_SEED}|{SOURCE_VERSION}|{person_id}".encode("utf-8")
    ).digest()


def _canonical_ids(values: Iterable[int], label: str) -> tuple[int, ...]:
    if values is None:
        raise TypeError(f"{label} IDs are required")
    supplied = list(values)
    if any(type(value) is not int or value <= 0 for value in supplied):
        raise ValueError(f"{label} IDs must be positive canonical integers")
    if len(supplied) != len(set(supplied)):
        raise ValueError(f"duplicate {label} IDs are not allowed")
    return tuple(sorted(supplied))


def build_eligible_worker_cohort(
    living_civilian_person_ids: Iterable[int],
    *,
    police_person_ids: Iterable[int],
    player_person_id: int,
    policy_approval_ref: str = APPROVED_WORKFORCE_POLICY_REF,
    max_workers: int = MAX_INITIAL_WORKER_COHORT_SIZE,
) -> EligibleWorkerCohort:
    """Select a reproducible, bounded fictional labour-force participation cohort.

    The default initial cohort is capped at 4,500 existing civilian residents
    (half of the 9,000-person opening civilian cohort). This is a workforce
    participation policy only; it does not imply or generate age or other
    demographic attributes. The caller remains responsible for supplying
    authoritative living-civilian and police ID sets from their owning domains.
    """
    if policy_approval_ref != APPROVED_WORKFORCE_POLICY_REF:
        raise PermissionError("worker cohort selection requires the approved fictional-canon policy")
    if type(player_person_id) is not int or player_person_id <= 0:
        raise ValueError("the authoritative player person ID is required")
    if type(max_workers) is not int or not 1 <= max_workers <= MAX_INITIAL_WORKER_COHORT_SIZE:
        raise ValueError(
            f"max_workers must be between 1 and {MAX_INITIAL_WORKER_COHORT_SIZE}"
        )

    civilians = _canonical_ids(living_civilian_person_ids, "living civilian")
    police = _canonical_ids(police_person_ids, "police")
    police_set = set(police)
    candidates = [
        person_id for person_id in civilians
        if person_id != player_person_id and person_id not in police_set
    ]
    ranked = sorted(
        candidates,
        key=lambda person_id: (_rank(person_id), person_id),
    )
    selected = tuple(sorted(ranked[:max_workers]))
    source_digest = sha256(
        (
            f"{SOURCE_DATASET_ID}|v{SOURCE_VERSION}|{policy_approval_ref}|"
            f"cap:{max_workers}|civilian:{','.join(map(str, civilians))}|"
            f"police:{','.join(map(str, police))}|player:{player_person_id}"
        ).encode("utf-8")
    ).hexdigest()[:20]
    return EligibleWorkerCohort(
        person_ids=selected,
        eligibility_source_ref=f"{SOURCE_DATASET_ID}:v{SOURCE_VERSION}:{source_digest}",
        policy_approval_ref=policy_approval_ref,
        input_civilian_count=len(civilians),
        excluded_police_count=sum(person_id in police_set for person_id in civilians),
        excluded_player=player_person_id in civilians,
    )
