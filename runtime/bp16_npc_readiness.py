"""BP06/BP08 authoritative readiness gate for BP16 NPC Director task assignment.

The Director still chooses which eligible NPC receives work. This module only
checks the candidate's canonical personnel and effective roster state; it does
not invent capability, authority or knowledge.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable


class BP16NPCReadinessError(RuntimeError):
    pass


@dataclass(frozen=True)
class NPCReadiness:
    personnel_id: str
    world_tick: int
    personnel_state: str
    npc_career_active: bool
    player_bound: bool
    roster_state: str

    @property
    def eligible(self) -> bool:
        return (
            self.personnel_state == "active"
            and self.npc_career_active
            and not self.player_bound
            and self.roster_state == "eligible_for_controlled_assignment_only"
        )


class PostgresBP16NPCReadinessReader:
    """Read-only composition of BP06 NPC employment and BP08 full-shift readiness."""

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be callable")
        self._connect = connect

    def read(self, personnel_id: str, *, world_tick: int) -> NPCReadiness:
        if not isinstance(personnel_id, str) or not personnel_id.strip():
            raise ValueError("canonical BP06 personnel_id is required")
        if type(world_tick) is not int or world_tick < 0:
            raise ValueError("world_tick must be a non-negative integer")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT
                          EXISTS (
                            SELECT 1 FROM pg_proc p
                            JOIN pg_namespace n ON n.oid=p.pronamespace
                            WHERE n.nspname='sw_police'
                              AND p.proname='roster_slot_eligibility_at_tick'
                          ),
                          EXISTS (
                            SELECT 1 FROM pg_proc p
                            JOIN pg_namespace n ON n.oid=p.pronamespace
                            WHERE n.nspname='sw_auth'
                              AND p.proname='is_player_person_bound'
                          ),
                          to_regclass('sw_hr.employment') IS NOT NULL,
                          to_regclass('sw_hr.work_rest_policy_version') IS NOT NULL,
                          to_regclass('sw_hr.actual_attendance_reference') IS NOT NULL,
                          to_regclass('sw_hr.leave_decision') IS NOT NULL,
                          to_regclass('sw_hr.leave_cancellation_event') IS NOT NULL
                        """,
                        (),
                    )
                    interfaces = cur.fetchone()
                    if not interfaces or not all(bool(value) for value in interfaces):
                        missing = []
                        if not interfaces or not bool(interfaces[0]):
                            missing.append("BP08 roster eligibility reader")
                        if not interfaces or len(interfaces) < 2 or not bool(interfaces[1]):
                            missing.append("BP42 player-person binding reader")
                        hr_dependencies = (
                            ("sw_hr.employment", 2),
                            ("sw_hr.work_rest_policy_version", 3),
                            ("sw_hr.actual_attendance_reference", 4),
                            ("sw_hr.leave_decision", 5),
                            ("sw_hr.leave_cancellation_event", 6),
                        )
                        for relation, index in hr_dependencies:
                            if not interfaces or len(interfaces) <= index or not bool(interfaces[index]):
                                missing.append(relation)
                        raise BP16NPCReadinessError(
                            "NPC task assignment is fail-closed; missing owner interfaces: "
                            + ", ".join(missing)
                        )
                    cur.execute(
                        """
                        SELECT CASE
                                 WHEN p.dossier_state<>'serving' THEN p.dossier_state
                                 WHEN p.identity_link_state<>'verified' THEN p.identity_link_state
                                 ELSE COALESCE(current_service.service_state,
                                               'no_current_primary_engagement')
                               END AS personnel_state,
                               EXISTS (
                                 SELECT 1 FROM sw_police.career_episode ce
                                 WHERE ce.personnel_id=p.personnel_id
                                   AND ce.career_state='active'
                                   AND ce.effective_from_tick<=%s
                                   AND (ce.effective_to_tick IS NULL OR ce.effective_to_tick>%s)
                               ) AS npc_career_active,
                               sw_auth.is_player_person_bound(p.person_id) AS player_bound,
                               EXISTS (
                                 SELECT 1
                                 FROM sw_police.duty_roster_assignment a
                                 JOIN sw_police.roster_slot_eligibility_at_tick(%s) e
                                   ON e.shift_instance_id=a.shift_instance_id
                                  AND e.coverage_slot_id=a.coverage_slot_id
                                  AND e.personnel_id=a.personnel_id
                                 WHERE a.personnel_id=p.personnel_id
                                   AND a.assignment_state='assigned'
                                   AND a.effective_from_tick<=%s
                                   AND (a.effective_to_tick IS NULL OR a.effective_to_tick>%s)
                                   AND e.eligibility_state='eligible_for_controlled_assignment_only'
                               ) AS roster_ready
                        FROM sw_police.personnel p
                        LEFT JOIN LATERAL (
                          SELECT engagement.service_state
                          FROM sw_police.personnel_service_engagement engagement
                          WHERE engagement.personnel_id=p.personnel_id
                            AND engagement.is_primary
                            AND engagement.effective_from_tick<=%s
                            AND (engagement.effective_to_tick IS NULL
                                 OR engagement.effective_to_tick>%s)
                          ORDER BY engagement.effective_from_tick DESC,
                                   engagement.appointment_id DESC
                          LIMIT 1
                        ) current_service ON true
                        WHERE p.personnel_id=%s
                        """,
                        (world_tick, world_tick, world_tick, world_tick, world_tick,
                         world_tick, world_tick, personnel_id),
                    )
                    row = cur.fetchone()
            if row is None:
                raise BP16NPCReadinessError("BP06 personnel record does not exist")
            personnel_state, npc_career_active, player_bound, roster_ready = row
            return NPCReadiness(
                personnel_id=personnel_id,
                world_tick=world_tick,
                personnel_state=personnel_state,
                npc_career_active=bool(npc_career_active),
                player_bound=bool(player_bound),
                roster_state=(
                    "eligible_for_controlled_assignment_only"
                    if roster_ready else "no_verified_active_BP08_roster_assignment"
                ),
            )
        except BP16NPCReadinessError:
            raise
        except Exception as exc:
            raise BP16NPCReadinessError("BP06/BP08 NPC readiness could not be verified") from exc


def require_bp06_bp08_npc_readiness(reader: PostgresBP16NPCReadinessReader,
                                   personnel_id: str, *, world_tick: int) -> NPCReadiness:
    readiness = reader.read(personnel_id, world_tick=world_tick)
    if not readiness.eligible:
        raise PermissionError(
            "BP16 NPC task assignment blocked by authoritative BP06/BP08 readiness: "
            f"personnel={readiness.personnel_state}; "
            f"npc_career_active={readiness.npc_career_active}; "
            f"player_bound={readiness.player_bound}; roster={readiness.roster_state}"
        )
    return readiness
