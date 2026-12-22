"""BP33 NPC Director orchestration for canonical civilian job assignment.

This service resolves existing BP03/BP04 records and delegates persistence to the
controlled BP33 writer. It creates no people, employers, qualifications or rosters.
It remains an integration seam until the writer proposals are installed and the
trusted application supplies canonical resolvers and BP42 authorisation.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable, Iterable

from runtime.bp33_civilian_employment import create_assignment


class CivilianHiringError(RuntimeError):
    """A civilian hiring request failed a controlled validation step."""


@dataclass(frozen=True, slots=True)
class CanonicalPerson:
    person_id: int
    person_ref: str


@dataclass(frozen=True, slots=True)
class CanonicalEmployer:
    business_id: str | None
    organisation_id: str | None
    establishment_id: str | None
    employer_type: str


class BP33CivilianEmploymentService:
    """Assign an existing NPC to an existing employer under NPC Director authority."""

    def __init__(
        self,
        *,
        writer: Any,
        resolve_person: Callable[[str], CanonicalPerson | None],
        resolve_employer: Callable[[str], CanonicalEmployer | None],
        authorize: Callable[[str, str, str], bool],
        verify_qualifications: Callable[[int, str, tuple[str, ...]], bool],
    ) -> None:
        if not callable(getattr(writer, "start", None)):
            raise TypeError("writer must expose start(**assignment)")
        for name, callback in (
            ("resolve_person", resolve_person),
            ("resolve_employer", resolve_employer),
            ("authorize", authorize),
            ("verify_qualifications", verify_qualifications),
        ):
            if not callable(callback):
                raise TypeError(f"{name} must be callable")
        self._writer = writer
        self._resolve_person = resolve_person
        self._resolve_employer = resolve_employer
        self._authorize = authorize
        self._verify_qualifications = verify_qualifications

    def assign_npc(
        self,
        *,
        actor_kind: str,
        actor_ref: str,
        assignment_id: str,
        person_ref: str,
        employer_ref: str,
        role_title: str,
        occupation_id: str,
        specialisation: str,
        career_level: str,
        skill_ids: Iterable[str],
        qualification_refs: Iterable[str],
        schedule_template_id: str,
        weekly_hours: float,
        start_tick: int,
        recorded_tick: int,
        source_ref: str,
        evidence_class: str,
        idempotency_key: str,
        employment_status: str = "active",
    ) -> Any:
        if actor_kind != "npc_director" or not actor_ref.startswith("npc-director:"):
            raise CivilianHiringError("Only the NPC Director may make civilian NPC assignments.")
        self._require_access(
            "npc.employment.assign", f"person:{person_ref}", "bp33_civilian_hiring"
        )
        self._require_access(
            "npc.employment.assign", f"employer:{employer_ref}", "bp33_civilian_hiring"
        )

        person = self._resolve_person(person_ref)
        if person is None or person.person_ref != person_ref or type(person.person_id) is not int or person.person_id <= 0:
            raise CivilianHiringError("Person reference must resolve to an existing BP03 person.")
        employer = self._resolve_employer(employer_ref)
        if employer is None:
            raise CivilianHiringError("Employer reference must resolve to an existing BP04 employer.")
        if bool(employer.business_id) == bool(employer.organisation_id):
            raise CivilianHiringError("BP04 employer must resolve to exactly one canonical business or organisation ID.")

        skills = tuple(skill_ids)
        qualifications = tuple(qualification_refs)
        if not self._verify_qualifications(person.person_id, occupation_id, qualifications):
            raise CivilianHiringError("BP33 civilian qualification verification failed.")

        try:
            candidate = create_assignment(
                assignment_id=assignment_id,
                person_ref=person_ref,
                employer_ref=employer_ref,
                occupation_id=occupation_id,
                specialisation=specialisation,
                career_level=career_level,
                skill_ids=skills,
                qualification_refs=qualifications,
                schedule_template_id=schedule_template_id,
                weekly_hours=weekly_hours,
                start_tick=start_tick,
                employer_type=employer.employer_type,
                employer_exists=True,
                required_qualification_refs=qualifications if qualifications else (),
            )
        except ValueError as exc:
            raise CivilianHiringError(str(exc)) from exc

        self._require_access(
            "npc.employment.persist", f"employment:{assignment_id}", "bp33_civilian_hiring"
        )
        return self._writer.start(
            employment_id=candidate.assignment_id,
            person_id=person.person_id,
            employer_business_id=employer.business_id,
            employer_organisation_id=employer.organisation_id,
            establishment_id=employer.establishment_id,
            role_title=role_title,
            employment_status=employment_status,
            effective_from_tick=candidate.start_tick,
            recorded_tick=recorded_tick,
            source_ref=source_ref,
            actor_ref=actor_ref,
            evidence_class=evidence_class,
            idempotency_key=idempotency_key,
            occupation_id=candidate.occupation_id,
            specialisation=candidate.specialisation,
            career_level=candidate.career_level,
            skill_ids=candidate.skill_ids,
            qualification_refs=candidate.qualification_refs,
            schedule_template_id=candidate.schedule_template_id,
            weekly_hours=candidate.weekly_hours,
        )

    def _require_access(self, action: str, resource: str, purpose: str) -> None:
        try:
            allowed = self._authorize(action, resource, purpose) is True
        except Exception as exc:
            raise CivilianHiringError("BP42 authorisation service unavailable.") from exc
        if not allowed:
            raise CivilianHiringError("BP42 denied civilian employment assignment.")
