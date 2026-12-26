"""PostgreSQL adapter for the BP08 unit deployment lifecycle ledger."""
from __future__ import annotations

import hashlib
import json
import re
from typing import Any, Callable
from uuid import UUID


class PostgresDeploymentPortError(RuntimeError):
    """The BP08 deployment writer could not complete a transition."""


class PostgresDeploymentPort:
    """Implements the port consumed by BP11DispatchLifecycle.

    Connection factory credentials and PostgreSQL grants are supplied by the
    trusted host. Each command executes one atomic database function call.
    """

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted connection factory")
        self._connect = connect

    def current_tick(self) -> int:
        """Read the authoritative world tick for a trusted dispatch command."""
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute("SELECT world_tick FROM sw_runtime.state WHERE singleton=1")
                    row = cur.fetchone()
            if row is None or type(row[0]) is not int or row[0] < 0:
                raise PostgresDeploymentPortError("Runtime tick is unavailable.")
            return row[0]
        except PostgresDeploymentPortError:
            raise
        except Exception as exc:
            raise PostgresDeploymentPortError("Runtime tick lookup failed.") from exc

    def get_deployment(self, deployment_id: UUID) -> dict | None:
        if not isinstance(deployment_id, UUID):
            raise ValueError("deployment_id must be a UUID")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT deployment_id, status, unit_id, task_ref, location_ref "
                        "FROM sw_police.unit_deployment WHERE deployment_id=%s",
                        (deployment_id,),
                    )
                    row = cur.fetchone()
            if row is None:
                return None
            return dict(zip(
                ("deployment_id", "status", "unit_id", "task_ref", "location_ref"),
                row,
            ))
        except Exception as exc:
            raise PostgresDeploymentPortError("Deployment lookup failed.") from exc

    def get_deployment_event(self, deployment_id: UUID, event_id: int) -> dict | None:
        """Read one immutable BP08 event by its exact deployment and source event IDs."""
        if not isinstance(deployment_id, UUID):
            raise ValueError("deployment_id must be a UUID")
        if type(event_id) is not int or event_id < 1:
            raise ValueError("event_id must be a positive integer")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT deployment_id, source_event_id, event_kind,
                               resulting_status, effective_tick, source_ref
                        FROM sw_police.unit_deployment_event
                        WHERE deployment_id=%s AND source_event_id=%s
                        """,
                        (deployment_id, event_id),
                    )
                    row = cur.fetchone()
            if row is None:
                return None
            return dict(zip(
                ("deployment_id", "source_event_id", "event_kind",
                 "resulting_status", "effective_tick", "source_ref"),
                row,
            ))
        except Exception as exc:
            raise PostgresDeploymentPortError("Deployment event lookup failed.") from exc

    def create_deployment(self, **command: Any) -> dict:
        required = {
            "unit_id", "capability_code", "incident_id", "membership_ids", "objective", "priority",
            "actor_ref", "authority_ref", "source_ref", "idempotency_key", "effective_tick",
        }
        if set(command) not in (required, required | {"route_evidence"}):
            raise ValueError("Invalid BP08 deployment creation command.")
        if "route_evidence" in command and not isinstance(command["route_evidence"], dict):
            raise ValueError("route_evidence must be a verified route evidence object.")
        if not isinstance(command["membership_ids"], (list, tuple)) or not all(
            isinstance(value, UUID) for value in command["membership_ids"]
        ):
            raise ValueError("membership_ids must be UUID values.")
        if not isinstance(command["capability_code"],str) or not re.fullmatch(r"[a-z][a-z0-9_]{1,63}",command["capability_code"]):
            raise ValueError("capability_code must be explicit and canonical.")
        if type(command["incident_id"]) is not int or command["incident_id"] < 1:
            raise ValueError("incident_id must be a positive integer.")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT deployment_id,status,unit_id,assigned_members,event_id
                           FROM sw_police.create_authorised_unit_deployment(
                             %s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
                        (
                            command["unit_id"], command["capability_code"], command["incident_id"],
                            list(command["membership_ids"]), command["objective"],
                            command["priority"], command["actor_ref"],
                            command["authority_ref"], command["source_ref"],
                            command["idempotency_key"], command["effective_tick"],
                        ),
                    )
                    row = cur.fetchone()
                    if row is None:
                        raise PostgresDeploymentPortError("BP08 creation function returned no result.")

                    # Reserve a serviceable unit vehicle to the deployment in
                    # the same transaction when the unit has one available.
                    # Foot-based units remain valid when no vehicle is allocated.
                    if row[1] == "authorised":
                        cur.execute(
                            """
                            SELECT 1
                            FROM sw_police.unit_deployment_resource
                            WHERE deployment_id=%s
                              AND role_code='primary_vehicle'
                              AND released_tick IS NULL
                            """,
                            (row[0],),
                        )
                        has_vehicle = cur.fetchone() is not None
                        if not has_vehicle:
                            cur.execute(
                                """
                                SELECT a.asset_id
                                FROM sw_police.resource_allocation ra
                                JOIN sw_police.resource_asset a USING(asset_id)
                                JOIN sw_police.resource_model rm USING(resource_model_id)
                                CROSS JOIN sw_runtime.state runtime
                                WHERE ra.unit_id=%s
                                  AND rm.category_code='vehicle'
                                  AND ra.status='active'
                                  AND ra.effective_from_tick<=runtime.world_tick
                                  AND (ra.effective_to_tick IS NULL
                                       OR ra.effective_to_tick>=runtime.world_tick)
                                  AND a.lifecycle_state='allocated'
                                  AND a.serviceability_state='serviceable'
                                  AND NOT EXISTS (
                                    SELECT 1
                                    FROM sw_police.unit_deployment_resource existing
                                    WHERE existing.asset_id=a.asset_id
                                      AND existing.released_tick IS NULL
                                  )
                                  AND runtime.singleton=1
                                ORDER BY a.asset_id
                                LIMIT 1
                                FOR UPDATE OF a SKIP LOCKED
                                """,
                                (command["unit_id"],),
                            )
                            vehicle = cur.fetchone()
                            if vehicle is not None:
                                key_digest = hashlib.sha256(
                                    command["idempotency_key"].encode("utf-8")
                                ).hexdigest()[:40]
                                vehicle_key = f"dispatch-vehicle:{key_digest}"
                                cur.execute(
                                    """
                                    SELECT deployment_resource_id,event_id
                                    FROM sw_police.assign_unit_deployment_vehicle(
                                      %s,%s,'primary_vehicle',%s,%s,%s,%s,%s,%s
                                    )
                                    """,
                                    (
                                        row[0], vehicle[0], command["actor_ref"],
                                        command["authority_ref"],
                                        "Reserve the unit's serviceable vehicle for this deployment",
                                        f"dispatch-vehicle:{key_digest}",
                                        vehicle_key, command["effective_tick"],
                                    ),
                                )
                                if cur.fetchone() is None:
                                    raise PostgresDeploymentPortError(
                                        "Vehicle reservation writer returned no result."
                                    )
                    route_assessment = None
                    if "route_evidence" in command:
                        route_digest = hashlib.sha256(
                            command["idempotency_key"].encode("utf-8")
                        ).hexdigest()[:40]
                        cur.execute(
                            """SELECT assessment_id,total_ticks,replayed
                               FROM sw_police.record_dispatch_route_assessment(
                                 %s,%s,%s,%s,%s::bigint,%s::jsonb,%s
                               )""",
                            (
                                row[0], command["incident_id"], command["unit_id"],
                                command["actor_ref"], command["effective_tick"],
                                json.dumps(command["route_evidence"], separators=(",", ":")),
                                f"dispatch-route:{route_digest}",
                            ),
                        )
                        route_assessment = cur.fetchone()
                        if route_assessment is None:
                            raise PostgresDeploymentPortError(
                                "BP11 route evidence writer returned no result."
                            )
            result = {"deployment_id": row[0], "status": row[1], "unit_id": row[2],
                      "assigned_members": row[3], "event_id": row[4]}
            if route_assessment is not None:
                result["route_assessment_id"] = route_assessment[0]
                result["route_total_ticks"] = route_assessment[1]
                result["route_assessment_replayed"] = bool(route_assessment[2])
            return result
        except PostgresDeploymentPortError:
            raise
        except Exception as exc:
            raise PostgresDeploymentPortError("Deployment creation failed.") from exc

    def record_route_assessment(
        self, *, deployment_id: UUID, incident_id: int, unit_id: str,
        actor_ref: str, effective_tick: int, route_evidence: dict,
        idempotency_key: str,
    ) -> dict:
        if not isinstance(deployment_id, UUID):
            raise ValueError("deployment_id must be a UUID")
        if type(incident_id) is not int or incident_id < 1:
            raise ValueError("incident_id must be a positive integer")
        for name, value, maximum in (
            ("unit_id", unit_id, 100), ("actor_ref", actor_ref, 200),
            ("idempotency_key", idempotency_key, 128),
        ):
            if not isinstance(value, str) or not value.strip() or len(value) > maximum:
                raise ValueError(f"{name} is required")
        if type(effective_tick) is not int or effective_tick < 0:
            raise ValueError("effective_tick must be a non-negative integer")
        if not isinstance(route_evidence, dict):
            raise ValueError("route_evidence must be a verified object")
        if route_evidence.get("world_tick") != effective_tick or route_evidence.get("feasible") is not True:
            raise ValueError("route_evidence must be feasible at the current effective tick")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT assessment_id,total_ticks,replayed
                        FROM sw_police.record_dispatch_route_assessment(
                          %s,%s,%s,%s,%s::bigint,%s::jsonb,%s
                        )
                        """,
                        (
                            deployment_id, incident_id, unit_id, actor_ref,
                            effective_tick,
                            json.dumps(route_evidence, separators=(",", ":")),
                            idempotency_key,
                        ),
                    )
                    row = cur.fetchone()
            if row is None:
                raise PostgresDeploymentPortError("BP11 route assessment writer returned no result.")
            return {
                "assessment_id": row[0],
                "total_ticks": row[1],
                "replayed": bool(row[2]),
            }
        except PostgresDeploymentPortError:
            raise
        except Exception as exc:
            raise PostgresDeploymentPortError("Route reassessment failed.") from exc

    def record_reassignment_handover(
        self, *, prior_deployment_id: UUID, replacement_deployment_id: UUID,
        actor_ref: str, reason: str, source_ref: str, idempotency_key: str,
        effective_tick: int,
    ) -> dict:
        if not isinstance(prior_deployment_id, UUID) or not isinstance(replacement_deployment_id, UUID):
            raise ValueError("prior and replacement deployment IDs must be UUID values")
        if prior_deployment_id == replacement_deployment_id:
            raise ValueError("prior and replacement deployments must differ")
        for name, value, maximum in (
            ("actor_ref", actor_ref, 200), ("reason", reason, 500),
            ("source_ref", source_ref, 200), ("idempotency_key", idempotency_key, 128),
        ):
            if not isinstance(value, str) or not value.strip() or len(value) > maximum:
                raise ValueError(f"{name} is required")
        if type(effective_tick) is not int or effective_tick < 0:
            raise ValueError("effective_tick must be a non-negative integer")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT handover_id,prior_deployment_id,
                               replacement_deployment_id,replayed
                        FROM sw_police.record_dispatch_reassignment_handover(
                          %s,%s,%s,%s,%s,%s,%s
                        )
                        """,
                        (
                            prior_deployment_id, replacement_deployment_id,
                            actor_ref, reason, source_ref, idempotency_key,
                            effective_tick,
                        ),
                    )
                    row = cur.fetchone()
            if row is None:
                raise PostgresDeploymentPortError("BP11 reassignment handover writer returned no result.")
            return {
                "handover_id": row[0],
                "prior_deployment_id": row[1],
                "replacement_deployment_id": row[2],
                "replayed": bool(row[3]),
            }
        except PostgresDeploymentPortError:
            raise
        except Exception as exc:
            raise PostgresDeploymentPortError("Reassignment handover failed.") from exc

    def record_route_correction(
        self, *, deployment_id: UUID, incident_id: int, unit_id: str,
        actor_ref: str, effective_tick: int, route_evidence: dict,
        idempotency_key: str,
    ) -> dict:
        if not isinstance(deployment_id, UUID):
            raise ValueError("deployment_id must be a UUID")
        if type(incident_id) is not int or incident_id < 1:
            raise ValueError("incident_id must be a positive integer")
        for name, value, maximum in (
            ("unit_id", unit_id, 100), ("actor_ref", actor_ref, 200),
            ("idempotency_key", idempotency_key, 128),
        ):
            if not isinstance(value, str) or not value.strip() or len(value) > maximum:
                raise ValueError(f"{name} is required")
        if not isinstance(route_evidence, dict):
            raise ValueError("route_evidence must be a verified object")
        location_ref = route_evidence.get("destination_location_ref")
        location_type = route_evidence.get("destination_location_type")
        description = route_evidence.get("destination_description")
        confidence = route_evidence.get("destination_confidence")
        source_ref = route_evidence.get("destination_source_ref")
        for name, value, maximum in (
            ("destination_location_ref", location_ref, 200),
            ("destination_location_type", location_type, 40),
            ("destination_description", description, 500),
            ("destination_confidence", confidence, 40),
            ("destination_source_ref", source_ref, 200),
        ):
            if not isinstance(value, str) or not value.strip() or len(value) > maximum:
                raise ValueError(f"{name} is required")
        if type(effective_tick) is not int or effective_tick < 0:
            raise ValueError("effective_tick must be a non-negative integer")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT update_id,assessment_id,location_id,replayed
                        FROM sw_police.record_dispatch_route_correction(
                          %s,%s,%s,%s,%s::bigint,%s::jsonb,%s,%s,%s,%s,%s,%s
                        )
                        """,
                        (
                            deployment_id, incident_id, unit_id, actor_ref,
                            effective_tick, json.dumps(route_evidence),
                            "dispatch-route-correction:" + hashlib.sha256(idempotency_key.encode("utf-8")).hexdigest()[:40],
                            location_ref, "canonical_spatial", description,
                            confidence, source_ref,
                        ),
                    )
                    row = cur.fetchone()
            if row is None:
                raise PostgresDeploymentPortError(
                    "BP11 route correction writer returned no result."
                )
            return {
                "update_id": row[0],
                "assessment_id": row[1],
                "location_id": row[2],
                "replayed": bool(row[3]),
            }
        except PostgresDeploymentPortError:
            raise
        except Exception as exc:
            raise PostgresDeploymentPortError(
                "BP11 corrected destination and route could not be recorded."
            ) from exc

    def record_route_update_acknowledgement(
        self, *, assessment_id: UUID, actor_ref: str, source_ref: str,
        idempotency_key: str, effective_tick: int,
    ) -> dict:
        if not isinstance(assessment_id, UUID):
            raise ValueError("assessment_id must be a UUID")
        for name, value, maximum in (
            ("actor_ref", actor_ref, 200), ("source_ref", source_ref, 200),
            ("idempotency_key", idempotency_key, 128),
        ):
            if not isinstance(value, str) or not value.strip() or len(value) > maximum:
                raise ValueError(f"{name} is required")
        if type(effective_tick) is not int or effective_tick < 0:
            raise ValueError("effective_tick must be a non-negative integer")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT update_id,authority_ref,deployment_id,unit_id
                        FROM sw_police.dispatch_route_update_queue
                        WHERE assessment_id=%s
                        ORDER BY effective_tick DESC,created_at DESC
                        LIMIT 1
                        """,
                        (assessment_id,),
                    )
                    update = cur.fetchone()
                    if update is None:
                        raise PostgresDeploymentPortError(
                            "Corrected route update was not found for this assessment."
                        )
                    cur.execute(
                        """
                        SELECT acknowledgement_id,event_id,replayed
                        FROM sw_police.acknowledge_dispatch_route_update(
                          %s,%s,%s,%s,%s,%s::bigint
                        )
                        """,
                        (
                            update[0], actor_ref, update[1], source_ref,
                            "dispatch-route-ack:" + hashlib.sha256(idempotency_key.encode("utf-8")).hexdigest()[:40],
                            effective_tick,
                        ),
                    )
                    row = cur.fetchone()
            if row is None:
                raise PostgresDeploymentPortError(
                    "BP11 route update acknowledgement writer returned no result."
                )
            return {
                "acknowledgement_id": row[0],
                "assessment_id": assessment_id,
                "deployment_id": update[2],
                "unit_id": update[3],
                "event_id": row[1],
                "replayed": bool(row[2]),
            }
        except PostgresDeploymentPortError:
            raise
        except Exception as exc:
            raise PostgresDeploymentPortError(
                "Route update acknowledgement failed."
            ) from exc

    def transition_deployment(self, **command: Any) -> dict:
        required = {
            "deployment_id", "expected_status", "resulting_status", "event_kind",
            "actor_ref", "reason", "source_ref", "idempotency_key", "effective_tick",
        }
        if set(command) != required:
            raise ValueError("Invalid BP08 deployment transition command.")
        if not isinstance(command["deployment_id"], UUID):
            raise ValueError("deployment_id must be a UUID")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT deployment_id, status, event_id
                        FROM sw_police.transition_unit_deployment(
                          %s,%s,%s,%s,%s,%s,%s,%s,%s
                        )
                        """,
                        (
                            command["deployment_id"], command["expected_status"],
                            command["resulting_status"], command["event_kind"],
                            command["actor_ref"], command["reason"],
                            command["source_ref"], command["idempotency_key"],
                            command["effective_tick"],
                        ),
                    )
                    row = cur.fetchone()
            if row is None:
                raise PostgresDeploymentPortError("BP08 writer returned no result.")
            return {"deployment_id": row[0], "status": row[1], "event_id": row[2]}
        except PostgresDeploymentPortError:
            raise
        except Exception as exc:
            raise PostgresDeploymentPortError("Deployment transition failed.") from exc
