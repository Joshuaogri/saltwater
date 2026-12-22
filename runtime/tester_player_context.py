"""Resolve an individual tester to the shared character in the isolated test world.

The test principal remains the authorization/audit actor. Only the simulated
character is shared; this adapter must only be wired by the tester API.
"""
from __future__ import annotations

from typing import Any, Callable

from runtime.player_command_runtime import (
    PlayerContextError,
    ResolvedPlayerContext,
)
from runtime.player_interface import PlayerProfile


class PostgresTesterPlayerContextResolver:
    """Map a verified test principal to the isolated test-world player character."""

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    def resolve(self, principal_id, active_person_id: int) -> ResolvedPlayerContext:
        if active_person_id is None or type(active_person_id) is not int or active_person_id <= 0:
            raise PlayerContextError("tester session has no test-world character binding")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT binding.player_id, binding.person_id, principal.person_id,
                               career.career_id, career.career_stage,
                               career.career_status, career.service_status
                        FROM sw_test.actor_binding binding
                        JOIN sw_auth.principal principal
                          ON principal.principal_id=binding.principal_id
                        LEFT JOIN LATERAL (
                            SELECT episode.career_id, episode.career_stage,
                                   episode.career_status, personnel.service_status
                            FROM sw_police.career_episode episode
                            JOIN sw_police.personnel personnel
                              ON personnel.personnel_id=episode.personnel_id
                            WHERE episode.player_id=binding.player_id
                            ORDER BY episode.episode_no DESC, episode.started_tick DESC,
                                     episode.career_id
                            LIMIT 1
                        ) career ON TRUE
                        WHERE binding.principal_id=%s
                          AND binding.person_id=%s
                          AND principal.principal_kind='test'
                          AND principal.status='active'
                        """,
                        (principal_id, active_person_id),
                    )
                    rows = cur.fetchall()
        except Exception as exc:
            raise PlayerContextError("isolated tester context could not be resolved") from exc

        if len(rows) != 1:
            raise PlayerContextError("tester identity is missing, inactive or ambiguous")
        (player_id, person_id, principal_person_id, career_id, career_stage,
         career_status, service_status) = rows[0]
        if person_id != active_person_id or principal_person_id != person_id:
            raise PlayerContextError("tester session does not match its isolated character")

        if career_id is None:
            resolved_career_id = None
            resolved_stage = "not_started"
        else:
            resolved_career_id = str(career_id)
            if career_status == "ended" or service_status == "separated":
                resolved_stage = "former"
            else:
                resolved_stage = career_stage

        try:
            profile = PlayerProfile(
                player_id=str(player_id),
                display_name="Saltwater Test Character",
                officer_person_id=int(person_id),
                career_id=resolved_career_id,
                career_stage=resolved_stage,
            )
        except (TypeError, ValueError) as exc:
            raise PlayerContextError("isolated tester profile is inconsistent") from exc
        return ResolvedPlayerContext(profile=profile, person_id=int(person_id))
