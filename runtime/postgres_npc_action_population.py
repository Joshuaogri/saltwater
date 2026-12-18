"""Read the canonical BP03 population as NPC action subjects.

This adapter never creates people. It returns living, in-scope BP03 people
without a player identity binding and adds only roles supported by BP06/BP33
records. It is a read-only source for the NPC action supervisor.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable

from runtime.npc_action_supervisor import NPCActionSubject


class NPCActionPopulationReadError(RuntimeError):
    pass


@dataclass(frozen=True, slots=True)
class NPCActionPopulationSummary:
    world_tick: int
    eligible_people: int
    civilian_residents: int
    police_officers: int
    employed_people: int
    teachers: int = 0
    justice_officials: int = 0


class PostgresNPCActionPopulationReader:
    TEACHER_ROLE_TITLES = frozenset({
        "primary school teacher", "secondary school teacher", "vocational instructor",
    })
    JUSTICE_ROLE_TITLES = frozenset({
        "judge", "magistrate", "prosecutor", "court clerk", "court registrar",
        "bailiff", "justice official",
    })

    """Load canonical NPC people and evidence-backed activity roles."""

    _RESOLVE_SQL = """
        SELECT p.person_id,
               (pe.personnel_id IS NOT NULL) AS active_police,
               EXISTS (
                 SELECT 1
                 FROM sw_hr.employment e
                 WHERE e.person_id=p.person_id
                   AND e.employment_status='active'
                   AND e.effective_from_tick<=%s
                   AND (e.effective_to_tick IS NULL OR e.effective_to_tick>%s)
               ) AS actively_employed,
               COALESCE((
                 SELECT array_agg(DISTINCT lower(btrim(e.role_title))
                                  ORDER BY lower(btrim(e.role_title)))
                 FROM sw_hr.employment e
                 WHERE e.person_id=p.person_id
                   AND e.employment_status='active'
                   AND e.effective_from_tick<=%s
                   AND (e.effective_to_tick IS NULL OR e.effective_to_tick>%s)
               ), ARRAY[]::text[]) AS employment_role_titles
        FROM sw_bp03.person p
        JOIN sw_bp03.person_lifecycle pl ON pl.person_id=p.person_id
        JOIN sw_bp03.person_qualification pq ON pq.person_id=p.person_id
        LEFT JOIN sw_police.personnel pe
          ON pe.person_id=p.person_id AND pe.service_status='active'
        WHERE p.person_id=%s
          AND pl.life_status=1 AND pl.effective_tick<=%s
          AND pq.effective_tick<=%s
          AND (pq.usual_resident OR pq.physically_present OR pq.active_police_service)
          AND NOT EXISTS (
            SELECT 1 FROM sw_player.identity_binding b
            WHERE b.person_id=p.person_id
          )
    """

    @staticmethod
    def _person_id(npc_ref: str) -> int | None:
        if not isinstance(npc_ref, str):
            return None
        prefix, separator, raw = npc_ref.partition(":")
        if prefix != "person" or not separator or not raw.isdecimal():
            return None
        value = int(raw)
        return value if value > 0 else None

    @staticmethod
    def _subject_from_row(row) -> NPCActionSubject:
        person_id, active_police, actively_employed, role_titles = row
        roles = []
        if active_police:
            roles.append("police_officer")
        if actively_employed:
            roles.append("employed")
        normalized_titles = {str(title).strip().casefold() for title in (role_titles or ())}
        if normalized_titles & PostgresNPCActionPopulationReader.TEACHER_ROLE_TITLES:
            roles.append("teacher")
        if normalized_titles & PostgresNPCActionPopulationReader.JUSTICE_ROLE_TITLES:
            roles.append("justice_official")
        return NPCActionSubject(
            npc_ref=f"person:{int(person_id)}",
            role="resident",
            additional_roles=tuple(roles),
        )

    def resolve(self, npc_ref: str, world_tick: int) -> NPCActionSubject | None:
        """Refresh one canonical NPC identity at event execution time."""
        if type(world_tick) is not int or world_tick < 0:
            raise ValueError("world_tick must be a non-negative integer")
        person_id = self._person_id(npc_ref)
        if person_id is None:
            return None
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        self._RESOLVE_SQL,
                        (world_tick, world_tick, world_tick, world_tick, person_id, world_tick, world_tick),
                    )
                    row = cur.fetchone()
        except Exception as exc:
            raise NPCActionPopulationReadError(
                "canonical BP03 NPC identity could not be refreshed"
            ) from exc
        if row is None:
            return None
        if not isinstance(row, (tuple, list)) or len(row) != 4:
            raise NPCActionPopulationReadError(
                "canonical BP03 NPC identity reader returned an invalid row"
            )
        return self._subject_from_row(row)

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect
        self.last_summary: NPCActionPopulationSummary | None = None

    def read(self, world_tick: int) -> tuple[NPCActionSubject, ...]:
        if type(world_tick) is not int or world_tick < 0:
            raise ValueError("world_tick must be a non-negative integer")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT p.person_id,
                               (pe.personnel_id IS NOT NULL) AS active_police,
                               EXISTS (
                                 SELECT 1
                                 FROM sw_hr.employment e
                                 WHERE e.person_id=p.person_id
                                   AND e.employment_status='active'
                                   AND e.effective_from_tick<=%s
                                   AND (e.effective_to_tick IS NULL OR e.effective_to_tick>%s)
                               ) AS actively_employed,
                               COALESCE((
                                 SELECT array_agg(DISTINCT lower(btrim(e.role_title))
                                                  ORDER BY lower(btrim(e.role_title)))
                                 FROM sw_hr.employment e
                                 WHERE e.person_id=p.person_id
                                   AND e.employment_status='active'
                                   AND e.effective_from_tick<=%s
                                   AND (e.effective_to_tick IS NULL OR e.effective_to_tick>%s)
                               ), ARRAY[]::text[]) AS employment_role_titles
                        FROM sw_bp03.person p
                        JOIN sw_bp03.person_lifecycle pl ON pl.person_id=p.person_id
                        JOIN sw_bp03.person_qualification pq ON pq.person_id=p.person_id
                        LEFT JOIN sw_police.personnel pe
                          ON pe.person_id=p.person_id AND pe.service_status='active'
                        WHERE pl.life_status=1 AND pl.effective_tick<=%s
                          AND pq.effective_tick<=%s
                          AND (pq.usual_resident OR pq.physically_present OR pq.active_police_service)
                          AND NOT EXISTS (
                            SELECT 1 FROM sw_player.identity_binding b
                            WHERE b.person_id=p.person_id
                          )
                        ORDER BY p.person_id
                        """,
                        (world_tick, world_tick, world_tick, world_tick, world_tick, world_tick),
                    )
                    rows = cur.fetchall()
            subjects = []
            civilian_count = police_count = employed_count = teacher_count = justice_count = 0
            for person_id, active_police, actively_employed, role_titles in rows:
                roles = []
                if active_police:
                    roles.append("police_officer")
                    police_count += 1
                else:
                    civilian_count += 1
                if actively_employed:
                    roles.append("employed")
                    employed_count += 1
                normalized_titles = {str(title).strip().casefold() for title in (role_titles or ())}
                if normalized_titles & self.TEACHER_ROLE_TITLES:
                    roles.append("teacher")
                    teacher_count += 1
                if normalized_titles & self.JUSTICE_ROLE_TITLES:
                    roles.append("justice_official")
                    justice_count += 1
                subjects.append(NPCActionSubject(
                    npc_ref=f"person:{int(person_id)}",
                    role="resident",
                    additional_roles=tuple(roles),
                ))
            self.last_summary = NPCActionPopulationSummary(
                world_tick=world_tick,
                eligible_people=len(subjects),
                civilian_residents=civilian_count,
                police_officers=police_count,
                employed_people=employed_count,
                teachers=teacher_count,
                justice_officials=justice_count,
            )
            return tuple(subjects)
        except Exception as exc:
            if isinstance(exc, (ValueError, NPCActionPopulationReadError)):
                raise
            raise NPCActionPopulationReadError(
                "canonical BP03 NPC population could not be read"
            ) from exc

    def provide(self, world_tick: int) -> tuple[NPCActionSubject, ...]:
        """Adapter signature expected by NPCActionSupervisor."""
        return self.read(world_tick)
