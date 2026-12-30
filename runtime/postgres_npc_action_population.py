"""Read canonical BP03 people as NPC action subjects across supported schema generations.

The adapter is read-only. It uses BP03 population state, excludes player-bound
people through the available authoritative binding source, and adds BP06/BP33
roles only where their owner-backed records exist. Missing employment data is
reported as unavailable rather than inferred.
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
    employment_source_available: bool = False
    nonresident_people: int = 0


class PostgresNPCActionPopulationReader:
    TEACHER_ROLE_TITLES = frozenset({
        "primary school teacher", "secondary school teacher", "vocational instructor",
    })
    JUSTICE_ROLE_TITLES = frozenset({
        "judge", "magistrate", "prosecutor", "court clerk", "court registrar",
        "bailiff", "justice official",
    })

    _CAPABILITIES_SQL = """
        SELECT
          to_regclass('sw_police.personnel_service_current') IS NOT NULL,
          to_regclass('sw_police.personnel') IS NOT NULL,
          to_regclass('sw_hr.employment') IS NOT NULL
            AND (
              SELECT count(*)=4 FROM information_schema.columns
              WHERE table_schema='sw_hr' AND table_name='employment'
                AND column_name IN ('person_id','employment_status','effective_from_tick','effective_to_tick')
            )
            AND EXISTS (
              SELECT 1 FROM information_schema.columns
              WHERE table_schema='sw_hr' AND table_name='employment'
                AND column_name='role_title'
            ),
          to_regprocedure('sw_auth.is_player_person_bound(integer)') IS NOT NULL,
          to_regclass('sw_player.identity_binding') IS NOT NULL,
          EXISTS (
            SELECT 1 FROM information_schema.columns
            WHERE table_schema='sw_people' AND table_name='population_state'
              AND column_name='active_police_service'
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

    @classmethod
    def _query(cls, cur, world_tick: int, person_id: int | None = None):
        cur.execute(cls._CAPABILITIES_SQL, ())
        capabilities = cur.fetchone()
        if not isinstance(capabilities, (tuple, list)) or len(capabilities) != 6:
            raise NPCActionPopulationReadError("population schema capabilities could not be determined")
        service_view, personnel_table, employment_table, auth_binding, player_binding, population_police_flag = capabilities

        if player_binding:
            player_exclusion = """
                NOT EXISTS (
                  SELECT 1 FROM sw_player.identity_binding pb
                  WHERE pb.person_id=p.person_id
                )
            """
        elif auth_binding:
            player_exclusion = "NOT sw_auth.is_player_person_bound(p.person_id)"
        else:
            # Never risk exposing the player as an NPC if no authoritative
            # player-binding source is available.
            raise NPCActionPopulationReadError("authoritative player identity binding source is unavailable")

        if service_view:
            police_expr = """
                EXISTS (
                  SELECT 1 FROM sw_police.personnel_service_current psrv
                  WHERE psrv.person_id=p.person_id
                    AND psrv.active_police_service IS TRUE
                    AND psrv.effective_from_tick<=%s
                    AND (psrv.effective_to_tick IS NULL OR psrv.effective_to_tick>%s)
                )
            """
        elif personnel_table and population_police_flag:
            police_expr = """
                EXISTS (
                  SELECT 1 FROM sw_police.personnel pol
                  WHERE pol.person_id=p.person_id
                    AND pol.service_status='active'
                ) AND ps.active_police_service IS TRUE
            """
        elif population_police_flag:
            police_expr = "ps.active_police_service IS TRUE"
        else:
            police_expr = "FALSE"

        if employment_table:
            employed_expr = """
                EXISTS (
                  SELECT 1 FROM sw_hr.employment e
                  WHERE e.person_id=p.person_id
                    AND e.employment_status='active'
                    AND e.effective_from_tick<=%s
                    AND (e.effective_to_tick IS NULL OR e.effective_to_tick>%s)
                )
            """
            titles_expr = """
                COALESCE((
                  SELECT array_agg(DISTINCT lower(btrim(e.role_title))
                                   ORDER BY lower(btrim(e.role_title)))
                  FROM sw_hr.employment e
                  WHERE e.person_id=p.person_id
                    AND e.employment_status='active'
                    AND e.effective_from_tick<=%s
                    AND (e.effective_to_tick IS NULL OR e.effective_to_tick>%s)
                ), ARRAY[]::text[])
            """
        else:
            employed_expr = "FALSE"
            titles_expr = "ARRAY[]::text[]"

        person_filter = "AND p.person_id=%s" if person_id is not None else ""
        sql = f"""
            SELECT p.person_id,
                   (ps.usual_resident IS TRUE) AS usual_resident,
                   ({police_expr}) AS active_police,
                   ({employed_expr}) AS actively_employed,
                   {titles_expr} AS employment_role_titles
            FROM sw_people.person p
            JOIN sw_people.population_state ps ON ps.person_id=p.person_id
            WHERE ps.life_status=1 AND ps.scope_status=1
              AND ps.effective_tick<=%s
              AND {player_exclusion}
              {person_filter}
            ORDER BY p.person_id
        """
        params = []
        if service_view:
            params.extend((world_tick, world_tick))
        if employment_table:
            params.extend((world_tick, world_tick, world_tick, world_tick))
        params.append(world_tick)
        if person_id is not None:
            params.append(person_id)
        cur.execute(sql, tuple(params))
        return cur.fetchall(), bool(employment_table)

    @classmethod
    def _subject_from_row(cls, row) -> NPCActionSubject:
        person_id, usual_resident, active_police, actively_employed, role_titles = row
        roles = []
        if active_police:
            roles.append("police_officer")
        if actively_employed:
            roles.append("employed")
        normalized_titles = {str(title).strip().casefold() for title in (role_titles or ())}
        if normalized_titles & cls.TEACHER_ROLE_TITLES:
            roles.append("teacher")
        if normalized_titles & cls.JUSTICE_ROLE_TITLES:
            roles.append("justice_official")
        return NPCActionSubject(
            npc_ref=f"person:{int(person_id)}",
            role="resident" if usual_resident else "person",
            additional_roles=tuple(roles),
        )

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect
        self.last_summary: NPCActionPopulationSummary | None = None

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
                    rows, _employment_available = self._query(cur, world_tick, person_id)
            if not rows:
                return None
            if len(rows) != 1:
                raise NPCActionPopulationReadError("canonical NPC identity resolved to multiple rows")
            return self._subject_from_row(rows[0])
        except Exception as exc:
            if isinstance(exc, (ValueError, NPCActionPopulationReadError)):
                raise
            raise NPCActionPopulationReadError(
                "canonical BP03 NPC identity could not be refreshed"
            ) from exc

    def read(self, world_tick: int) -> tuple[NPCActionSubject, ...]:
        if type(world_tick) is not int or world_tick < 0:
            raise ValueError("world_tick must be a non-negative integer")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    rows, employment_available = self._query(cur, world_tick)
            subjects = []
            civilian_count = police_count = employed_count = teacher_count = justice_count = nonresident_count = 0
            for row in rows:
                subject = self._subject_from_row(row)
                usual_resident, active_police = bool(row[1]), bool(row[2])
                roles = subject.eligible_roles
                if active_police:
                    police_count += 1
                if usual_resident and not active_police:
                    civilian_count += 1
                if not usual_resident:
                    nonresident_count += 1
                if "employed" in roles:
                    employed_count += 1
                if "teacher" in roles:
                    teacher_count += 1
                if "justice_official" in roles:
                    justice_count += 1
                subjects.append(subject)
            self.last_summary = NPCActionPopulationSummary(
                world_tick=world_tick,
                eligible_people=len(subjects),
                civilian_residents=civilian_count,
                police_officers=police_count,
                employed_people=employed_count,
                teachers=teacher_count,
                justice_officials=justice_count,
                employment_source_available=employment_available,
                nonresident_people=nonresident_count,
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
