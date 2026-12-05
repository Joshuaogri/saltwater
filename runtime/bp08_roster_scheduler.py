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

    def __call__(self, schedule, *, world_tick: int) -> ScheduleExecutionResult:
        if schedule.owner_domain != "police" or schedule.subject_ref != "bp08-roster-planner":
            return ScheduleExecutionResult(
                False, error_code="bp08_roster_schedule_mismatch",
                retry_after_tick=world_tick + 1,
            )

        published: list[str] = []
        waiting: list[str] = []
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
                        SELECT roster_plan_id,shift_instance_id,coverage_slot_id,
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

            self.last_published = tuple(published)
            self.last_waiting = tuple(waiting)
            self.last_shortfalls = tuple(shortfalls)
            return ScheduleExecutionResult(True)
        except Exception:
            self.last_published = ()
            self.last_waiting = ()
            self.last_shortfalls = ()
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
