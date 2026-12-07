"""Durable NPC unit selection and dispatch assignment over canonical BP08 records."""
from __future__ import annotations

from typing import Any, Callable
from uuid import UUID

from runtime.security import PrincipalKind


class DispatchAssignmentError(RuntimeError):
    """No valid canonical unit/crew assignment could be made."""


class PostgresAutomaticDispatchAssignmentService:
    """Choose a ready unit and eligible NPC crew, then use the authorised BP11 writer.

    Selection is read-only. The controlled deployment writer remains responsible
    for the atomic final eligibility, conflict and idempotency checks.
    """

    _ACTIVE_DEPLOYMENT_STATES = (
        "authorised", "issued", "acknowledged", "mobilising", "active", "paused"
    )

    def __init__(
        self,
        connect: Callable[[], Any],
        authorization: Any,
        principal_id: UUID,
        creation_service: Any,
        route_feasibility: Callable[..., bool],
        *,
        principal_kind: PrincipalKind = PrincipalKind.OFFICER,
    ):
        if not callable(connect):
            raise TypeError("connect must be a trusted connection factory")
        if not callable(getattr(authorization, "decide", None)):
            raise TypeError("authorization must provide decide")
        if not isinstance(principal_id, UUID):
            raise TypeError("principal_id must be a UUID")
        if not callable(getattr(creation_service, "create", None)):
            raise TypeError("creation_service must provide create")
        if not callable(route_feasibility):
            raise TypeError("route_feasibility must use the authoritative BP02/BP10 route provider")
        self._connect = connect
        self._authorization = authorization
        self._principal_id = principal_id
        self._creation_service = creation_service
        if principal_kind not in {PrincipalKind.OFFICER, PrincipalKind.SERVICE}:
            raise ValueError("dispatch principal must be an officer or trusted service")
        self._principal_kind = principal_kind
        self._route_feasibility = route_feasibility

    @staticmethod
    def _required_domain(category_code: str) -> str:
        code = (category_code or "").casefold().replace("-", "_").replace(" ", "_")
        if code in {"traffic", "road_traffic", "vehicle_collision", "road_collision"}:
            return "traffic"
        if code in {"public_order", "event", "demonstration", "crowd_disorder"}:
            return "public_order"
        if code in {"investigation", "fraud", "homicide", "serious_crime"}:
            return "investigations"
        return "general_patrol"

    _CAPABILITY_BY_CATEGORY = {
        "traffic": "traffic", "road_traffic": "traffic",
        "vehicle_collision": "collision_response", "road_collision": "collision_response",
        "public_order": "public_order", "event": "event_support",
        "demonstration": "public_order", "crowd_disorder": "public_order",
        "fraud": "fraud", "financial_crime": "fraud",
        "homicide": "major_crime", "serious_crime": "major_crime",
        "maritime": "maritime_crime", "cargo_theft": "cargo_theft",
        "shipping_fraud": "shipping_fraud",
        # Explicitly classified first-response categories. Unknown values
        # must not silently inherit general-patrol authority.
        "burglary": "patrol",
        "officer_distress": "patrol", "officer_in_distress": "patrol",
        "officer_emergency": "patrol", "officer_assistance": "patrol",
    }

    @classmethod
    def _required_capability(cls, category_code: str) -> str | None:
        code = (category_code or "").casefold().replace("-", "_").replace(" ", "_")
        return cls._CAPABILITY_BY_CATEGORY.get(code)

    @classmethod
    def supported_category_codes(cls) -> tuple[str, ...]:
        """Return only categories with explicit capability mappings."""
        return tuple(sorted(cls._CAPABILITY_BY_CATEGORY))

    @staticmethod
    def _as_uuid(value: Any) -> UUID:
        return value if isinstance(value, UUID) else UUID(str(value))

    def assign(
        self, credential: str, incident_id: int, *,
        assignment_slot: int = 1, excluded_unit_ids: tuple[str, ...] = (),
    ) -> dict:
        if not isinstance(credential, str) or not credential:
            raise ValueError("A trusted dispatcher credential is required.")
        if type(incident_id) is not int or incident_id < 1:
            raise ValueError("A positive incident ID is required.")
        if type(assignment_slot) is not int or not 1 <= assignment_slot <= 10:
            raise ValueError("assignment_slot must be between 1 and 10")
        if not isinstance(excluded_unit_ids, tuple) or any(
            not isinstance(unit_id, str) or not unit_id.strip() for unit_id in excluded_unit_ids
        ):
            raise ValueError("excluded_unit_ids must be a tuple of canonical unit IDs")

        decision = self._authorization.decide(
            credential,
            action="bp11.dispatch.create",
            resource=f"dispatch-incident:{incident_id}",
            purpose="police_workflow",
            expected_principal_id=self._principal_id,
            expected_principal_kind=self._principal_kind,
        )
        if not decision.allowed:
            raise PermissionError("Access denied.")
        if self._principal_kind == PrincipalKind.OFFICER and (
            type(decision.active_person_id) is not int or decision.active_person_id < 1
        ):
            raise PermissionError("Access denied.")

        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT world_tick FROM sw_runtime.state WHERE singleton=1"
                    )
                    tick_row = cur.fetchone()
                    if tick_row is None or type(tick_row[0]) is not int or tick_row[0] < 0:
                        raise DispatchAssignmentError("The current simulation tick is unavailable.")
                    effective_tick = tick_row[0]
                    cur.execute(
                        """
                        SELECT count(*)::integer
                        FROM sw_police.patrol_coverage_plan p
                        WHERE p.plan_state='active'
                          AND p.effective_from_tick<=%s
                          AND (p.effective_to_tick IS NULL OR p.effective_to_tick>= %s)
                        """,
                        (effective_tick, effective_tick),
                    )
                    coverage_row = cur.fetchone()
                    if coverage_row is None or type(coverage_row[0]) is not int or coverage_row[0] < 0:
                        raise DispatchAssignmentError("BP10 patrol coverage impact is unavailable.")
                    active_coverage_plans = coverage_row[0]
                    cur.execute(
                        """
                        SELECT i.incident_ref, i.status, i.category_code, i.priority,
                               incident_location.location_ref,
                               incident_location.confidence,
                               incident_location.location_role,
                               incident_location.location_type,
                               incident_location.source_ref
                        FROM sw_incident.incident i
                        LEFT JOIN LATERAL (
                          SELECT il.location_ref,il.confidence,il.location_role,
                                 il.location_type,il.source_ref
                          FROM sw_incident.incident_location il
                          WHERE il.incident_id=i.incident_id
                            AND il.location_role IN ('primary','last_known')
                            AND il.confidence IN ('high','medium','low')
                            AND il.location_ref IS NOT NULL
                            AND il.effective_tick<=%s
                          ORDER BY CASE WHEN il.location_role='primary' THEN 0 ELSE 1 END,
                                   il.effective_tick DESC,il.incident_location_id DESC
                          LIMIT 1
                        ) incident_location ON true
                        WHERE i.incident_id=%s
                        """,
                        (effective_tick, incident_id),
                    )
                    incident = cur.fetchone()
                    if incident is None:
                        raise LookupError("Incident was not found.")
                    incident_ref, incident_status, category_code, priority, incident_location_ref = incident[:5]
                    incident_location_confidence = incident[5] if len(incident) > 5 else "high"
                    incident_location_role = incident[6] if len(incident) > 6 else "primary"
                    incident_location_type = incident[7] if len(incident) > 7 else "canonical_spatial"
                    incident_location_source_ref = incident[8] if len(incident) > 8 else "legacy-test-fixture"
                    if incident_location_confidence not in {"high", "medium", "low"}:
                        incident_location_ref = None

                    idempotency_key = (
                        f"dispatch:{incident_ref}" if assignment_slot == 1
                        else f"dispatch:{incident_ref}:additional:{assignment_slot}"
                    )
                    cur.execute(
                        """
                        SELECT d.deployment_id, d.unit_id, d.task_capability_code, d.objective, d.priority,
                               d.authority_ref, d.source_ref, d.start_tick
                        FROM sw_police.unit_deployment d
                        WHERE d.idempotency_key=%s
                        """,
                        (idempotency_key,),
                    )
                    existing = cur.fetchone()
                    if existing is not None:
                        deployment_id, unit_id, capability_code, objective, existing_priority, authority_ref, source_ref, start_tick = existing
                        if not capability_code:
                            raise DispatchAssignmentError(
                                "The existing dispatch has no recorded task capability."
                            )
                        cur.execute(
                            """
                            SELECT membership_id
                            FROM sw_police.unit_deployment_member
                            WHERE deployment_id=(
                              SELECT deployment_id FROM sw_police.unit_deployment
                              WHERE idempotency_key=%s
                            )
                            ORDER BY membership_id
                            """,
                            (idempotency_key,),
                        )
                        memberships = [self._as_uuid(row[0]) for row in cur.fetchall()]
                        cur.execute(
                            "SELECT evidence FROM sw_police.dispatch_route_assessment WHERE deployment_id=%s ORDER BY effective_tick DESC,recorded_at DESC,assessment_id DESC LIMIT 1",
                            (deployment_id,),
                        )
                        route_row = cur.fetchone()
                        if route_row is None or not isinstance(route_row[0], dict):
                            raise DispatchAssignmentError(
                                "The existing dispatch has no durable BP02/BP10 route assessment."
                            )
                        if not memberships:
                            raise DispatchAssignmentError(
                                "The existing dispatch has no recorded crew membership."
                            )
                        selected = {
                            "unit_id": unit_id,
                            "capability_code": capability_code,
                            "membership_ids": memberships,
                            "objective": objective,
                            "priority": int(existing_priority),
                            "authority_ref": authority_ref,
                            "source_ref": source_ref,
                            "effective_tick": effective_tick,
                            "functional_domain": None,
                            "route_evidence": {
                                **route_row[0],
                                "incident_location_confidence": incident_location_confidence,
                                "incident_location_role": incident_location_role,
                                "incident_location_type": incident_location_type,
                                "incident_location_source_ref": incident_location_source_ref,
                            },
                            "incident_location_confidence": incident_location_confidence,
                            "incident_location_role": incident_location_role,
                            "incident_location_type": incident_location_type,
                            "incident_location_source_ref": incident_location_source_ref,
                        }
                    else:
                        if incident_status not in {"ASSESSED", "ALLOCATED"}:
                            raise DispatchAssignmentError(
                                "Only assessed or allocated incidents can be dispatched."
                            )
                        required_domain = self._required_domain(category_code or "")
                        required_capability = self._required_capability(category_code or "")
                        if required_capability is None:
                            raise DispatchAssignmentError(
                                "Incident category has no configured task capability; dispatch is blocked."
                            )
                        cur.execute(
                            """
                            SELECT u.unit_id, u.unit_type_code, u.functional_domain,
                                   u.capability_codes,u.minimum_crew_size,u.target_crew_size,
                                   (
                                     SELECT e.location_ref
                                     FROM sw_police.unit_status_event e
                                     WHERE e.unit_id=u.unit_id
                                       AND e.effective_tick=runtime.world_tick
                                     ORDER BY e.effective_tick DESC,e.unit_status_event_id DESC
                                     LIMIT 1
                                   ) AS current_location_ref
                            FROM sw_police.unit_profile u
                            JOIN sw_police.unit_readiness r USING(unit_id)
                            CROSS JOIN sw_runtime.state runtime
                            WHERE u.lifecycle_state='active'
                              AND u.dispatchable=true
                              AND r.dispatch_eligible=true
                              AND r.operational_status='available'
                              AND r.resources_ready=true
                              AND runtime.singleton=1
                              -- Never select a unit already committed to a deployment,
                              -- even if its latest unit-status projection is stale.
                              AND NOT EXISTS (
                                SELECT 1
                                FROM sw_police.unit_deployment active_deployment
                                WHERE active_deployment.unit_id=u.unit_id
                                  AND active_deployment.status IN
                                    ('authorised','issued','acknowledged','mobilising','active','paused')
                              )
                              -- An active BP10 coverage plan is an operational commitment;
                              -- dispatch must not silently remove its unit from planned patrol coverage.
                              AND NOT EXISTS (
                                SELECT 1
                                FROM sw_police.patrol_coverage_plan active_coverage
                                JOIN sw_police.unit_deployment coverage_deployment
                                  ON coverage_deployment.deployment_id=active_coverage.deployment_id
                                WHERE coverage_deployment.unit_id=u.unit_id
                                  AND active_coverage.plan_state='active'
                                  AND active_coverage.effective_from_tick<=runtime.world_tick
                                  AND (active_coverage.effective_to_tick IS NULL
                                       OR active_coverage.effective_to_tick>=runtime.world_tick)
                              )
                              AND NOT (u.unit_id = ANY(%s::text[]))
                            ORDER BY u.unit_id
                            """,
                            (list(excluded_unit_ids),),
                        )
                        candidates = cur.fetchall()
                        ranked = []
                        for row in candidates:
                            unit_id, unit_type_code, domain, capabilities, minimum, target, unit_location_ref = row
                            capabilities = set(capabilities or ())
                            # Capability, current physical location and a feasible
                            # BP02/BP10 route are all mandatory. Missing access
                            # evidence never falls back to straight-line distance.
                            if required_capability not in capabilities:
                                continue
                            if not incident_location_ref or not unit_location_ref:
                                continue
                            try:
                                route_feasible = self._route_feasibility(
                                    unit_location_ref, (incident_location_ref,),
                                    world_tick=effective_tick, unit_type_code=unit_type_code,
                                )
                                route_evidence = dict(self._route_feasibility.last_route_evidence)
                            except Exception:
                                route_feasible = False
                                route_evidence = {}
                            if route_feasible is not True or route_evidence.get("feasible") is not True:
                                continue
                            if route_evidence.get("world_tick") != effective_tick:
                                continue
                            route_evidence.update({
                                "incident_location_confidence": incident_location_confidence,
                                "incident_location_role": incident_location_role,
                                "incident_location_type": incident_location_type,
                                "incident_location_source_ref": incident_location_source_ref,
                            })
                            route_ticks = route_evidence.get("total_ticks")
                            if type(route_ticks) is not int or route_ticks < 0:
                                continue
                            domain_score = (
                                0 if domain == required_domain
                                else 1 if domain == "general_patrol"
                                else 2
                            )
                            ranked.append((
                                route_ticks, domain_score, str(unit_id), unit_id,
                                domain, required_capability, minimum, target, route_evidence,
                            ))
                        ranked.sort(key=lambda item: (item[0], item[1], item[2]))

                        selected = None
                        for route_ticks, _, _, unit_id, domain, capability_code, minimum, target, route_evidence in ranked:
                            cur.execute(
                                """
                                SELECT m.membership_id, rd.rank_order, rd.rank_group
                                FROM sw_police.unit_membership m
                                JOIN sw_police.personnel_service_current p USING(personnel_id)
                                JOIN sw_police.personnel personnel
                                  ON personnel.personnel_id=m.personnel_id
                                JOIN sw_people.person person
                                  ON person.person_id=personnel.person_id
                                LEFT JOIN sw_police.career_episode ce
                                  ON ce.personnel_id=m.personnel_id
                                 AND ce.career_status='active'
                                LEFT JOIN sw_police.career_current_rank cr
                                  ON cr.career_id=ce.career_id
                                 AND cr.personnel_id=m.personnel_id
                                LEFT JOIN sw_police.rank_definition rd
                                  ON rd.rank_code=cr.rank_code
                                CROSS JOIN sw_runtime.state runtime
                                WHERE m.unit_id=%s
                                  AND m.membership_type IN
                                    ('primary','attachment','temporary_task_group')
                                  AND m.effective_from_tick<=runtime.world_tick
                                  AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=runtime.world_tick)
                                  AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=runtime.world_tick)
                                  AND sw_police.authorised_post_component_owner_at(
                                    m.post_id,runtime.world_tick
                                  )=m.unit_id
                                  AND p.service_state IN ('active','probationary')
                                  AND NOT EXISTS (
                                    SELECT 1 FROM sw_player.identity_binding player_binding
                                    WHERE player_binding.person_id=person.person_id
                                  )
                                  AND NOT EXISTS (
                                    SELECT 1
                                    FROM sw_police.unit_deployment_member dm
                                    JOIN sw_police.unit_deployment d
                                      ON d.deployment_id=dm.deployment_id
                                    WHERE dm.membership_id=m.membership_id
                                      AND dm.released_tick IS NULL
                                      AND d.status IN
                                        ('authorised','issued','acknowledged','mobilising','active','paused')
                                  )
                                  AND runtime.singleton=1
                                ORDER BY
                                  CASE WHEN rd.rank_order>=2
                                    AND rd.rank_group IN ('supervisory','management','executive')
                                    THEN 0 ELSE 1 END,
                                  rd.rank_order DESC NULLS LAST,
                                  m.membership_id
                                LIMIT %s
                                """,
                                (unit_id, target),
                            )
                            crew_rows = cur.fetchall()
                            crew = [self._as_uuid(item[0]) for item in crew_rows]
                            has_supervisor = any(
                                type(item[1]) is int and item[1] >= 2
                                and item[2] in {"supervisory", "management", "executive"}
                                for item in crew_rows
                            )
                            if len(crew) >= minimum and has_supervisor:
                                selected = {
                                    "unit_id": unit_id,
                                    "capability_code": capability_code,
                                    "membership_ids": crew,
                                    "objective": (
                                        f"Respond to {category_code or 'reported'} incident {incident_ref}"
                                    ),
                                    "priority": int(priority) if type(priority) is int and 1 <= priority <= 5 else 3,
                                    "authority_ref": (
                                        f"officer-authority:{decision.active_person_id}"
                                        if self._principal_kind == PrincipalKind.OFFICER
                                        else f"npc-director-authority:{self._principal_id}"
                                    ),
                                    "source_ref": f"BP12:{incident_ref}",
                                    "effective_tick": effective_tick,
                                    "functional_domain": domain,
                                    "route_evidence": route_evidence,
                                    "incident_location_confidence": incident_location_confidence,
                                    "incident_location_role": incident_location_role,
                                    "incident_location_type": incident_location_type,
                                    "incident_location_source_ref": incident_location_source_ref,
                                }
                                break
                        if selected is None:
                            raise DispatchAssignmentError(
                                "No available, staffed, supervised and equipped unit can respond."
                            )
            result = self._creation_service.create(
                credential,
                unit_id=selected["unit_id"],
                capability_code=selected["capability_code"],
                incident_id=incident_id,
                membership_ids=selected["membership_ids"],
                objective=selected["objective"],
                priority=selected["priority"],
                authority_ref=selected["authority_ref"],
                source_ref=selected["source_ref"],
                idempotency_key=idempotency_key,
                effective_tick=selected["effective_tick"],
                route_evidence=selected["route_evidence"],
            )
            if not isinstance(result, dict) or result.get("status") not in {
                "authorised", "issued", "acknowledged", "mobilising", "active",
                "completed", "cancelled", "stood_down", "rejected", "reassigned",
            }:
                raise DispatchAssignmentError("Deployment writer returned an invalid result.")
            return {
                **result,
                "incident_ref": incident_ref,
                "functional_domain": selected["functional_domain"],
                "route_total_ticks": result.get("route_total_ticks"),
                "route_assessment_id": result.get("route_assessment_id"),
                "incident_location_confidence": selected["incident_location_confidence"],
                "incident_location_role": selected["incident_location_role"],
                "incident_location_type": selected["incident_location_type"],
                "incident_location_source_ref": selected["incident_location_source_ref"],
                "coverage_impact": {
                    "active_coverage_plans_at_dispatch_tick": active_coverage_plans,
                    "active_coverage_plans_disrupted": 0,
                    "active_coverage_plans_preserved": active_coverage_plans,
                    "selected_unit_has_active_coverage_plan": False,
                },
            }
        except (PermissionError, ValueError, LookupError, DispatchAssignmentError):
            raise
        except Exception as exc:
            raise DispatchAssignmentError("Automatic dispatch assignment failed.") from exc

    def assign_multiple(
        self, credential: str, incident_id: int, *, unit_count: int
    ) -> dict:
        """Create separate durable deployments for a caller-selected number of units.

        The caller supplies the response size; this method never invents it.
        If fewer distinct eligible units exist, it returns an explicit shortfall.
        """
        if type(unit_count) is not int or not 2 <= unit_count <= 10:
            raise ValueError("unit_count must be between 2 and 10")
        assignments: list[dict] = []
        excluded: list[str] = []
        shortfall = None
        for slot in range(1, unit_count + 1):
            try:
                result = self.assign(
                    credential, incident_id, assignment_slot=slot,
                    excluded_unit_ids=tuple(excluded),
                )
            except DispatchAssignmentError as exc:
                if not assignments:
                    raise
                shortfall = str(exc)
                break
            unit_id = result.get("unit_id")
            if not isinstance(unit_id, str) or not unit_id:
                raise DispatchAssignmentError("Deployment writer returned no canonical unit ID.")
            if unit_id in excluded:
                raise DispatchAssignmentError("Multi-unit assignment attempted to reuse a unit.")
            excluded.append(unit_id)
            assignments.append(result)
        complete = len(assignments) == unit_count
        return {
            "status": "assigned" if complete else "partially_assigned",
            "requested_units": unit_count,
            "assigned_units": len(assignments),
            "assignments": assignments,
            "resource_shortfall": None if complete else (
                shortfall or "No further eligible distinct unit is available."
            ),
            "coverage_impact": assignments[0]["coverage_impact"],
        }

