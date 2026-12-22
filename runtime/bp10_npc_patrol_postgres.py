"""Concrete BP08/BP09/BP32/BP33/BP37-backed NPC patrol scheduling adapters."""
from __future__ import annotations

from typing import Any, Callable
from uuid import NAMESPACE_URL, uuid5

from runtime.bp10_npc_patrol import PatrolOpportunity


class NPCPatrolPersistenceError(RuntimeError):
    """Authoritative NPC patrol input or durable activity persistence failed."""


class PostgresNPCPatrolInputReader:
    """Select one eligible NPC deployment and its active BP10 coverage beats.

    Eligibility is re-read at the scheduled world tick from BP08 deployment,
    membership and roster assignment; BP33 verified attendance; BP06 service;
    BP08 capability/qualification readiness; BP09 resource readiness; and BP37.
    Route feasibility is an injected deterministic BP02 graph check. Without
    that check, no opportunity is offered.
    """

    _ELIGIBLE_SQL = """
        SELECT
          d.deployment_id, d.unit_id, d.location_ref, d.authority_ref,
          m.personnel_id, p.person_id,
          u.dispatch_eligible, r.resources_ready, u.unit_type_code,
          up.capability_codes
        FROM sw_police.unit_deployment d
        JOIN sw_police.unit_deployment_member dm
          ON dm.deployment_id=d.deployment_id
         AND dm.assigned_tick<=%s
         AND (dm.released_tick IS NULL OR dm.released_tick>%s)
        JOIN sw_police.unit_membership m
          ON m.membership_id=dm.membership_id
         AND m.effective_from_tick<=%s
         AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=%s)
         AND (m.actual_end_tick IS NULL OR m.actual_end_tick>%s)
        JOIN sw_police.personnel_service_current p
          ON p.personnel_id=m.personnel_id
         AND p.service_state IN ('active','probationary')
        JOIN sw_police.career_episode ce
          ON ce.personnel_id=m.personnel_id
         AND ce.player_id IS NULL AND ce.career_status='active'
        JOIN sw_police.unit_readiness u ON u.unit_id=d.unit_id
        JOIN sw_police.unit_profile up ON up.unit_id=d.unit_id
        JOIN sw_police.unit_resource_readiness r ON r.unit_id=d.unit_id
        JOIN LATERAL sw_police.roster_assignment_attendance_at_tick(%s) att
          ON att.personnel_id=m.personnel_id
         AND att.unit_id=d.unit_id
         AND att.assignment_state='assigned'
         AND att.attendance_evidence_state='verified_presence'
         AND att.assignment_from_tick<=%s
         AND (att.assignment_to_tick IS NULL OR att.assignment_to_tick>%s)
        LEFT JOIN sw_player.identity_binding player_binding
          ON player_binding.person_id=p.person_id
        WHERE d.status='active'
          AND d.start_tick<=%s
          AND (d.actual_end_tick IS NULL OR d.actual_end_tick>%s)
          AND m.unit_id=d.unit_id
          AND m.membership_type IN ('primary','attachment','temporary_task_group')
          AND player_binding.person_id IS NULL
          AND u.dispatch_eligible IS TRUE
          AND r.resources_ready IS TRUE
          AND NOT EXISTS (
            SELECT 1
            FROM sw_police.unit_capability_qualification_requirement req
            WHERE req.unit_id=d.unit_id
              AND req.capability_code=CASE u.unit_type_code
                WHEN 'general_patrol' THEN 'patrol'
                WHEN 'traffic_road_policing' THEN 'traffic'
                WHEN 'public_order_events' THEN 'public_order'
                ELSE NULL END
              AND req.effective_from_tick<=%s
              AND (req.effective_to_tick IS NULL OR req.effective_to_tick>=%s)
              AND NOT EXISTS (
                SELECT 1 FROM sw_police.personnel_qualification_current pq
                WHERE pq.personnel_id=m.personnel_id
                  AND pq.qualification_ref=req.qualification_ref
                  AND pq.verification_status='verified'
                  AND pq.currently_valid
              )
          )
          AND NOT EXISTS (
            SELECT 1 FROM sw_police.field_activity fa
            WHERE fa.deployment_id=d.deployment_id
              AND fa.status IN ('en_route','on_scene','paused')
          )
        ORDER BY d.start_tick,d.deployment_id,m.personnel_id
        LIMIT 1
    """

    _BEATS_SQL = """
        SELECT cp.plan_id, pb.beat_id, b.beat_code, b.priority_band,
               pb.checkpoint_refs, pb.coverage_objective
        FROM sw_police.patrol_coverage_plan cp
        JOIN sw_police.patrol_coverage_plan_beat pb USING(plan_id)
        JOIN sw_police.patrol_beat b USING(beat_id)
        WHERE cp.deployment_id=%s
          AND cp.plan_state='active'
          AND cp.effective_from_tick<=%s
          AND (cp.effective_to_tick IS NULL OR cp.effective_to_tick>%s)
          AND b.beat_state='active'
          AND b.effective_from_tick<=%s
          AND (b.effective_to_tick IS NULL OR b.effective_to_tick>%s)
        ORDER BY pb.target_order,pb.beat_id
    """

    def __init__(
        self,
        connect: Callable[[], Any],
        route_feasibility: Callable[[str, tuple[str, ...], int], bool],
    ):
        if not callable(connect) or not callable(route_feasibility):
            raise TypeError("trusted connect and deterministic route_feasibility are required")
        self._connect = connect
        self._route_feasibility = route_feasibility
        self._authorize_bp42: Callable[[str, str, str], bool] | None = None
        self.last_context: dict[str, dict] = {}

    def bind_bp42(self, authorize: Callable[[str, str, str], bool]) -> None:
        if not callable(authorize):
            raise TypeError("a trusted BP42 NPC Director authorizer is required")
        self._authorize_bp42 = authorize

    def _require_bp42(self, action: str, resource: str, purpose: str = "simulation_cycle") -> None:
        if self._authorize_bp42 is None:
            raise NPCPatrolPersistenceError("BP42 NPC Director authorization is not connected.")
        if self._authorize_bp42(action, resource, purpose) is not True:
            raise NPCPatrolPersistenceError("BP42 NPC Director authorization denied.")

    @staticmethod
    def _resource(kind: str, value: Any) -> str:
        text = str(value).strip()
        return text if text.startswith(f"{kind}:") else f"{kind}:{text}"

    def __call__(self, world_tick: int) -> dict:
        if type(world_tick) is not int or world_tick < 0:
            raise ValueError("world_tick must be a non-negative integer")
        self.last_context = {}
        try:
            self._require_bp42("npc.act", "npc/simulation/patrol_input")
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute("SELECT to_regclass('sw_police.unit_deployment') IS NOT NULL")
                    if not cur.fetchone()[0]:
                        # No BP08 deployment relation means there can be no
                        # authoritative deployed patrol opportunity in this runtime.
                        return {
                            "opportunities": [], "officer_present": False,
                            "officer_qualified": False, "unit_available": False,
                            "resources_ready": False, "known_information_refs": (),
                            "availability": "unavailable",
                        }
                    cur.execute(self._ELIGIBLE_SQL, (world_tick,)*12)
                    officer = cur.fetchone()
                    if officer is None:
                        return {
                            "opportunities": [], "officer_present": False,
                            "officer_qualified": False, "unit_available": False,
                            "resources_ready": False, "known_information_refs": (),
                        }
                    deployment_id, unit_id, location_ref, authority_ref, personnel_id, person_id, qualified, resources_ready, unit_type_code, capability_codes = officer
                    for kind, value in (
                        ("deployment", deployment_id), ("unit", unit_id),
                        ("unit-resource", unit_id), ("personnel", personnel_id),
                        ("person", person_id), ("location", location_ref),
                        ("authority", authority_ref),
                    ):
                        if value is not None:
                            self._require_bp42("read", self._resource(kind, value), "npc_patrol_input")
                    for capability in capability_codes or ():
                        self._require_bp42("read", self._resource("capability", capability), "npc_patrol_input")
                    if not location_ref:
                        return {
                            "opportunities": [], "officer_present": True,
                            "officer_qualified": bool(qualified), "unit_available": False,
                            "resources_ready": bool(resources_ready), "known_information_refs": (),
                        }
                    cur.execute(self._BEATS_SQL, (deployment_id, world_tick, world_tick, world_tick, world_tick))
                    beat_rows = cur.fetchall()
            for plan_id, beat_id, *_ in beat_rows:
                self._require_bp42("read", self._resource("coverage-plan", plan_id), "npc_patrol_input")
                self._require_bp42("read", self._resource("beat", beat_id), "npc_patrol_input")
            opportunities = []
            patrol_capability = {
                "general_patrol": "patrol",
                "traffic_road_policing": "traffic",
                "public_order_events": "public_order",
            }.get(unit_type_code)
            if patrol_capability is None or patrol_capability not in (capability_codes or ()):
                return {
                    "opportunities": [], "officer_present": True,
                    "officer_qualified": False, "unit_available": False,
                    "resources_ready": bool(resources_ready), "known_information_refs": (),
                }
            priority_values = {"routine": 1, "elevated": 2, "high": 3, "time_limited": 4}
            for plan_id, beat_id, beat_code, priority_band, checkpoint_refs, objective in beat_rows:
                checkpoints = tuple(checkpoint_refs or ())
                feasible = bool(checkpoints) and self._route_feasibility(
                    location_ref, checkpoints, world_tick, unit_type_code
                )
                beat_ref = str(beat_id)
                if feasible:
                    self.last_context[beat_ref] = {
                        "deployment_id": deployment_id,
                        "unit_id": unit_id,
                        "unit_type_code": unit_type_code,
                        "location_ref": location_ref,
                        "authority_ref": authority_ref,
                        "personnel_id": personnel_id,
                        "person_id": person_id,
                        "plan_id": plan_id,
                        "beat_id": beat_id,
                        "beat_code": beat_code,
                        "objective": objective,
                    }
                opportunities.append(PatrolOpportunity(
                    beat_ref=beat_ref,
                    priority=priority_values.get(priority_band, 1),
                    coverage_deficit=0.0,
                    known_demand=0.0,
                    estimated_workload=0.0,
                    route_feasible=feasible,
                    active_commitment=False,
                    required_capabilities=frozenset({patrol_capability}),
                ))
            return {
                "opportunities": opportunities,
                "officer_present": True,
                "officer_qualified": bool(qualified),
                "unit_available": True,
                "resources_ready": bool(resources_ready),
                "known_information_refs": (),
                "available_capabilities": (patrol_capability,),
                "workload_limit": 1.0,
            }
        except NPCPatrolPersistenceError:
            raise
        except Exception as exc:
            if isinstance(exc, (TypeError, ValueError)):
                raise
            raise NPCPatrolPersistenceError(
                "Authoritative NPC patrol eligibility could not be read."
            ) from exc


class PostgresNPCPatrolActivityExecutor:
    """Start the patrol through BP10's canonical durable SQL command.

    The scheduler is a trusted internal actor. The database command still
    verifies the NPC is an active member of the active deployment and meets
    the minimum-crew gate. No player credential or player identity is used.
    """

    def __init__(self, connect: Callable[[], Any], input_reader: PostgresNPCPatrolInputReader):
        if not callable(connect) or not isinstance(input_reader, PostgresNPCPatrolInputReader):
            raise TypeError("trusted connect and authoritative input_reader are required")
        self._connect = connect
        self._reader = input_reader

    def __call__(self, decision, *, world_tick: int, idempotency_key: str) -> dict:
        if not isinstance(idempotency_key, str) or not idempotency_key.strip():
            raise ValueError("idempotency_key is required")
        self._reader._require_bp42("npc.act", "npc/simulation/patrol_execute")
        context = self._reader.last_context.get(decision.beat_ref)
        if context is None:
            raise NPCPatrolPersistenceError("The selected beat has no current authoritative NPC context.")
        activity_id = uuid5(NAMESPACE_URL, idempotency_key)
        actor_ref = f"officer-person:{context['person_id']}"
        source_ref = f"bp10:npc-patrol:{context['beat_id']}:{world_tick}"
        reason = f"NPC patrol of {context['beat_code']}: {context['objective']}"
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    # Re-read the complete BP08/BP09/BP33/BP37 eligibility
                    # snapshot in the same transaction as the durable writer.
                    cur.execute(self._reader._ELIGIBLE_SQL, (world_tick,)*12)
                    current = cur.fetchone()
                    if (
                        current is None
                        or current[0] != context["deployment_id"]
                        or current[4] != context["personnel_id"]
                        or current[5] != context["person_id"]
                        or current[6] is not True
                        or current[7] is not True
                    ):
                        raise NPCPatrolPersistenceError(
                            "NPC attendance, assignment, qualification, deployment or resource readiness changed."
                        )
                    for kind, value in (
                        ("deployment", current[0]), ("unit", current[1]),
                        ("unit-resource", current[1]), ("location", current[2]),
                        ("authority", current[3]), ("personnel", current[4]),
                        ("person", current[5]),
                    ):
                        if value is not None:
                            self._reader._require_bp42(
                                "read", self._reader._resource(kind, value), "npc_patrol_input"
                            )
                    cur.execute(
                        """SELECT field_activity_id,status,event_id
                           FROM sw_police.start_field_activity(
                             %s,%s,'directed_patrol',%s,%s,%s,%s,%s,%s
                           )""",
                        (
                            activity_id, context["deployment_id"], actor_ref,
                            context["location_ref"], reason[:500], source_ref,
                            idempotency_key, world_tick,
                        ),
                    )
                    row = cur.fetchone()
            if not row or row[0] != activity_id or row[1] != "en_route" or type(row[2]) is not int:
                raise NPCPatrolPersistenceError("BP10 durable NPC patrol writer returned an invalid result.")
            return {
                "accepted": True,
                "field_activity_id": str(activity_id),
                "deployment_id": str(context["deployment_id"]),
                "npc_personnel_id": str(context["personnel_id"]),
                "beat_id": str(context["beat_id"]),
                "event_id": row[2],
            }
        except NPCPatrolPersistenceError:
            raise
        except Exception as exc:
            raise NPCPatrolPersistenceError(
                "The authorised BP10 NPC patrol activity was not durably accepted."
            ) from exc
