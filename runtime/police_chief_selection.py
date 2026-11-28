"""Deterministic NPC selection for the Saltwater Chief of Police.

This module is a pure decision function. It does not read or write PostgreSQL,
appoint a person, or change service/rank history. Callers supply a consistent
snapshot from the authoritative BP06/BP07 records and recorded performance data.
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
MAX_INTERVIEW_CANDIDATES = 3


class ChiefSelectionError(ValueError):
    """The supplied serving-officer snapshot cannot support a Chief selection."""


@dataclass(frozen=True, slots=True)
class ChiefCandidate:
    personnel_id: str
    service_number: str
    service_year: int
    rank_order: int
    overall_performance: float
    performance_metrics: Mapping[str, float]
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

    The first non-empty cohort in 35, 34, 33, 32, 31, 30 is used. The three
    strongest officers in that cohort are shortlisted by their recorded
    six-dimension performance profile. Their interview profiles determine the
    winner. If all six cohorts are empty, the highest-ranked serving officer
    is selected, with overall performance as the tie-breaker.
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
        if isinstance(candidate.overall_performance, bool) or not (
            isinstance(candidate.overall_performance, (int, float))
            and 0 <= candidate.overall_performance <= 100
        ):
            raise ChiefSelectionError(
                f"{candidate.personnel_id}: overall_performance must be between 0 and 100"
            )
        if candidate.serving:
            _validate_metrics(candidate, "performance_metrics")
            serving.append(candidate)

    if not serving:
        raise ChiefSelectionError("no serving officers were supplied")

    for cohort in SERVICE_YEAR_FALLBACK:
        eligible = [person for person in serving if person.service_year == cohort]
        if not eligible:
            continue

        # Stable final key avoids order-dependent outcomes for exact ties.
        shortlist = sorted(
            eligible,
            key=lambda person: (
                -_mean(person.performance_metrics),
                -float(person.overall_performance),
                -person.rank_order,
                person.personnel_id,
            ),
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
                -float(person.overall_performance),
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
    # Highest substantive rank wins; recorded overall performance resolves ties.
    fallback = sorted(
        serving,
        key=lambda person: (
            -person.rank_order,
            -float(person.overall_performance),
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
