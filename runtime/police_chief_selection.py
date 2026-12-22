"""Deterministic NPC selection for the Saltwater Chief of Police.

This module is a pure decision function. It does not read or write PostgreSQL,
appoint a person, or change service/rank history. Callers supply a consistent
snapshot from authoritative BP06/BP07 records and recorded interview assessments.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Mapping, Sequence


INTERVIEW_METRICS = (
    "leadership_and_command",
    "operational_performance",
    "integrity_and_professional_conduct",
    "decision_making",
    "staff_development_and_welfare",
    "strategic_and_administrative_performance",
)
SERVICE_YEAR_FALLBACK = (35, 34, 33, 32, 31, 30)
MIN_CHIEF_CANDIDATE_RANK = 6
MAX_CHIEF_CANDIDATE_RANK = 8
MAX_INTERVIEW_CANDIDATES = 3


class ChiefSelectionError(ValueError):
    """The supplied serving-officer snapshot cannot support a Chief selection."""


@dataclass(frozen=True, slots=True)
class ChiefCandidate:
    personnel_id: str
    service_number: str
    service_year: int
    rank_order: int
    interview_metrics: Mapping[str, float] | None = None
    serving: bool = True


@dataclass(frozen=True, slots=True)
class ChiefSelection:
    selected_personnel_id: str
    selected_service_number: str
    selected_service_year: int
    selection_route: str
    cohort_year: int | None
    shortlist_personnel_ids: tuple[str, ...]
    interview_scores: tuple[tuple[str, float], ...]


def _validate_metrics(candidate: ChiefCandidate, field_name: str) -> Mapping[str, float]:
    metrics = getattr(candidate, field_name)
    missing = set(INTERVIEW_METRICS) - set(metrics)
    extra = set(metrics) - set(INTERVIEW_METRICS)
    if missing or extra:
        raise ChiefSelectionError(
            f"{candidate.personnel_id}: {field_name} must contain exactly "
            f"{', '.join(INTERVIEW_METRICS)}"
        )
    for name in INTERVIEW_METRICS:
        value = metrics[name]
        if isinstance(value, bool) or not isinstance(value, (int, float)) or not 0 <= value <= 100:
            raise ChiefSelectionError(
                f"{candidate.personnel_id}: {field_name}.{name} must be between 0 and 100"
            )
    return metrics


def _mean(metrics: Mapping[str, float]) -> float:
    # All six dimensions have equal weight; no hidden or discretionary weighting.
    return sum(float(metrics[name]) for name in INTERVIEW_METRICS) / len(INTERVIEW_METRICS)


def select_chief(candidates: Sequence[ChiefCandidate]) -> ChiefSelection:
    """Select the NPC Chief using the ordered service-year cohort rules.

    Only serving substantive ranks 6–8 are eligible; rank 9 is the incumbent
    rank and orders 1–5 are below the approved Chief threshold. The first
    non-empty service-year cohort in 35, 34, 33, 32, 31, 30 is used. The three
    highest substantive-ranked eligible officers in that cohort are shortlisted.
    Interview profiles determine the winner; substantive rank and stable identity
    resolve ties. If all six cohorts are empty, the highest-ranked eligible officer
    is selected.
    """
    if not candidates:
        raise ChiefSelectionError("no serving officers were supplied")

    seen: set[str] = set()
    serving: list[ChiefCandidate] = []
    for candidate in candidates:
        if not candidate.personnel_id or candidate.personnel_id in seen:
            raise ChiefSelectionError("personnel IDs must be non-empty and unique")
        seen.add(candidate.personnel_id)
        if not 1 <= candidate.service_year <= 35:
            raise ChiefSelectionError(
                f"{candidate.personnel_id}: service_year must be between 1 and 35"
            )
        if not 1 <= candidate.rank_order <= 9:
            raise ChiefSelectionError(
                f"{candidate.personnel_id}: rank_order must be between 1 and 9"
            )
        if candidate.serving:
            serving.append(candidate)

    eligible_ranks = [
        person for person in serving
        if MIN_CHIEF_CANDIDATE_RANK <= person.rank_order <= MAX_CHIEF_CANDIDATE_RANK
    ]
    if not eligible_ranks:
        raise ChiefSelectionError(
            "no serving officers meet Chief rank eligibility (orders 6 through 8)"
        )

    for cohort in SERVICE_YEAR_FALLBACK:
        eligible = [person for person in eligible_ranks if person.service_year == cohort]
        if not eligible:
            continue

        # Rank order alone determines shortlist eligibility. Performance scores
        # must never displace a higher substantive rank; stable identity resolves
        # ordering among officers holding the same rank.
        shortlist = sorted(
            eligible,
            key=lambda person: (-person.rank_order, person.personnel_id),
        )[:MAX_INTERVIEW_CANDIDATES]

        # Interview results are required only for shortlisted officers.
        for person in shortlist:
            if person.interview_metrics is None:
                raise ChiefSelectionError(
                    f"{person.personnel_id}: shortlisted candidate has no interview assessment"
                )
            _validate_metrics(person, "interview_metrics")

        interviewed = sorted(
            shortlist,
            key=lambda person: (
                -_mean(person.interview_metrics),
                -person.rank_order,
                person.personnel_id,
            ),
        )
        winner = interviewed[0]
        return ChiefSelection(
            selected_personnel_id=winner.personnel_id,
            selected_service_number=winner.service_number,
            selected_service_year=winner.service_year,
            selection_route="service_year_interview",
            cohort_year=cohort,
            shortlist_personnel_ids=tuple(person.personnel_id for person in shortlist),
            interview_scores=tuple(
                (person.personnel_id, _mean(person.interview_metrics))
                for person in interviewed
            ),
        )

    # Final fallback: no serving officer has reached the 30th service year.
    # Highest substantive rank wins; stable identity resolves an exact rank tie.
    fallback = sorted(
        eligible_ranks,
        key=lambda person: (
            -person.rank_order,
            person.personnel_id,
        ),
    )[0]
    return ChiefSelection(
        selected_personnel_id=fallback.personnel_id,
        selected_service_number=fallback.service_number,
        selected_service_year=fallback.service_year,
        selection_route="highest_rank_below_30_years",
        cohort_year=None,
        shortlist_personnel_ids=(fallback.personnel_id,),
        interview_scores=(),
    )
