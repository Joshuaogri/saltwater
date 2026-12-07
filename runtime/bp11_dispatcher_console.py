"""Officer-facing BP11 dispatcher console composition."""
from __future__ import annotations

from typing import Any
from uuid import UUID


class DispatcherConsoleError(RuntimeError):
    """The dispatcher console could not produce a safe operational view."""


class PostgresDispatcherConsole:
    """Compose the authorised BP11 board and lifecycle command boundary.

    The credential is supplied by trusted host context, never by player text.
    """

    def __init__(self, board: Any, lifecycle: Any, credential: str, field_activity_service: Any = None, field_activity_movement_reader: Any = None, field_activity_observation_reader: Any = None, field_activity_reader: Any = None, field_activity_operations_reader: Any = None, assignment_service: Any = None, deployment_port: Any = None, tick_reader: Any = None, patrol_route_executor: Any = None):
        if not callable(getattr(board, "snapshot", None)):
            raise TypeError("board must provide snapshot")
        if not callable(getattr(lifecycle, "transition", None)):
            raise TypeError("lifecycle must provide transition")
        if not isinstance(credential, str) or not credential:
            raise ValueError("trusted dispatcher credential is required")
        self._board = board
        self._lifecycle = lifecycle
        self._credential = credential
        if field_activity_service is not None and not all(
            callable(getattr(field_activity_service, name, None))
            for name in ("start", "arrive", "complete", "record_attendance", "record_movement", "record_observation")
        ):
            raise TypeError("field_activity_service must provide start, arrive and complete")
        self._field_activity_service = field_activity_service
        if field_activity_movement_reader is not None and not callable(
            getattr(field_activity_movement_reader, "read_history", None)
        ):
            raise TypeError("field_activity_movement_reader must provide read_history")
        self._field_activity_movement_reader = field_activity_movement_reader
        if field_activity_observation_reader is not None and not callable(
            getattr(field_activity_observation_reader, "read_history", None)
        ):
            raise TypeError("field_activity_observation_reader must provide read_history")
        self._field_activity_observation_reader = field_activity_observation_reader
        if field_activity_reader is not None and not all(
            callable(getattr(field_activity_reader, name, None))
            for name in ("read_current", "read_one")
        ):
            raise TypeError("field_activity_reader must provide read_current and read_one")
        self._field_activity_reader = field_activity_reader
        if field_activity_operations_reader is not None and not all(
            callable(getattr(field_activity_operations_reader,name,None))
            for name in ("read_contacts","read_traffic","read_checkpoints","read_assistance","read_coverage_evidence")
        ):
            raise TypeError("field_activity_operations_reader must provide contact, traffic and checkpoint history")
        self._field_activity_operations_reader = field_activity_operations_reader
        if assignment_service is not None and not callable(getattr(assignment_service, "assign", None)):
            raise TypeError("assignment_service must provide assign")
        if assignment_service is not None and not callable(getattr(assignment_service, "assign_multiple", None)):
            raise TypeError("assignment_service must provide assign_multiple")
        if deployment_port is not None and not callable(getattr(deployment_port, "get_deployment", None)):
            raise TypeError("deployment_port must provide get_deployment")
        if tick_reader is not None and not callable(tick_reader):
            raise TypeError("tick_reader must be callable")
        self._assignment_service = assignment_service
        self._deployment_port = deployment_port
        self._tick_reader = tick_reader
        if patrol_route_executor is not None and not callable(
            getattr(patrol_route_executor, "advance", None)
        ):
            raise TypeError("patrol_route_executor must provide advance")
        self._patrol_route_executor = patrol_route_executor

    def snapshot(self, *, incident_limit: int = 25) -> dict:
        try:
            result = self._board.snapshot(
                self._credential, incident_limit=incident_limit
            )
            if not isinstance(result, dict):
                raise DispatcherConsoleError("Dispatch board returned an invalid snapshot.")
            # BP10 exposes the effective tick of the current status (departure
            # while en route, arrival while on scene). Compare it with the
            # authoritative BP37 tick; do not invent a wall-clock freshness SLA.
            if self._tick_reader is not None:
                current_tick = self._tick_reader()
                if type(current_tick) is not int or current_tick < 0:
                    raise DispatcherConsoleError("Authoritative simulation tick is invalid.")
                activities = result.get("field_activities", [])
                if not isinstance(activities, list):
                    raise DispatcherConsoleError("Field activity projection is invalid.")
                for activity in activities:
                    if not isinstance(activity, dict):
                        raise DispatcherConsoleError("Field activity projection contains an invalid row.")
                    started_tick = activity.get("started_tick")
                    arrived_tick = activity.get("arrived_tick")
                    paused_tick = activity.get("paused_tick")
                    status = activity.get("status")
                    if type(started_tick) is not int or started_tick < 0:
                        raise DispatcherConsoleError("Field activity departure tick is invalid.")
                    if arrived_tick is not None and (type(arrived_tick) is not int or arrived_tick < started_tick):
                        raise DispatcherConsoleError("Field activity arrival tick is invalid.")
                    if paused_tick is not None and (type(paused_tick) is not int or paused_tick < started_tick):
                        raise DispatcherConsoleError("Field activity pause tick is invalid.")
                    status_tick = paused_tick if status == "paused" else arrived_tick if status == "on_scene" else started_tick
                    if status not in {"en_route", "on_scene", "paused"} or status_tick is None or status_tick > current_tick:
                        raise DispatcherConsoleError("Field activity status chronology is invalid.")
                    activity["status_effective_tick"] = status_tick
                    activity["status_age_ticks"] = current_tick - status_tick
                result["simulation_tick"] = current_tick
            return result
        except Exception as exc:
            if isinstance(exc, DispatcherConsoleError):
                raise
            raise DispatcherConsoleError("Dispatcher console is unavailable.") from exc

    def execute(self, arguments: tuple[str, ...] = ()) -> str:
        """Run the small durable dispatcher command surface."""
        if not arguments:
            return self.render(self.snapshot())
        if len(arguments) == 3 and arguments[0] == "assign_multiple":
            if self._assignment_service is None:
                raise DispatcherConsoleError("Automatic dispatch assignment is not configured.")
            try:
                incident_id = int(arguments[1])
                unit_count = int(arguments[2])
                result = self._assignment_service.assign_multiple(
                    self._credential, incident_id, unit_count=unit_count
                )
                units = ", ".join(item["unit_id"] for item in result["assignments"])
                suffix = (
                    f" Resource shortfall: {result['resource_shortfall']}"
                    if result["status"] != "assigned" else ""
                )
                return (
                    f"Multi-unit dispatch {result['status']} for incident {incident_id}: "
                    f"{result['assigned_units']}/{result['requested_units']} distinct units "
                    f"({units}).{suffix}"
                )
            except Exception as exc:
                if isinstance(exc, DispatcherConsoleError):
                    raise
                raise DispatcherConsoleError(str(exc) or "Multi-unit dispatch was not completed.") from exc
        if len(arguments) != 2:
            raise DispatcherConsoleError(
                "Use dispatch assign <incident-id>, dispatch assign_multiple <incident-id> <unit-count>, "
                "or dispatch issue|acknowledge|mobilise|start|complete|stand_down|cancel|refuse|reassign <deployment-id>."
            )
        action, reference = arguments
        if action == "assign":
            if self._assignment_service is None:
                raise DispatcherConsoleError("Automatic dispatch assignment is not configured.")
            try:
                incident_id = int(reference)
                result = self._assignment_service.assign(self._credential, incident_id)
                return (
                    f"Dispatch authorised for {result.get('incident_ref') or incident_id}. "
                    f"Unit: {result.get('unit_id')}. Deployment: {result.get('deployment_id')}. "
                    f"Status: {result.get('status')}."
                )
            except Exception as exc:
                if isinstance(exc, DispatcherConsoleError):
                    raise
                raise DispatcherConsoleError(str(exc) or "No dispatch assignment was completed.") from exc

        commands = {
            "issue": ("issue", "authorised"),
            "acknowledge": ("acknowledge", "issued"),
            "mobilise": ("mobilise", "acknowledged"),
            "start": ("start", "mobilising"),
            "complete": ("complete", "active"),
            "stand_down": ("stand_down", "active"),
            "refuse": ("refuse", None),
            "cancel": ("cancel", None),
            "reassign": ("reassign", None),
        }
        if action not in commands:
            raise DispatcherConsoleError(
                "That command is not supported by the durable dispatch console."
            )
        if self._deployment_port is None or self._tick_reader is None:
            raise DispatcherConsoleError("Durable deployment commands are not configured.")
        try:
            deployment_id = UUID(reference)
            current = self._deployment_port.get_deployment(deployment_id)
            if current is None:
                raise DispatcherConsoleError("Deployment was not found.")
            command, expected_status = commands[action]
            if expected_status is None:
                expected_status = current.get("status")
            result = self.transition(
                deployment_id,
                command=command,
                expected_status=expected_status,
                reason=f"Dispatcher command: {action}",
                source_ref=f"dispatch-console:{action}:{deployment_id}",
                idempotency_key=f"dispatch-console:{deployment_id}:{action}",
                effective_tick=self._tick_reader(),
            )
            return f"{result.get('deployment_id', deployment_id)} | {result.get('status')}"
        except DispatcherConsoleError:
            raise
        except Exception as exc:
            raise DispatcherConsoleError("Dispatch command was not completed.") from exc

    def create_deployment(self, creation_service: Any, **command: Any) -> dict:
        """Create a deployment through the officer-authorised creation service."""
        if not callable(getattr(creation_service, "create", None)):
            raise TypeError("creation_service must provide create")
        try:
            return creation_service.create(self._credential, **command)
        except Exception as exc:
            raise DispatcherConsoleError("Deployment creation was not completed.") from exc

    def transition(
        self, deployment_id: UUID, *, command: str, expected_status: str,
        reason: str, source_ref: str, idempotency_key: str, effective_tick: int,
    ) -> dict:
        try:
            return self._lifecycle.transition(
                self._credential, deployment_id, command=command,
                expected_status=expected_status, reason=reason,
                source_ref=source_ref, idempotency_key=idempotency_key,
                effective_tick=effective_tick,
            )
        except Exception as exc:
            raise DispatcherConsoleError("Dispatch command was not completed.") from exc

    def start_field_activity(self, **command: Any) -> dict:
        if self._field_activity_service is None:
            raise DispatcherConsoleError("Field-activity commands are not configured.")
        try:
            return self._field_activity_service.start(self._credential, **command)
        except Exception as exc:
            raise DispatcherConsoleError("Field activity departure was not recorded.") from exc

    def record_field_activity_arrival(self, **command: Any) -> dict:
        if self._field_activity_service is None:
            raise DispatcherConsoleError("Field-activity commands are not configured.")
        try:
            return self._field_activity_service.arrive(self._credential, **command)
        except Exception as exc:
            raise DispatcherConsoleError("Field activity arrival was not recorded.") from exc

    def terminate_field_activity(self, **command: Any) -> dict:
        if self._field_activity_service is None:
            raise DispatcherConsoleError("Field-activity commands are not configured.")
        try:
            return self._field_activity_service.terminate(self._credential, **command)
        except Exception as exc:
            raise DispatcherConsoleError("Field activity terminal outcome was not recorded.") from exc

    def pause_field_activity(self, **command: Any) -> dict:
        if self._field_activity_service is None:
            raise DispatcherConsoleError("Field-activity commands are not configured.")
        try:
            return self._field_activity_service.pause(self._credential, **command)
        except Exception as exc:
            raise DispatcherConsoleError("Field activity pause was not recorded.") from exc

    def resume_field_activity(self, **command: Any) -> dict:
        if self._field_activity_service is None:
            raise DispatcherConsoleError("Field-activity commands are not configured.")
        try:
            return self._field_activity_service.resume(self._credential, **command)
        except Exception as exc:
            raise DispatcherConsoleError("Field activity resume was not recorded.") from exc

    def handover_field_activity_automatically(self, **command: Any) -> dict:
        if self._field_activity_service is None:
            raise DispatcherConsoleError("Field-activity commands are not configured.")
        try:
            return self._field_activity_service.handover_automatically(self._credential, **command)
        except Exception as exc:
            raise DispatcherConsoleError("Field activity handover was not completed.") from exc

    def record_field_activity_movement(self, **command: Any) -> dict:
        if self._field_activity_service is None:
            raise DispatcherConsoleError("Field-activity commands are not configured.")
        try:
            return self._field_activity_service.record_movement(self._credential, **command)
        except Exception as exc:
            raise DispatcherConsoleError("Field activity movement checkpoint was not recorded.") from exc

    def read_field_activity_movement_history(self, field_activity_id: UUID, *, limit: int = 50) -> list[dict]:
        if self._field_activity_movement_reader is None:
            raise DispatcherConsoleError("Movement history reader is not configured.")
        try:
            return self._field_activity_movement_reader.read_history(
                self._credential, field_activity_id, limit=limit
            )
        except Exception as exc:
            raise DispatcherConsoleError("Field activity movement history is unavailable.") from exc

    def review_field_activity(
        self, field_activity_id: UUID, *, history_limit: int = 50
    ) -> dict:
        """Assemble an authorised review for an active or completed field activity."""
        if not isinstance(field_activity_id, UUID):
            raise ValueError("field_activity_id must be a UUID")
        if type(history_limit) is not int or not 1 <= history_limit <= 100:
            raise ValueError("history_limit must be between 1 and 100")
        if self._field_activity_reader is None:
            raise DispatcherConsoleError("Field activity review is not configured.")
        try:
            activity = self._field_activity_reader.read_one(
                self._credential, field_activity_id
            )
            if activity is None:
                raise DispatcherConsoleError("Field activity was not found or is not authorised.")
            movement = self.read_field_activity_movement_history(
                field_activity_id, limit=history_limit
            )
            observations = self.read_field_activity_observations(
                field_activity_id, limit=history_limit
            )
            report_reader = getattr(self._field_activity_service, "report_history", None)
            reports = (
                report_reader(self._credential, field_activity_id=field_activity_id, limit=history_limit)
                if callable(report_reader) else []
            )
            external_reader = getattr(self._field_activity_service, "external_handoff_history", None)
            external_handoffs = (
                external_reader(self._credential, field_activity_id=field_activity_id, limit=history_limit)
                if callable(external_reader) else []
            )
            if any(row.get("field_activity_id") != field_activity_id for row in movement + observations):
                raise DispatcherConsoleError("Activity history identity does not match the review target.")
            if not isinstance(reports, list) or not isinstance(external_handoffs, list):
                raise DispatcherConsoleError("Field report or external handoff history is malformed.")
            return {
                "activity": activity,
                "movement_history": movement,
                "observations": observations,
                "reports": reports,
                "external_handoffs": external_handoffs,
                "review_state": "completed" if activity.get("status") in {"completed", "cancelled", "handed_over", "unable"} else "active",
            }
        except DispatcherConsoleError:
            raise
        except Exception as exc:
            raise DispatcherConsoleError("Field activity review is unavailable.") from exc

    def read_field_activity_observations(
        self, field_activity_id: UUID, *, limit: int = 50
    ) -> list[dict]:
        if self._field_activity_observation_reader is None:
            raise DispatcherConsoleError("Field observation history is not configured.")
        try:
            return self._field_activity_observation_reader.read_history(
                self._credential, field_activity_id, limit=limit
            )
        except Exception as exc:
            raise DispatcherConsoleError("Field observation history is unavailable.") from exc

    def record_field_activity_observation(self, **command: Any) -> dict:
        if self._field_activity_service is None:
            raise DispatcherConsoleError("Field-activity commands are not configured.")
        try:
            return self._field_activity_service.record_observation(self._credential, **command)
        except Exception as exc:
            raise DispatcherConsoleError("Field activity observation was not recorded.") from exc

    def request_external_field_activity_handoff(self, **command: Any) -> dict:
        if self._field_activity_service is None or not callable(
            getattr(self._field_activity_service, "refer_external_work", None)
        ):
            raise DispatcherConsoleError("External field-activity referrals are not configured.")
        try:
            return self._field_activity_service.refer_external_work(self._credential, **command)
        except Exception as exc:
            raise DispatcherConsoleError("External operational referral was not queued.") from exc

    def submit_field_activity_report(self, **command: Any) -> dict:
        if self._field_activity_service is None or not callable(
            getattr(self._field_activity_service, "submit_report", None)
        ):
            raise DispatcherConsoleError("Field report submission is not configured.")
        try:
            return self._field_activity_service.submit_report(self._credential, **command)
        except Exception as exc:
            raise DispatcherConsoleError("Field report was not submitted.") from exc

    def review_field_activity_report(self, **command: Any) -> dict:
        if self._field_activity_service is None or not callable(
            getattr(self._field_activity_service, "review_report", None)
        ):
            raise DispatcherConsoleError("Field report review is not configured.")
        try:
            return self._field_activity_service.review_report(self._credential, **command)
        except Exception as exc:
            raise DispatcherConsoleError("Field report review was not recorded.") from exc

    def complete_field_activity(self, **command: Any) -> dict:
        if self._field_activity_service is None:
            raise DispatcherConsoleError("Field-activity commands are not configured.")
        try:
            return self._field_activity_service.complete(self._credential, **command)
        except Exception as exc:
            raise DispatcherConsoleError("Field activity completion was not recorded.") from exc

    def record_field_activity_attendance(self, **command: Any) -> dict:
        if self._field_activity_service is None:
            raise DispatcherConsoleError("Field-activity commands are not configured.")
        try:
            return self._field_activity_service.record_attendance(self._credential, **command)
        except Exception as exc:
            raise DispatcherConsoleError("Field activity attendance was not recorded.") from exc

    @staticmethod
    def render_field_activity_review(review: dict) -> str:
        if not isinstance(review, dict) or review.get("review_state") not in {"active", "completed"}:
            raise DispatcherConsoleError("Field activity review is incomplete.")
        activity = review.get("activity")
        movement = review.get("movement_history")
        observations = review.get("observations")
        reports = review.get("reports", [])
        external_handoffs = review.get("external_handoffs", [])
        if not isinstance(activity, dict) or not isinstance(movement, list) or not isinstance(observations, list) or not isinstance(reports, list) or not isinstance(external_handoffs, list):
            raise DispatcherConsoleError("Field activity review is malformed.")
        lines = [
            "SALTWATER FIELD ACTIVITY REVIEW",
            f"Activity: {activity.get('field_activity_id') or 'Withheld'}",
            f"Unit: {activity.get('unit_id') or 'Withheld'}",
            f"Type: {activity.get('activity_type') or 'Withheld'}",
            f"Status: {activity.get('status') or 'Withheld'}",
            f"Started tick: {activity.get('started_tick') if activity.get('started_tick') is not None else 'Withheld'}",
            f"Arrival tick: {activity.get('arrived_tick') if activity.get('arrived_tick') is not None else 'Not recorded'}",
            f"Completion tick: {activity.get('completed_tick') if activity.get('completed_tick') is not None else 'Not completed'}",
            "",
            "MOVEMENT CHECKPOINTS",
        ]
        if not movement:
            lines.append("No movement checkpoints recorded.")
        for item in movement:
            lines.append(
                f"#{item.get('sequence_no', 'Withheld')} | "
                f"{item.get('from_location_ref') or 'Origin withheld'} -> "
                f"{item.get('to_location_ref') or 'Destination withheld'} | "
                f"tick {item.get('effective_tick', 'Withheld')}"
            )
        lines.extend(("", "FIELD OBSERVATIONS"))
        if not observations:
            lines.append("No field observations recorded.")
        for item in observations:
            lines.append(
                f"{item.get('observation_type') or 'Type withheld'} | "
                f"{item.get('description') or 'Description withheld'} | "
                f"{item.get('location_ref') or 'Location withheld'} | "
                f"tick {item.get('observed_tick', 'Withheld')}"
            )
        lines.extend(("", "FIELD REPORTS AND REVIEW"))
        if not reports:
            lines.append("No field reports submitted.")
        for report in reports:
            lines.append(
                f"Version {report.get('report_version', 'unknown')} | "
                f"{report.get('review_state', 'pending')} | "
                f"submitted tick {report.get('submitted_tick', 'unknown')} | "
                f"{report.get('narrative') or 'Report narrative withheld'}"
            )
        lines.extend(("", "CROSS-DIVISION REFERRALS"))
        if not external_handoffs:
            lines.append("No external operational referrals queued.")
        for handoff in external_handoffs:
            lines.append(
                f"{handoff.get('target_division', 'Owner withheld')} | "
                f"{handoff.get('handoff_kind', 'Type withheld')} | "
                f"{handoff.get('handoff_state', 'unknown')} | "
                f"tick {handoff.get('requested_tick', 'unknown')}"
            )
        return "\n".join(lines)

    @staticmethod
    def render(snapshot: dict) -> str:
        incidents = snapshot.get("incidents")
        units = snapshot.get("dispatchable_unit_profiles")
        if not isinstance(incidents, list) or not isinstance(units, list):
            raise DispatcherConsoleError("Dispatch snapshot is incomplete.")
        lines = [
            "SALTWATER DISPATCH",
            f"Open incidents: {len(incidents)}",
            f"Dispatchable unit profiles: {len(units)}",
            f"Currently eligible units: {snapshot.get('eligible_unit_count', 0)}",
            "",
            "INCIDENT QUEUE",
        ]
        if not incidents:
            lines.append("No open incidents.")
        for row in incidents:
            lines.append(
                f"{row.get('incident_ref') or row.get('incident_id')} | "
                f"{row.get('priority') or 'unprioritised'} | "
                f"{row.get('severity_code') or 'unassessed'} | "
                f"{row.get('status')}"
            )
        lines.extend(("", "UNIT READINESS"))
        if not units:
            lines.append("No dispatchable unit profiles returned.")
        for row in units:
            eligible = row.get("dispatch_eligible") is True
            lines.append(
                f"{row.get('unit_id')} | {row.get('official_name')} | "
                f"{'ELIGIBLE' if eligible else 'NOT ELIGIBLE'} | "
                f"commitment {row.get('commitment_state') or 'unknown'} | "
                f"open deployments {row.get('active_deployment_count', 'unknown')} | "
                f"deployment refs {', '.join(row.get('active_deployment_refs') or []) or 'none/withheld'} | "
                f"{row.get('readiness_reason') or 'No reason supplied'}"
            )
        activities = snapshot.get("field_activities", [])
        if not isinstance(activities, list):
            raise DispatcherConsoleError("Field activity projection is invalid.")
        lines.extend(("", "CURRENT FIELD ACTIVITIES"))
        if not activities:
            lines.append("No active field activities returned.")
        for activity in activities:
            activity_id = activity.get("field_activity_id")
            lines.append(
                f"{activity_id or 'Activity ID withheld'} | "
                f"{activity.get('unit_id') or 'Unit withheld'} | "
                f"{activity.get('status') or 'Status withheld'} | "
                f"{activity.get('activity_type') or 'Activity withheld'} | "
                f"last update tick {activity.get('status_effective_tick', 'unavailable')} | "
                f"age {activity.get('status_age_ticks', 'unavailable')} simulation ticks"
            )
        lines.extend(("", "Board is read-only; deployments change only through authorised BP11 commands."))
        return "\n".join(lines)

    def start_field_activity_contact(self, **command: Any) -> dict:
        if self._field_activity_service is None:
            raise DispatcherConsoleError("Field-activity commands are not configured.")
        try:
            return self._field_activity_service.start_contact(self._credential, **command)
        except Exception as exc:
            raise DispatcherConsoleError("Public contact was not recorded.") from exc

    def end_field_activity_contact(self, **command: Any) -> dict:
        if self._field_activity_service is None:
            raise DispatcherConsoleError("Field-activity commands are not configured.")
        try:
            return self._field_activity_service.end_contact(self._credential, **command)
        except Exception as exc:
            raise DispatcherConsoleError("Public contact was not closed.") from exc

    def start_field_activity_traffic_event(self, **command: Any) -> dict:
        if self._field_activity_service is None:
            raise DispatcherConsoleError("Field-activity commands are not configured.")
        try:
            return self._field_activity_service.start_traffic_event(self._credential, **command)
        except Exception as exc:
            raise DispatcherConsoleError("Traffic activity was not recorded.") from exc

    def end_field_activity_traffic_event(self, **command: Any) -> dict:
        if self._field_activity_service is None:
            raise DispatcherConsoleError("Field-activity commands are not configured.")
        try:
            return self._field_activity_service.end_traffic_event(self._credential, **command)
        except Exception as exc:
            raise DispatcherConsoleError("Traffic activity was not closed.") from exc

    def advance_patrol_route(self, **command: Any) -> dict | None:
        if self._patrol_route_executor is None:
            raise DispatcherConsoleError("Patrol route execution is not configured.")
        try:
            return self._patrol_route_executor.advance(**command)
        except Exception as exc:
            raise DispatcherConsoleError("The next patrol route leg was not recorded.") from exc

    def record_patrol_checkpoint(self, **command: Any) -> dict:
        if self._field_activity_service is None:
            raise DispatcherConsoleError("Field-activity commands are not configured.")
        try:
            return self._field_activity_service.record_checkpoint(self._credential, **command)
        except Exception as exc:
            raise DispatcherConsoleError("Patrol checkpoint was not recorded.") from exc

    def read_field_activity_contacts(self, field_activity_id: UUID, *, limit: int = 50) -> list[dict]:
        if self._field_activity_operations_reader is None:
            raise DispatcherConsoleError("Field-activity contact reader is not configured.")
        try:
            return self._field_activity_operations_reader.read_contacts(self._credential,field_activity_id,limit=limit)
        except Exception as exc:
            raise DispatcherConsoleError("Field-activity contacts are unavailable.") from exc

    def read_field_activity_traffic(self, field_activity_id: UUID, *, limit: int = 50) -> list[dict]:
        if self._field_activity_operations_reader is None:
            raise DispatcherConsoleError("Field-activity traffic reader is not configured.")
        try:
            return self._field_activity_operations_reader.read_traffic(self._credential,field_activity_id,limit=limit)
        except Exception as exc:
            raise DispatcherConsoleError("Field-activity traffic history is unavailable.") from exc

    def read_patrol_checkpoints(self, plan_id: UUID, *, limit: int = 100) -> list[dict]:
        if self._field_activity_operations_reader is None:
            raise DispatcherConsoleError("Patrol checkpoint reader is not configured.")
        try:
            return self._field_activity_operations_reader.read_checkpoints(self._credential,plan_id,limit=limit)
        except Exception as exc:
            raise DispatcherConsoleError("Patrol checkpoint history is unavailable.") from exc

    def read_patrol_coverage_evidence(self, plan_id: UUID) -> list[dict]:
        if self._field_activity_operations_reader is None:
            raise DispatcherConsoleError("Patrol coverage evidence reader is not configured.")
        try:
            return self._field_activity_operations_reader.read_coverage_evidence(
                self._credential, plan_id
            )
        except Exception as exc:
            raise DispatcherConsoleError("Patrol coverage evidence is unavailable.") from exc

    def read_field_activity_assistance(self, field_activity_id: UUID, *, limit: int = 50) -> list[dict]:
        if self._field_activity_operations_reader is None:
            raise DispatcherConsoleError("Field-assistance reader is not configured.")
        try:
            return self._field_activity_operations_reader.read_assistance(self._credential,field_activity_id,limit=limit)
        except Exception as exc:
            raise DispatcherConsoleError("Field-assistance history is unavailable.") from exc

    def request_field_activity_assistance(self, **command: Any) -> dict:
        if self._field_activity_service is None:
            raise DispatcherConsoleError("Field-activity commands are not configured.")
        try:
            return self._field_activity_service.request_assistance(self._credential, **command)
        except Exception as exc:
            raise DispatcherConsoleError("Field assistance request was not recorded.") from exc
