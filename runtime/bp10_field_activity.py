"""BP10 authorised field-activity commands over the canonical BP08 deployment port."""
from __future__ import annotations

from typing import Any
from uuid import UUID

from runtime.security import AuthorizationService, PrincipalKind


class FieldActivityError(RuntimeError):
    """A field-activity command could not be completed."""


class PostgresFieldActivityService:
    """Officer-authorised BP10 lifecycle boundary; persistence remains in PostgreSQL."""

    def __init__(
        self,
        authorization: AuthorizationService,
        principal_id: UUID,
        field_activity_port: Any,
        *,
        purpose: str = "police_workflow",
    ):
        if not isinstance(authorization, AuthorizationService):
            raise TypeError("authorization must be an AuthorizationService")
        if not isinstance(principal_id, UUID):
            raise TypeError("principal_id must be a UUID")
        required = (
            "start_field_activity",
            "record_field_activity_arrival",
            "complete_field_activity",
            "record_field_activity_attendance",
            "record_field_activity_movement",
            "record_field_activity_observation",
        )
        if not all(callable(getattr(field_activity_port, name, None)) for name in required):
            raise TypeError("field_activity_port does not implement the BP10 command contract")
        if purpose != "police_workflow":
            raise ValueError("field activity purpose must be police_workflow")
        self._authorization = authorization
        self._principal_id = principal_id
        self._port = field_activity_port
        self._purpose = purpose

    @staticmethod
    def _uuid(value: UUID, name: str) -> UUID:
        if not isinstance(value, UUID):
            raise ValueError(f"{name} must be a UUID")
        return value

    @staticmethod
    def _text(value: str, name: str, maximum: int = 500, *, optional: bool = False):
        if optional and value is None:
            return None
        if not isinstance(value, str) or not value.strip() or len(value) > maximum:
            raise ValueError(f"{name} is required")
        return value.strip()

    @staticmethod
    def _tick(value: int) -> int:
        if type(value) is not int or value < 0:
            raise ValueError("effective_tick must be a non-negative integer")
        return value

    def _actor(self, credential: str, action: str, resource: str) -> str:
        decision = self._authorization.decide(
            credential,
            action=action,
            resource=resource,
            purpose=self._purpose,
            expected_principal_id=self._principal_id,
            expected_principal_kind=PrincipalKind.OFFICER,
        )
        if not decision.allowed or type(decision.active_person_id) is not int or decision.active_person_id < 1:
            raise PermissionError("Access denied.")
        return f"officer-person:{decision.active_person_id}"

    def start(
        self,
        credential: str,
        *,
        field_activity_id: UUID,
        deployment_id: UUID,
        activity_type: str,
        reason: str,
        source_ref: str,
        idempotency_key: str,
        effective_tick: int,
        start_location_ref: str | None = None,
    ) -> dict:
        activity_id = self._uuid(field_activity_id, "field_activity_id")
        deployment_id = self._uuid(deployment_id, "deployment_id")
        if activity_type not in {
            "incident_response", "general_patrol", "directed_patrol", "foot_patrol",
            "mobile_patrol", "public_contact", "welfare_check", "traffic_activity",
            "scene_security", "assistance", "other",
        }:
            raise ValueError("Unsupported field activity type")
        reason = self._text(reason, "reason")
        source_ref = self._text(source_ref, "source_ref", 200)
        idempotency_key = self._text(idempotency_key, "idempotency_key", 128)
        tick = self._tick(effective_tick)
        if start_location_ref is not None:
            start_location_ref = self._text(start_location_ref, "start_location_ref", 200)
        actor_ref = self._actor(
            credential, "bp10.field_activity.start",
            f"dispatch-deployment:{deployment_id}",
        )
        try:
            result = self._port.start_field_activity(
                field_activity_id=activity_id,
                deployment_id=deployment_id,
                activity_type=activity_type,
                actor_ref=actor_ref,
                start_location_ref=start_location_ref,
                reason=reason,
                source_ref=source_ref,
                idempotency_key=idempotency_key,
                effective_tick=tick,
            )
            if not isinstance(result, dict) or result.get("status") != "en_route":
                raise FieldActivityError("BP10 start writer returned an invalid result")
            return result
        except (PermissionError, ValueError, FieldActivityError):
            raise
        except Exception as exc:
            raise FieldActivityError("Field activity departure could not be recorded") from exc

    def arrive(
        self,
        credential: str,
        *,
        field_activity_id: UUID,
        location_ref: str,
        reason: str,
        source_ref: str,
        idempotency_key: str,
        effective_tick: int,
    ) -> dict:
        activity_id = self._uuid(field_activity_id, "field_activity_id")
        location_ref = self._text(location_ref, "location_ref", 200)
        reason = self._text(reason, "reason")
        source_ref = self._text(source_ref, "source_ref", 200)
        idempotency_key = self._text(idempotency_key, "idempotency_key", 128)
        tick = self._tick(effective_tick)
        actor_ref = self._actor(
            credential, "bp10.field_activity.arrive", f"field-activity:{activity_id}"
        )
        try:
            result = self._port.record_field_activity_arrival(
                field_activity_id=activity_id,
                actor_ref=actor_ref,
                location_ref=location_ref,
                reason=reason,
                source_ref=source_ref,
                idempotency_key=idempotency_key,
                effective_tick=tick,
            )
            if not isinstance(result, dict) or result.get("status") != "on_scene":
                raise FieldActivityError("BP10 arrival writer returned an invalid result")
            return result
        except (PermissionError, ValueError, FieldActivityError):
            raise
        except Exception as exc:
            raise FieldActivityError("Field activity arrival could not be recorded") from exc


    def record_attendance(
        self,
        credential: str,
        *,
        field_activity_id: UUID,
        membership_id: UUID,
        attendance_status: str,
        reason: str,
        source_ref: str,
        idempotency_key: str,
        effective_tick: int,
    ) -> dict:
        activity_id = self._uuid(field_activity_id, "field_activity_id")
        membership_id = self._uuid(membership_id, "membership_id")
        if attendance_status not in {"present", "absent", "excused"}:
            raise ValueError("Unsupported attendance status")
        reason = self._text(reason, "reason")
        source_ref = self._text(source_ref, "source_ref", 200)
        idempotency_key = self._text(idempotency_key, "idempotency_key", 128)
        tick = self._tick(effective_tick)
        actor_ref = self._actor(
            credential, "bp10.field_activity.attendance",
            f"field-activity:{activity_id}",
        )
        try:
            result = self._port.record_field_activity_attendance(
                field_activity_id=activity_id,
                membership_id=membership_id,
                attendance_status=attendance_status,
                actor_ref=actor_ref,
                reason=reason,
                source_ref=source_ref,
                idempotency_key=idempotency_key,
                effective_tick=tick,
            )
            if (
                not isinstance(result, dict)
                or result.get("field_activity_id") != activity_id
                or result.get("membership_id") != membership_id
                or result.get("attendance_status") != attendance_status
            ):
                raise FieldActivityError("BP10 attendance writer returned an invalid result")
            return result
        except (PermissionError, ValueError, FieldActivityError):
            raise
        except Exception as exc:
            raise FieldActivityError("Field activity attendance could not be recorded") from exc

    def record_movement(
        self,
        credential: str,
        *,
        field_activity_id: UUID,
        from_location_ref: str,
        to_location_ref: str,
        reason: str,
        source_ref: str,
        idempotency_key: str,
        effective_tick: int,
    ) -> dict:
        activity_id = self._uuid(field_activity_id, "field_activity_id")
        from_location_ref = self._text(from_location_ref, "from_location_ref", 200)
        to_location_ref = self._text(to_location_ref, "to_location_ref", 200)
        if from_location_ref == to_location_ref:
            raise ValueError("Movement checkpoint must change location.")
        reason = self._text(reason, "reason")
        source_ref = self._text(source_ref, "source_ref", 200)
        idempotency_key = self._text(idempotency_key, "idempotency_key", 128)
        tick = self._tick(effective_tick)
        actor_ref = self._actor(
            credential, "bp10.field_activity.move", f"field-activity:{activity_id}"
        )
        try:
            result = self._port.record_field_activity_movement(
                field_activity_id=activity_id,
                from_location_ref=from_location_ref,
                to_location_ref=to_location_ref,
                actor_ref=actor_ref,
                reason=reason,
                source_ref=source_ref,
                idempotency_key=idempotency_key,
                effective_tick=tick,
            )
            if (
                not isinstance(result, dict)
                or result.get("field_activity_id") != activity_id
                or result.get("from_location_ref") != from_location_ref
                or result.get("to_location_ref") != to_location_ref
                or type(result.get("sequence_no")) is not int
                or result["sequence_no"] < 1
            ):
                raise FieldActivityError("BP10 movement writer returned an invalid result")
            return result
        except (PermissionError, ValueError, FieldActivityError):
            raise
        except Exception as exc:
            raise FieldActivityError("Field activity movement could not be recorded") from exc

    def record_observation(
        self,
        credential: str,
        *,
        observation_id: UUID,
        field_activity_id: UUID,
        observation_type: str,
        description: str,
        reason: str,
        source_ref: str,
        idempotency_key: str,
        effective_tick: int,
        subject_ref: str | None = None,
        location_ref: str | None = None,
    ) -> dict:
        observation_id = self._uuid(observation_id, "observation_id")
        activity_id = self._uuid(field_activity_id, "field_activity_id")
        allowed_types = {
            "community_contact", "suspicious_activity", "vehicle_observation",
            "premises_observation", "road_hazard", "public_safety_hazard",
            "welfare_concern", "traffic_condition", "other",
        }
        if observation_type not in allowed_types:
            raise ValueError("Unsupported field observation type")
        description = self._text(description, "description", 2000)
        if subject_ref is not None:
            subject_ref = self._text(subject_ref, "subject_ref", 200)
        if location_ref is not None:
            location_ref = self._text(location_ref, "location_ref", 200)
        reason = self._text(reason, "reason")
        source_ref = self._text(source_ref, "source_ref", 200)
        idempotency_key = self._text(idempotency_key, "idempotency_key", 128)
        tick = self._tick(effective_tick)
        actor_ref = self._actor(
            credential, "bp10.field_activity.observe", f"field-activity:{activity_id}"
        )
        try:
            result = self._port.record_field_activity_observation(
                observation_id=observation_id,
                field_activity_id=activity_id,
                observation_type=observation_type,
                description=description,
                subject_ref=subject_ref,
                location_ref=location_ref,
                actor_ref=actor_ref,
                reason=reason,
                source_ref=source_ref,
                idempotency_key=idempotency_key,
                effective_tick=tick,
            )
            if (
                not isinstance(result, dict)
                or result.get("observation_id") != observation_id
                or result.get("field_activity_id") != activity_id
                or result.get("observation_type") != observation_type
                or type(result.get("event_id")) is not int
                or result["event_id"] < 1
            ):
                raise FieldActivityError("BP10 observation writer returned an invalid result")
            return result
        except (PermissionError, ValueError, FieldActivityError):
            raise
        except Exception as exc:
            raise FieldActivityError("Field observation could not be recorded") from exc

    def complete(
        self,
        credential: str,
        *,
        field_activity_id: UUID,
        result_text: str,
        source_ref: str,
        idempotency_key: str,
        effective_tick: int,
    ) -> dict:
        activity_id = self._uuid(field_activity_id, "field_activity_id")
        result_text = self._text(result_text, "result_text", 1000)
        source_ref = self._text(source_ref, "source_ref", 200)
        idempotency_key = self._text(idempotency_key, "idempotency_key", 128)
        tick = self._tick(effective_tick)
        actor_ref = self._actor(
            credential, "bp10.field_activity.complete", f"field-activity:{activity_id}"
        )
        try:
            result = self._port.complete_field_activity(
                field_activity_id=activity_id,
                actor_ref=actor_ref,
                result=result_text,
                source_ref=source_ref,
                idempotency_key=idempotency_key,
                effective_tick=tick,
            )
            if not isinstance(result, dict) or result.get("status") != "completed":
                raise FieldActivityError("BP10 completion writer returned an invalid result")
            return result
        except (PermissionError, ValueError, FieldActivityError):
            raise
        except Exception as exc:
            raise FieldActivityError("Field activity completion could not be recorded") from exc


    def terminate(
        self, credential: str, *, field_activity_id: UUID, outcome: str,
        reason: str, source_ref: str, idempotency_key: str, effective_tick: int,
    ) -> dict:
        activity_id=self._uuid(field_activity_id,"field_activity_id")
        if outcome not in {"cancelled","unable"}: raise ValueError("Unsupported terminal outcome")
        reason=self._text(reason,"reason",1000)
        source_ref=self._text(source_ref,"source_ref",200)
        idempotency_key=self._text(idempotency_key,"idempotency_key",128)
        tick=self._tick(effective_tick)
        actor_ref=self._actor(credential,"bp10.field_activity.terminate",f"field-activity:{activity_id}")
        try:
            result=self._port.terminate_field_activity(
                field_activity_id=activity_id,outcome=outcome,actor_ref=actor_ref,
                reason=reason,source_ref=source_ref,idempotency_key=idempotency_key,effective_tick=tick,
            )
            if not isinstance(result,dict) or result.get("status")!=outcome:
                raise FieldActivityError("BP10 termination writer returned an invalid result")
            return result
        except (PermissionError,ValueError,FieldActivityError): raise
        except Exception as exc: raise FieldActivityError("Field activity termination could not be recorded") from exc

    def pause(
        self, credential: str, *, pause_id: UUID, field_activity_id: UUID,
        reason: str, source_ref: str, idempotency_key: str, effective_tick: int,
    ) -> dict:
        pause_id=self._uuid(pause_id,"pause_id")
        activity_id=self._uuid(field_activity_id,"field_activity_id")
        reason=self._text(reason,"reason",1000);source_ref=self._text(source_ref,"source_ref",200)
        idempotency_key=self._text(idempotency_key,"idempotency_key",128);tick=self._tick(effective_tick)
        actor_ref=self._actor(credential,"bp10.field_activity.pause",f"field-activity:{activity_id}")
        try:
            result=self._port.pause_field_activity(
                pause_id=pause_id,field_activity_id=activity_id,actor_ref=actor_ref,
                reason=reason,source_ref=source_ref,idempotency_key=idempotency_key,effective_tick=tick,
            )
            if not isinstance(result,dict) or result.get("pause_state")!="paused":
                raise FieldActivityError("BP10 pause writer returned an invalid result")
            return result
        except (PermissionError,ValueError,FieldActivityError): raise
        except Exception as exc: raise FieldActivityError("Field activity could not be paused") from exc

    def resume(
        self, credential: str, *, pause_id: UUID, reason: str,
        source_ref: str, idempotency_key: str, effective_tick: int,
    ) -> dict:
        pause_id=self._uuid(pause_id,"pause_id")
        reason=self._text(reason,"reason",1000);source_ref=self._text(source_ref,"source_ref",200)
        idempotency_key=self._text(idempotency_key,"idempotency_key",128);tick=self._tick(effective_tick)
        actor_ref=self._actor(credential,"bp10.field_activity.resume",f"field-activity-pause:{pause_id}")
        try:
            result=self._port.resume_field_activity(
                pause_id=pause_id,actor_ref=actor_ref,reason=reason,source_ref=source_ref,
                idempotency_key=idempotency_key,effective_tick=tick,
            )
            if not isinstance(result,dict) or result.get("pause_state")!="resumed" or result.get("field_activity_status") not in {"en_route","on_scene"}:
                raise FieldActivityError("BP10 resume writer returned an invalid result")
            return result
        except (PermissionError,ValueError,FieldActivityError): raise
        except Exception as exc: raise FieldActivityError("Field activity could not be resumed") from exc

    def handover_automatically(
        self, credential: str, *, field_activity_id: UUID, receiving_deployment_id: UUID,
        reason: str, source_ref: str, idempotency_key: str, effective_tick: int,
    ) -> dict:
        activity_id=self._uuid(field_activity_id,"field_activity_id")
        deployment_id=self._uuid(receiving_deployment_id,"receiving_deployment_id")
        reason=self._text(reason,"reason",1000);source_ref=self._text(source_ref,"source_ref",200)
        if len(reason)<10: raise ValueError("handover reason must contain at least 10 characters")
        idempotency_key=self._text(idempotency_key,"idempotency_key",128);tick=self._tick(effective_tick)
        self._actor(credential,"bp10.field_activity.handover",f"field-activity:{activity_id}")
        try:
            result=self._port.handover_field_activity_automatically(
                field_activity_id=activity_id,receiving_deployment_id=deployment_id,
                reason=reason,source_ref=source_ref,idempotency_key=idempotency_key,effective_tick=tick,
            )
            if not isinstance(result,dict) or result.get("status")!="handed_over" or result.get("field_activity_id")!=activity_id:
                raise FieldActivityError("BP10 handover writer returned an invalid result")
            return result
        except (PermissionError,ValueError,FieldActivityError): raise
        except Exception as exc: raise FieldActivityError("Field activity handover could not be completed") from exc
