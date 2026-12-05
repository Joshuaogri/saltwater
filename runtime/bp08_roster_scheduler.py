"""BP08 automatic NPC roster planning on the shared BP37 scheduler."""
from __future__ import annotations

from typing import Any, Callable

from runtime.scheduling import ScheduleDefinition, ScheduleExecutionResult, TickScheduler


class BP08RosterPlanScheduleHandler:
    """Progress due NPC roster plans through authorisation, allocation and publication."""

    def __init__(
        self,
        connect: Callable[[], Any],
        *,
        max_plans_per_tick: int = 10,
    ):
        if not callable(connect):
            raise TypeError("connect must be callable")
        if type(max_plans_per_tick) is not int or not 1 <= max_plans_per_tick <= 100:
            raise ValueError("max_plans_per_tick must be between 1 and 100")
        self._connect = connect
        self._limit = max_plans_per_tick
        self.last_published: tuple[str, ...] = ()
        self.last_waiting: tuple[str, ...] = ()
        self.last_shortfalls: tuple[tuple[Any, ...], ...] = ()
        self.last_repaired_assignments: tuple[str, ...] = ()

    def __call__(self, schedule, *, world_tick: int) -> ScheduleExecutionResult:
        if schedule.owner_domain != "police" or schedule.subject_ref != "bp08-roster-planner":
            return ScheduleExecutionResult(
                False, error_code="bp08_roster_schedule_mismatch",
                retry_after_tick=world_tick + 1,
            )

        published: list[str] = []
        waiting: list[str] = []
        repaired: list[str] = []
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT p.roster_plan_id, p.unit_id
                        FROM sw_police.duty_roster_plan p
                        WHERE p.lifecycle_state IN ('draft','awaiting_authorisation','authorised')
                          AND EXISTS (
                            SELECT 1 FROM sw_police.duty_shift_instance s
                            WHERE s.roster_plan_id=p.roster_plan_id
                              AND s.shift_state='planned' AND s.end_tick>%s
                          )
                          AND NOT EXISTS (
                            SELECT 1 FROM sw_police.duty_shift_instance s
                            WHERE s.roster_plan_id=p.roster_plan_id
                              AND s.shift_state='planned'
                              AND NOT EXISTS (
                                SELECT 1 FROM sw_police.duty_roster_coverage_slot c
                                WHERE c.shift_instance_id=s.shift_instance_id
                              )
                          )
                        ORDER BY p.effective_from_tick,p.plan_ref
                        LIMIT %s
                        """,
                        (world_tick, self._limit),
                    )
                    plans = cur.fetchall()

                    for plan_id, unit_id in plans:
                        cur.execute(
                            """
                            SELECT
                              COALESCE(substantive_holder_personnel_id,
                                       acting_command_holder_personnel_id) AS actor_personnel_id,
                              CASE
                                WHEN substantive_holder_personnel_id IS NOT NULL
                                  THEN substantive_position_appointment_id::text
                                ELSE acting_command_authority_ref
                              END AS authority_ref
                            FROM sw_police.unit_command_roles_at_tick(%s)
                            WHERE unit_id=%s
                              AND (substantive_holder_personnel_id IS NOT NULL
                                   OR acting_command_holder_personnel_id IS NOT NULL)
                            ORDER BY CASE command_role_code
                              WHEN 'BRANCH_HEAD' THEN 0 ELSE 1 END,
                              command_role_code
                            LIMIT 1
                            """,
                            (world_tick, unit_id),
                        )
                        authority = cur.fetchone()
                        if not authority or not authority[0] or not authority[1]:
                            waiting.append(str(plan_id))
                            continue

                        actor_id, authority_ref = authority
                        source_ref = f"saltwater:bp08:roster:{plan_id}"
                        idempotency_key = f"saltwater:bp08:roster:{plan_id}"
                        cur.execute(
                            """
                            SELECT sw_police.publish_duty_roster_plan_automatically(
                              %s,%s,%s,%s,%s
                            )
                            """,
                            (plan_id, actor_id, authority_ref, source_ref, idempotency_key),
                        )
                        outcome = cur.fetchone()[0]
                        if outcome is None:
                            waiting.append(str(plan_id))
                        else:
                            published.append(str(outcome))

                    # Keep the authoritative shortfall projection visible to the
                    # Director after plan progression. It reports only requirements
                    # already recorded in BP08; it never manufactures missing slots.
                    cur.execute(
                        """
                        SELECT roster_plan_id,plan_state,unit_id,
                               shift_instance_id,coverage_slot_id,
                               required_count,assigned_count,
                               eligible_npc_assigned_count,shortfall_count,coverage_state
                        FROM sw_police.roster_coverage_shortfalls_at_tick(%s)
                        WHERE shortfall_count>0
                        ORDER BY shift_start_tick,plan_ref,slot_ref
                        LIMIT %s
                        """,
                        (world_tick, self._limit * 20),
                    )
                    shortfalls = cur.fetchall()

                    # Published rosters may lose coverage after publication. Fill
                    # only already-defined vacancies, through the existing BP08
                    # controlled assignment writer; never replace or release staff.
                    for (
                        plan_id, plan_state, unit_id, shift_id, slot_id,
                        required_count, assigned_count, _eligible, shortfall_count, _coverage_state,
                    ) in shortfalls:
                        # Only fill genuinely empty assignment records. An existing
                        # but ineligible assignment needs the audited release/cancel
                        # lifecycle, never an over-capacity replacement attempt.
                        if plan_state != "published" or shortfall_count <= 0:
                            continue
                        cur.execute(
                            """
                            SELECT
                              COALESCE(substantive_holder_personnel_id,
                                       acting_command_holder_personnel_id),
                              CASE
                                WHEN substantive_holder_personnel_id IS NOT NULL
                                  THEN substantive_position_appointment_id::text
                                ELSE acting_command_authority_ref
                              END
                            FROM sw_police.unit_command_roles_at_tick(%s)
                            WHERE unit_id=%s
                              AND (substantive_holder_personnel_id IS NOT NULL
                                   OR acting_command_holder_personnel_id IS NOT NULL)
                            ORDER BY CASE command_role_code
                              WHEN 'BRANCH_HEAD' THEN 0 ELSE 1 END,
                              command_role_code
                            LIMIT 1
                            """,
                            (world_tick, unit_id),
                        )
                        authority = cur.fetchone()
                        if not authority or not authority[0] or not authority[1]:
                            continue
                        actor_id, authority_ref = authority

                        # Reconcile assigned NPCs whose current authoritative
                        # eligibility has failed. Preserve their history through
                        # BP08's audited cancellation/release writer before refill.
                        cur.execute(
                            """
                            SELECT a.roster_assignment_id,a.personnel_id,
                                   CASE
                                     WHEN p.service_status IS DISTINCT FROM 'active'
                                       THEN 'personnel is no longer active'
                                     WHEN player_binding.person_id IS NOT NULL
                                       THEN 'personnel is now player-bound'
                                     WHEN career.personnel_id IS NULL
                                       THEN 'NPC career is no longer active'
                                     WHEN eligibility.eligibility_state IS DISTINCT FROM
                                          'eligible_for_controlled_assignment_only'
                                       THEN 'full-shift BP08/BP33 eligibility no longer passes'
                                   END AS closure_reason
                            FROM sw_police.duty_roster_assignment a
                            JOIN sw_police.personnel p
                              ON p.personnel_id=a.personnel_id
                            LEFT JOIN sw_player.identity_binding player_binding
                              ON player_binding.person_id=p.person_id
                            LEFT JOIN sw_police.career_episode career
                              ON career.personnel_id=a.personnel_id
                             AND career.player_id IS NULL
                             AND career.career_status='active'
                            LEFT JOIN sw_police.roster_slot_eligibility_at_tick(%s) eligibility
                              ON eligibility.shift_instance_id=a.shift_instance_id
                             AND eligibility.coverage_slot_id=a.coverage_slot_id
                             AND eligibility.personnel_id=a.personnel_id
                            WHERE a.shift_instance_id=%s
                              AND a.coverage_slot_id=%s
                              AND a.assignment_state='assigned'
                              AND (
                                p.service_status IS DISTINCT FROM 'active'
                                OR player_binding.person_id IS NOT NULL
                                OR career.personnel_id IS NULL
                                OR eligibility.eligibility_state IS DISTINCT FROM
                                   'eligible_for_controlled_assignment_only'
                              )
                            ORDER BY a.personnel_id,a.roster_assignment_id
                            """,
                            (world_tick, shift_id, slot_id),
                        )
                        invalid_assignments = cur.fetchall()
                        for assignment_id, _personnel_id, closure_reason in invalid_assignments:
                            # Shift start is read from the authoritative shift record.
                            cur.execute(
                                "SELECT start_tick FROM sw_police.duty_shift_instance WHERE shift_instance_id=%s",
                                (shift_id,),
                            )
                            shift_start = cur.fetchone()[0]
                            action = "cancel" if world_tick < shift_start else "release"
                            closure_source = f"saltwater:bp08:roster-ineligible:{assignment_id}"
                            closure_key = f"saltwater:bp08:roster-ineligible:{assignment_id}:{world_tick}"
                            cur.execute(
                                """
                                SELECT sw_police.close_npc_roster_assignment(
                                  %s,%s,%s,%s,%s,%s,%s
                                )
                                """,
                                (
                                    assignment_id, action, actor_id, authority_ref,
                                    closure_reason or "NPC no longer passes roster eligibility",
                                    closure_source, closure_key,
                                ),
                            )
                            cur.fetchone()

                        cur.execute(
                            """
                            SELECT count(*)
                            FROM sw_police.duty_roster_assignment
                            WHERE shift_instance_id=%s
                              AND coverage_slot_id=%s
                              AND assignment_state='assigned'
                              AND effective_from_tick<=(
                                SELECT start_tick FROM sw_police.duty_shift_instance
                                WHERE shift_instance_id=%s
                              )
                              AND effective_to_tick>=(
                                SELECT end_tick FROM sw_police.duty_shift_instance
                                WHERE shift_instance_id=%s
                              )
                            """,
                            (shift_id, slot_id, shift_id, shift_id),
                        )
                        assigned_now = int(cur.fetchone()[0])
                        vacant_count = max(int(required_count) - assigned_now, 0)
                        if vacant_count <= 0:
                            continue

                        cur.execute(
                            """
                            SELECT c.personnel_id
                            FROM sw_police.roster_slot_npc_candidates_at_tick(%s) c
                            JOIN sw_police.roster_slot_eligibility_at_tick(%s) e
                              ON e.shift_instance_id=c.shift_instance_id
                             AND e.coverage_slot_id=c.coverage_slot_id
                             AND e.personnel_id=c.personnel_id
                            JOIN sw_police.personnel p
                              ON p.personnel_id=c.personnel_id
                             AND p.service_status='active'
                            JOIN sw_police.career_episode ce
                              ON ce.personnel_id=c.personnel_id
                             AND ce.player_id IS NULL
                             AND ce.career_status='active'
                            WHERE c.shift_instance_id=%s
                              AND c.coverage_slot_id=%s
                              AND e.eligibility_state='eligible_for_controlled_assignment_only'
                              AND NOT EXISTS (
                                SELECT 1 FROM sw_player.identity_binding b
                                WHERE b.person_id=p.person_id
                              )
                              AND NOT EXISTS (
                                SELECT 1 FROM sw_police.duty_roster_assignment a
                                JOIN sw_police.duty_shift_instance target_shift
                                  ON target_shift.shift_instance_id=c.shift_instance_id
                                WHERE a.personnel_id=c.personnel_id
                                  AND a.assignment_state='assigned'
                                  AND a.effective_from_tick<target_shift.end_tick
                                  AND a.effective_to_tick>target_shift.start_tick
                              )
                              AND NOT EXISTS (
                                SELECT 1 FROM sw_police.duty_roster_assignment prior_slot
                                WHERE prior_slot.shift_instance_id=c.shift_instance_id
                                  AND prior_slot.coverage_slot_id=c.coverage_slot_id
                                  AND prior_slot.personnel_id=c.personnel_id
                              )
                            ORDER BY c.rank_order,c.personnel_id
                            LIMIT %s
                            """,
                            (world_tick, world_tick, shift_id, slot_id, vacant_count),
                        )
                        candidates = cur.fetchall()
                        for (personnel_id,) in candidates:
                            source_ref = (
                                f"saltwater:bp08:roster-repair:{shift_id}:"
                                f"{slot_id}:{personnel_id}"
                            )
                            idempotency_key = source_ref
                            cur.execute(
                                """
                                SELECT sw_police.assign_npc_to_roster_slot(
                                  %s,%s,%s,%s,%s,%s,%s,%s
                                )
                                """,
                                (
                                    shift_id, slot_id, personnel_id, actor_id,
                                    authority_ref,
                                    "Director fills an existing published roster vacancy",
                                    source_ref, idempotency_key,
                                ),
                            )
                            assignment = cur.fetchone()
                            if assignment and assignment[0]:
                                repaired.append(str(assignment[0]))

            self.last_published = tuple(published)
            self.last_waiting = tuple(waiting)
            self.last_shortfalls = tuple(shortfalls)
            self.last_repaired_assignments = tuple(repaired)
            return ScheduleExecutionResult(True)
        except Exception:
            self.last_published = ()
            self.last_waiting = ()
            self.last_shortfalls = ()
            self.last_repaired_assignments = ()
            raise


def register_bp08_roster_plan_schedule(
    scheduler: TickScheduler,
    connect: Callable[[], Any],
    *,
    interval_ticks: int = 1,
    max_plans_per_tick: int = 10,
) -> tuple[int, BP08RosterPlanScheduleHandler]:
    if not isinstance(scheduler, TickScheduler):
        raise TypeError("scheduler must be a TickScheduler")
    if type(interval_ticks) is not int or interval_ticks < 1:
        raise ValueError("interval_ticks must be positive")
    handler = BP08RosterPlanScheduleHandler(
        connect, max_plans_per_tick=max_plans_per_tick
    )
    scheduler.register_subject_handler("police", "bp08-roster-planner", handler)
    schedule_id = scheduler.register(ScheduleDefinition(
        owner_domain="police",
        subject_ref="bp08-roster-planner",
        due_tick=scheduler.kernel.status().world_tick + interval_ticks,
        idempotency_key="saltwater:bp08-roster-planner:recurring-v1",
        interval_ticks=interval_ticks,
        priority=80,
    ))
    return schedule_id, handler
