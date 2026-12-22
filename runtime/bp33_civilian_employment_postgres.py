"""Read-only canonical BP03/BP04 resolvers for BP33 civilian hiring.

Uses the existing trusted connection factory. It creates no identities or
employers and performs SELECT-only resolution against the canonical registers.
"""
from __future__ import annotations

from typing import Any, Callable

from runtime.bp33_civilian_employment_service import (
    BP33CivilianEmploymentService,
    CanonicalEmployer,
    CanonicalPerson,
)
from runtime.bp33_civilian_employment_store import PostgresCivilianEmploymentWriter


class BP33ReferenceResolutionError(RuntimeError):
    pass


class PostgresBP33CanonicalResolver:
    _PERSON_SQL = """
        SELECT person_id
        FROM sw_people.person
        WHERE person_id = %s
    """
    _BUSINESS_SQL = """
        SELECT business_id, primary_establishment_id
        FROM sw_property.business
        WHERE business_id = %s
    """
    _ORGANISATION_SQL = """
        SELECT organisation_id, organisation_type
        FROM sw_property.organisation
        WHERE organisation_id = %s
    """

    _ORGANISATION_TYPES = {
        "government": "public_institution",
        "government_agency": "public_institution",
        "public_authority": "public_institution",
        "public_institution": "public_institution",
        "nonprofit": "nonprofit",
        "non-profit": "nonprofit",
        "charity": "nonprofit",
        "ngo": "nonprofit",
    }

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    def resolve_person(self, person_ref: str) -> CanonicalPerson | None:
        if not isinstance(person_ref, str) or not person_ref.isdecimal():
            return None
        person_id = int(person_ref)
        if person_id <= 0:
            return None
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(self._PERSON_SQL, (person_id,))
                    row = cur.fetchone()
        except Exception as exc:
            raise BP33ReferenceResolutionError(
                "BP03 person reference lookup unavailable"
            ) from exc
        if row is None or type(row[0]) is not int or row[0] != person_id:
            return None
        return CanonicalPerson(person_id=person_id, person_ref=str(person_id))

    def resolve_employer(self, employer_ref: str) -> CanonicalEmployer | None:
        if not isinstance(employer_ref, str) or not employer_ref.strip():
            return None
        employer_ref = employer_ref.strip()
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(self._BUSINESS_SQL, (employer_ref,))
                    business = cur.fetchone()
                    cur.execute(self._ORGANISATION_SQL, (employer_ref,))
                    organisation = cur.fetchone()
        except Exception as exc:
            raise BP33ReferenceResolutionError(
                "BP04 employer reference lookup unavailable"
            ) from exc

        if business is not None and organisation is not None:
            raise BP33ReferenceResolutionError(
                "BP04 employer reference is ambiguous across business and organisation registers"
            )
        if business is not None:
            business_id, establishment_id = business
            if not isinstance(business_id, str) or business_id != employer_ref:
                return None
            if establishment_id is not None and not isinstance(establishment_id, str):
                return None
            return CanonicalEmployer(
                business_id=business_id,
                organisation_id=None,
                establishment_id=establishment_id,
                employer_type="business",
            )
        if organisation is not None:
            organisation_id, organisation_type = organisation
            if not isinstance(organisation_id, str) or organisation_id != employer_ref:
                return None
            mapped_type = self._ORGANISATION_TYPES.get(
                str(organisation_type or "").strip().casefold()
            )
            if mapped_type is None:
                return None
            return CanonicalEmployer(
                business_id=None,
                organisation_id=organisation_id,
                establishment_id=None,
                employer_type=mapped_type,
            )
        return None


def create_postgres_bp33_civilian_employment_service(
    connect: Callable[[], Any],
    *,
    authorize: Callable[[str, str, str], bool],
    verify_qualifications: Callable[[int, str, tuple[str, ...]], bool],
) -> BP33CivilianEmploymentService:
    """Compose canonical resolvers and the controlled writer over one trusted factory.

    BP42 authorisation and BP32 qualification verification remain injected
    application-owned controls; this factory cannot invent or bypass either.
    """
    resolver = PostgresBP33CanonicalResolver(connect)
    writer = PostgresCivilianEmploymentWriter(connect)
    return BP33CivilianEmploymentService(
        writer=writer,
        resolve_person=resolver.resolve_person,
        resolve_employer=resolver.resolve_employer,
        authorize=authorize,
        verify_qualifications=verify_qualifications,
    )
