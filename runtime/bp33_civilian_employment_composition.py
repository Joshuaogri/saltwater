"""Small PostgreSQL composition for BP33 civilian NPC hiring."""
from __future__ import annotations

from typing import Any, Callable

from runtime.bp04_lookup import BP04Lookup
from runtime.bp33_civilian_candidate_profiles import PostgresBP33CandidateProfileProvider
from runtime.bp33_civilian_employment_postgres import PostgresBP33CanonicalResolver
from runtime.bp33_civilian_employment import LEVEL_MIN_YEARS
from runtime.bp33_civilian_employment_service import BP33CivilianEmploymentService
from runtime.bp33_civilian_employment_store import PostgresCivilianEmploymentWriter
from runtime.bp33_civilian_employment_supervisor import BP33CivilianEmploymentSupervisor
from runtime.bp33_civilian_requisition_matcher import BP33CivilianRequisitionMatcher
from runtime.bp33_civilian_vacancy_generator import (
    PostgresBP33CivilianVacancyGenerator,
    staffing_demand_from_employee_band,
)
from runtime.bp33_civilian_requisition_postgres import (
    PostgresBP33CivilianQualificationVerifier,
    PostgresBP33CivilianRequisitionProvider,
    PostgresBP33CivilianRequisitionLifecycleWriter,
)


def create_postgres_bp33_civilian_employment_supervisor(
    *,
    read_connect: Callable[[], Any],
    command_connect: Callable[[], Any],
    authorize: Callable[[str, str, str], bool],
    bp04_lookup: BP04Lookup | None = None,
    bp04_lookup_provider: Callable[[], BP04Lookup] | None = None,
    director_actor_ref: str = "npc-director:main",
) -> BP33CivilianEmploymentSupervisor:
    """Compose one bounded hiring cycle from restricted read and command ports.

    read_connect must use a least-privilege BP03/BP04/BP33 read-only role.
    command_connect must use the restricted sw_game_command role for the BP33
    SECURITY DEFINER writer. BP42 authorization is supplied by the trusted host.
    """
    if not callable(read_connect) or not callable(command_connect) or not callable(authorize):
        raise TypeError("read, command and BP42 authorization dependencies are required")
    if bp04_lookup_provider is not None and not callable(bp04_lookup_provider):
        raise TypeError("bp04_lookup_provider must be a trusted BP04 archive lookup factory")

    def get_bp04_lookup():
        nonlocal bp04_lookup
        if bp04_lookup is None:
            if bp04_lookup_provider is not None:
                bp04_lookup = bp04_lookup_provider()
            else:
                with read_connect() as conn:
                    bp04_lookup = BP04Lookup(conn)
        if not callable(getattr(bp04_lookup, "business_staffing_profiles", None)) or not callable(
            getattr(bp04_lookup, "business_staffing_profile_count", None)
        ):
            raise TypeError("BP33 requires the archive-backed BP04 business staffing lookup")
        return bp04_lookup

    def employer_profiles_for_tick(world_tick: int):
        lookup = get_bp04_lookup()
        total = lookup.business_staffing_profile_count()
        if total <= 0:
            return ()
        page_count = (total + 99) // 100
        offset = (world_tick % page_count) * 100
        return lookup.business_staffing_profiles(offset=offset, limit=100)
    resolver = PostgresBP33CanonicalResolver(read_connect, bp04_lookup=bp04_lookup, bp04_lookup_provider=get_bp04_lookup)
    writer = PostgresCivilianEmploymentWriter(command_connect)
    employment_service = BP33CivilianEmploymentService(
        writer=writer,
        resolve_person=resolver.resolve_person,
        resolve_employer=resolver.resolve_employer,
        authorize=authorize,
        verify_qualifications=PostgresBP33CivilianQualificationVerifier(read_connect),
    )
    requisitions = PostgresBP33CivilianRequisitionProvider(read_connect)
    candidates = PostgresBP33CandidateProfileProvider(read_connect)
    qualification_verifier = PostgresBP33CivilianQualificationVerifier(read_connect)
    matcher = BP33CivilianRequisitionMatcher(
        next_open_requisition=requisitions.next_open_requisition,
        candidates_for=candidates.candidates_for,
        verify_qualifications=qualification_verifier,
    )
    vacancy_lifecycle = PostgresBP33CivilianRequisitionLifecycleWriter(command_connect)
    candidate_availability_cache: dict[tuple, bool] = {}
    candidate_availability_tick: int | None = None

    def candidate_available_for_plan(plan: dict[str, Any], world_tick: int) -> bool:
        nonlocal candidate_availability_tick
        if candidate_availability_tick != world_tick:
            candidate_availability_cache.clear()
            candidate_availability_tick = world_tick
        occupation_id = plan["occupation_id"]
        required_skills = tuple(sorted(plan.get("skill_ids") or ()))
        required_quals = tuple(sorted(plan.get("qualification_refs") or ()))
        career_level = plan["career_level"]
        key = (occupation_id, required_skills, required_quals, career_level)
        if key in candidate_availability_cache:
            return candidate_availability_cache[key]
        minimum_years = LEVEL_MIN_YEARS.get(career_level)
        if minimum_years is None:
            candidate_availability_cache[key] = False
            return False
        profiles = candidates.candidates_for(
            requisition_id=f"BP33-PREFLIGHT-{plan['requisition_id']}",
            occupation_id=occupation_id,
            world_tick=world_tick,
        )
        for profile in profiles:
            person_ref = profile.get("person_ref")
            years = profile.get("years_experience")
            if (not isinstance(person_ref, str) or not person_ref.isdecimal()
                or type(years) not in (int, float) or years < minimum_years):
                continue
            if not set(required_skills).issubset(set(profile.get("skill_ids") or ())):
                continue
            if not set(required_quals).issubset(set(profile.get("qualification_refs") or ())):
                continue
            if qualification_verifier(int(person_ref), occupation_id, required_quals) is True:
                candidate_availability_cache[key] = True
                return True
        candidate_availability_cache[key] = False
        return False

    vacancy_generator = PostgresBP33CivilianVacancyGenerator(
        read_connect=read_connect,
        command_connect=command_connect,
        authorize=authorize,
        staffing_demand_for=staffing_demand_from_employee_band,
        employer_profile_provider=employer_profiles_for_tick,
        candidate_available_for_plan=candidate_available_for_plan,
        actor_ref=director_actor_ref,
    )

    def next_assignment(*, world_tick: int) -> Any:
        # At most one new vacancy per active game cycle, then process the oldest
        # eligible open vacancy. Existing vacancies are still processed if none
        # of the employers currently needs another worker.
        vacancy_generator.run_cycle(world_tick=world_tick)
        return matcher.next_assignment(world_tick=world_tick)

    def complete_assignment(*, candidate: dict[str, Any], result: Any, world_tick: int) -> None:
        requisition_id = candidate.get("requisition_id")
        employment_id = getattr(result, "employment_id", None)
        if not isinstance(requisition_id, str) or not isinstance(employment_id, str):
            raise ValueError("persisted employment result lacks canonical vacancy references")
        if authorize("npc.employment.persist", f"requisition:{requisition_id}", "bp33_civilian_hiring") is not True:
            raise PermissionError("BP42 denied civilian vacancy closure")
        vacancy_lifecycle.fill(
            requisition_id=requisition_id,
            employment_id=employment_id,
            world_tick=world_tick,
            actor_ref=director_actor_ref,
            idempotency_key=f"bp33:fill:{requisition_id}:{employment_id}",
        )

    return BP33CivilianEmploymentSupervisor(
        employment_service=employment_service,
        next_assignment=next_assignment,
        director_actor_ref=director_actor_ref,
        complete_assignment=complete_assignment,
    )
