"""NPC Director materialisation adapter for BP03 sourced civilian sleep plans.

Dry-run is the default and performs SELECTs only. Applying plans requires an
explicit apply flag, a separate materialisation approval reference, an exact
record-count ceiling, a running player-present simulation, and BP03's owner
writer. No direct table writes are performed.
"""
from __future__ import annotations

import json
from dataclasses import dataclass
from typing import Any, Callable

from runtime.bp03_fictional_canon_routine_source import (
    APPROVED_ROUTINE_POLICY_REF,
    build_civilian_sleep_routine_plans,
)


ELIGIBILITY_SOURCE_REF = "BP03-LIVING-CIVILIAN-RESIDENCE-SNAPSHOT-V1"
ROUTINE_WRITER_SQL = (
    "SELECT sw_people.record_person_routine(%s,%s,%s,%s::jsonb,%s,%s,%s,%s,%s,%s)"
)


@dataclass(frozen=True, slots=True)
class BP03RoutineMaterializationResult:
    world_tick: int
    planned_count: int
    applied: bool
    routine_ids: tuple[int, ...]


class PostgresBP03RoutineMaterializer:
    """Read current civilian residences and optionally call the BP03 routine owner writer."""

    def __init__(
        self,
        connect: Callable[[], Any],
        authorize_npc_director: Callable[[int, str], bool] | None = None,
    ):
        if not callable(connect):
            raise TypeError("a trusted PostgreSQL connection factory is required")
        if authorize_npc_director is not None and not callable(authorize_npc_director):
            raise TypeError("NPC Director authorization must be a trusted callable")
        self._connect = connect
        self._authorize_npc_director = authorize_npc_director

    def materialize(
        self,
        *,
        player_person_id: int,
        apply: bool = False,
        approval_reference: str | None = None,
        max_records: int | None = None,
    ) -> BP03RoutineMaterializationResult:
        if type(apply) is not bool:
            raise TypeError("apply must be an explicit boolean")
        if type(player_person_id) is not int or player_person_id <= 0:
            raise ValueError("the authoritative player person ID is required")
        if apply:
            if (not isinstance(approval_reference, str)
                    or not approval_reference.strip()
                    or len(approval_reference) > 64):
                raise PermissionError("routine persistence requires a separate bounded approval reference")
            if type(max_records) is not int or max_records < 0:
                raise ValueError("apply requires an exact non-negative max_records ceiling")
            if (not callable(self._authorize_npc_director)
                    or self._authorize_npc_director(player_person_id, approval_reference) is not True):
                raise PermissionError("BP03 routine persistence requires verified NPC Director authority")

        with self._connect() as connection:
            with connection.cursor() as cursor:
                cursor.execute(
                    "SELECT state,player_present,bootstrap_open,world_tick "
                    "FROM sw_runtime.state WHERE singleton=1"
                )
                state = cursor.fetchone()
                if (not state or type(state[3]) is not int or state[3] < 0):
                    raise RuntimeError("canonical BP37 runtime state is unavailable")
                runtime_state, player_present, bootstrap_open, world_tick = state
                if apply and (runtime_state != 2 or not player_present or bootstrap_open):
                    raise RuntimeError(
                        "BP03 routine persistence requires a running, player-present simulation "
                        "with bootstrap closed"
                    )

                cursor.execute(
                    """
                    SELECT
                      to_regclass('sw_people.person_residence_current') IS NOT NULL,
                      to_regclass('sw_people.person_residence') IS NOT NULL,
                      to_regprocedure('sw_people.resolve_bp03_runtime_location(text)') IS NOT NULL
                    """
                )
                schema = cursor.fetchone()
                if not isinstance(schema, (tuple, list)) or len(schema) != 3:
                    raise RuntimeError("BP03 residence schema capabilities could not be determined")
                current_residence, legacy_residence, legacy_location_resolver = schema
                if current_residence:
                    cursor.execute(
                        """
                        SELECT p.person_id, r.address_source_id,
                               a.spatial_id, a.operational_status
                        FROM sw_people.population_state p
                        JOIN sw_people.person_residence_current r
                          ON r.person_id=p.person_id
                        LEFT JOIN sw_geo.bp02_address a
                          ON a.source_id=r.address_source_id
                        WHERE p.life_status=1
                          AND NOT p.active_police_service
                          AND p.person_id<>%s
                        ORDER BY p.person_id
                        """,
                        (player_person_id,),
                    )
                    location_prefix = ""
                elif legacy_residence and legacy_location_resolver:
                    cursor.execute(
                        """
                        SELECT p.person_id,
                               'bp02:bp02_address:' || r.address_source_id,
                               sw_people.resolve_bp03_runtime_location(
                                 'bp02:bp02_address:' || r.address_source_id
                               ),
                               a.operational_status
                        FROM sw_people.population_state p
                        JOIN sw_people.person_residence r
                          ON r.person_id=p.person_id
                        JOIN sw_geo.bp02_address a
                          ON a.source_id=r.address_source_id
                        WHERE p.life_status=1
                          AND p.usual_resident IS TRUE
                          AND NOT p.active_police_service
                          AND p.person_id<>%s
                          AND r.residence_status='current'
                        ORDER BY p.person_id
                        """,
                        (player_person_id,),
                    )
                    location_prefix = "legacy"
                else:
                    raise RuntimeError(
                        "BP03 requires either current residence records or the installed legacy BP02 location resolver"
                    )
                rows = cursor.fetchall()
                locations: dict[int, str] = {}
                for row in rows:
                    if (len(row) != 4 or type(row[0]) is not int or row[0] <= 0
                            or not isinstance(row[1], str) or not row[1].strip()
                            or type(row[2]) is not int or row[2] <= 0
                            or row[3] != "ACTIVE_IN_GAME"):
                        raise RuntimeError(
                            "civilian routine source contains an invalid or unresolved BP02 residence"
                        )
                    if row[0] in locations:
                        raise RuntimeError("more than one current BP03 residence exists for a civilian")
                    locations[row[0]] = row[1]

                plans = build_civilian_sleep_routine_plans(
                    locations,
                    player_person_id=player_person_id,
                    effective_tick=world_tick,
                    eligibility_source_ref=ELIGIBILITY_SOURCE_REF,
                    policy_approval_ref=APPROVED_ROUTINE_POLICY_REF,
                )
                if not apply:
                    return BP03RoutineMaterializationResult(
                        world_tick=world_tick,
                        planned_count=len(plans),
                        applied=False,
                        routine_ids=(),
                    )
                if max_records != len(plans):
                    raise ValueError(
                        f"max_records must exactly match the preflight plan count ({len(plans)})"
                    )

                routine_ids = []
                for plan in plans:
                    reason = (
                        "NPC Director persisted sleep plan under policy "
                        f"{APPROVED_ROUTINE_POLICY_REF}; approval {approval_reference}"
                    )
                    cursor.execute(
                        ROUTINE_WRITER_SQL,
                        (
                            plan["person_id"],
                            plan["routine_kind"],
                            plan["location_ref"],
                            json.dumps(plan["schedule"], separators=(",", ":")),
                            plan["effective_tick"],
                            plan["end_tick"],
                            plan["supersedes_routine_id"],
                            plan["source_ref"],
                            plan["actor_ref"],
                            reason,
                        ),
                    )
                    row = cursor.fetchone()
                    if not row or type(row[0]) is not int or row[0] <= 0:
                        raise RuntimeError("BP03 routine owner writer returned no canonical routine ID")
                    routine_ids.append(row[0])

        return BP03RoutineMaterializationResult(
            world_tick=world_tick,
            planned_count=len(plans),
            applied=True,
            routine_ids=tuple(routine_ids),
        )
