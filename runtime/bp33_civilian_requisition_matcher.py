"""Deterministic BP33 vacancy-to-existing-BP03-person candidate matching.

Candidate and requisition providers are injected read-only adapters. BP03 remains
the identity source and BP33's verified civilian evidence register is the
qualification authority. Candidate person_ref values are canonical decimal BP03 person_id strings.
"""
from __future__ import annotations

from typing import Any, Callable, Iterable, Mapping

from runtime.bp33_civilian_employment import LEVEL_MIN_YEARS


class BP33RequisitionMatchingError(RuntimeError):
    pass


class BP33CivilianRequisitionMatcher:
    def __init__(
        self,
        *,
        next_open_requisition: Callable[..., Mapping[str, Any] | None],
        candidates_for: Callable[..., Iterable[Mapping[str, Any]]],
        verify_qualifications: Callable[[int, str, tuple[str, ...]], bool],
    ) -> None:
        if not callable(next_open_requisition) or not callable(candidates_for) or not callable(verify_qualifications):
            raise TypeError("requisition, candidate and qualification providers are required")
        self._next_requisition = next_open_requisition
        self._candidates_for = candidates_for
        self._verify = verify_qualifications

    def next_assignment(self, *, world_tick: int) -> Mapping[str, Any] | None:
        if type(world_tick) is not int or world_tick < 0:
            raise BP33RequisitionMatchingError("world_tick must be a non-negative integer")
        try:
            req = self._next_requisition(world_tick=world_tick)
        except Exception as exc:
            raise BP33RequisitionMatchingError("open requisition provider unavailable") from exc
        if req is None:
            return None
        if not isinstance(req, Mapping) or req.get("requisition_status") != "open":
            raise BP33RequisitionMatchingError("provider must return one open canonical requisition")

        required = ("requisition_id", "employer_ref", "role_title", "occupation_id",
                    "specialisation", "career_level", "schedule_template_id")
        if any(not isinstance(req.get(key), str) or not req[key].strip() for key in required):
            raise BP33RequisitionMatchingError("requisition is missing required canonical fields")
        if type(req.get("weekly_hours")) not in (int, float) or not 0 < req["weekly_hours"] <= 80:
            raise BP33RequisitionMatchingError("requisition weekly_hours is invalid")
        required_skills = self._string_tuple(req.get("skill_ids", ()), "requisition skill_ids")
        required_quals = self._string_tuple(req.get("qualification_refs", ()), "requisition qualification_refs")
        min_years = LEVEL_MIN_YEARS.get(req["career_level"])
        if min_years is None:
            raise BP33RequisitionMatchingError("requisition career level is unknown")

        try:
            candidates = tuple(self._candidates_for(
                requisition_id=req["requisition_id"], occupation_id=req["occupation_id"],
                world_tick=world_tick,
            ))
        except Exception as exc:
            raise BP33RequisitionMatchingError("BP03 candidate provider unavailable") from exc

        eligible: list[tuple[float, int, str, Mapping[str, Any]]] = []
        seen: set[str] = set()
        for candidate in candidates:
            if not isinstance(candidate, Mapping):
                raise BP33RequisitionMatchingError("candidate provider returned a non-record")
            person_ref = candidate.get("person_ref")
            if (
                not isinstance(person_ref, str)
                or not person_ref.isdecimal()
                or int(person_ref) <= 0
                or str(int(person_ref)) != person_ref
            ):
                raise BP33RequisitionMatchingError(
                    "candidate person_ref must be a canonical positive BP03 person_id string"
                )
            if person_ref in seen:
                continue
            seen.add(person_ref)
            years = candidate.get("years_experience")
            # Unknown experience is not zero and cannot satisfy a career-level gate.
            if type(years) not in (int, float) or years < min_years:
                continue
            verified_candidate_quals = set(self._string_tuple(
                candidate.get("qualification_refs", ()), "candidate qualification_refs"
            ))
            if not set(required_quals).issubset(verified_candidate_quals):
                continue
            skills = set(self._string_tuple(candidate.get("skill_ids", ()), "candidate skill_ids"))
            if not set(required_skills).issubset(skills):
                continue
            try:
                qualified = self._verify(int(person_ref), req["occupation_id"], required_quals) is True
            except Exception as exc:
                raise BP33RequisitionMatchingError("BP33 civilian qualification verification unavailable") from exc
            if not qualified:
                continue
            # Prefer the least overqualified eligible cohort. Rotate fairly
            # within an equally qualified cohort by simulation tick so the
            # lowest BP03 person ID is not permanently favoured.
            eligible.append((float(years - min_years), int(person_ref), person_ref, candidate))

        if not eligible:
            return None
        best_surplus = min(item[0] for item in eligible)
        best_cohort = sorted(
            (item for item in eligible if item[0] == best_surplus),
            key=lambda item: item[1],
        )
        _, _, person_ref, candidate = best_cohort[world_tick % len(best_cohort)]
        assignment_id = f"CIV-{req['requisition_id']}-{person_ref}"
        if len(assignment_id) > 160:
            raise BP33RequisitionMatchingError("derived employment reference exceeds storage limit")
        return {
            "requisition_id": req["requisition_id"],
            "assignment_id": assignment_id,
            "person_ref": person_ref,
            "employer_ref": req["employer_ref"],
            "role_title": req["role_title"],
            "occupation_id": req["occupation_id"],
            "specialisation": req["specialisation"],
            "career_level": req["career_level"],
            "skill_ids": required_skills,
            "qualification_refs": required_quals,
            "schedule_template_id": req["schedule_template_id"],
            "weekly_hours": req["weekly_hours"],
            "start_tick": world_tick,
            "recorded_tick": world_tick,
            "source_ref": f"bp33:requisition:{req['requisition_id']}",
            "evidence_class": "generated_fictional_canon",
            "idempotency_key": f"bp33:hire:{req['requisition_id']}:{person_ref}",
        }

    @staticmethod
    def _string_tuple(values: Any, label: str) -> tuple[str, ...]:
        if isinstance(values, (str, bytes)):
            raise BP33RequisitionMatchingError(f"{label} must be a collection of strings")
        try:
            result = tuple(sorted(set(values)))
        except (TypeError, ValueError) as exc:
            raise BP33RequisitionMatchingError(f"{label} must be a collection of strings") from exc
        if any(not isinstance(value, str) or not value.strip() for value in result):
            raise BP33RequisitionMatchingError(f"{label} contains an invalid value")
        return result
