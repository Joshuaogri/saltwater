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
            "submit_field_activity_report",
            "review_field_activity_report",
            "field_activity_report_history",
            "request_field_activity_external_handoff",
            "field_activity_external_handoff_history",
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


    def submit_report(
        self, credential: str, *, report_id: UUID, field_activity_id: UUID,
        report_version: int, supersedes_report_id: UUID | None, narrative: str,
        reason: str, source_ref: str, idempotency_key: str, effective_tick: int,
    ) -> dict:
        report_id = self._uuid(report_id, "report_id")
        activity_id = self._uuid(field_activity_id, "field_activity_id")
        if supersedes_report_id is not None:
            supersedes_report_id = self._uuid(supersedes_report_id, "supersedes_report_id")
        if type(report_version) is not int or report_version < 1:
            raise ValueError("report_version must be a positive integer")
        narrative = self._text(narrative, "narrative", 10000)
        if len(narrative) < 20:
            raise ValueError("narrative must contain at least 20 characters")
        reason = self._text(reason, "reason", 1000)
        source_ref = self._text(source_ref, "source_ref", 200)
        idempotency_key = self._text(idempotency_key, "idempotency_key", 128)
        tick = self._tick(effective_tick)
        actor_ref = self._actor(
            credential, "bp10.field_activity.report.submit", f"field-activity:{activity_id}"
        )
        try:
            result = self._port.submit_field_activity_report(
                report_id=report_id, field_activity_id=activity_id,
                report_version=report_version, supersedes_report_id=supersedes_report_id,
                narrative=narrative, actor_ref=actor_ref, reason=reason,
                source_ref=source_ref, idempotency_key=idempotency_key,
                effective_tick=tick,
            )
            if (
                not isinstance(result, dict)
                or result.get("report_id") != report_id
                or result.get("report_version") != report_version
                or type(result.get("activity_end_tick")) is not int
                or type(result.get("submitted_tick")) is not int
                or type(result.get("event_id")) is not int
                or result["event_id"] < 1
            ):
                raise FieldActivityError("BP10 report writer returned an invalid result")
            return result
        except (PermissionError, ValueError, FieldActivityError):
            raise
        except Exception as exc:
            raise FieldActivityError("Field report could not be submitted") from exc

    def review_report(
        self, credential: str, *, review_id: UUID, report_id: UUID,
        decision: str, reason: str, source_ref: str,
        idempotency_key: str, effective_tick: int,
    ) -> dict:
        review_id = self._uuid(review_id, "review_id")
        report_id = self._uuid(report_id, "report_id")
        if decision not in {"accepted", "returned"}:
            raise ValueError("Unsupported field report review decision")
        reason = self._text(reason, "reason", 1000)
        source_ref = self._text(source_ref, "source_ref", 200)
        idempotency_key = self._text(idempotency_key, "idempotency_key", 128)
        tick = self._tick(effective_tick)
        reviewer_actor_ref = self._actor(
            credential, "bp10.field_activity.report.review", f"field-report:{report_id}"
        )
        try:
            result = self._port.review_field_activity_report(
                review_id=review_id, report_id=report_id, decision=decision,
                reviewer_actor_ref=reviewer_actor_ref, reason=reason,
                source_ref=source_ref, idempotency_key=idempotency_key,
                effective_tick=tick,
            )
            if (
                not isinstance(result, dict)
                or result.get("review_id") != review_id
                or result.get("report_id") != report_id
                or result.get("decision") != decision
                or type(result.get("reviewed_tick")) is not int
                or type(result.get("event_id")) is not int
                or result["event_id"] < 1
            ):
                raise FieldActivityError("BP10 report review writer returned an invalid result")
            return result
        except (PermissionError, ValueError, FieldActivityError):
            raise
        except Exception as exc:
            raise FieldActivityError("Field report review could not be recorded") from exc

    def report_history(
        self, credential: str, *, field_activity_id: UUID, limit: int = 20,
    ) -> list[dict]:
        activity_id = self._uuid(field_activity_id, "field_activity_id")
        if type(limit) is not int or not 1 <= limit <= 100:
            raise ValueError("report history limit must be between 1 and 100")
        self._actor(
            credential, "bp10.field_activity.report.read", f"field-activity:{activity_id}"
        )
        try:
            return self._port.field_activity_report_history(activity_id, limit)
        except PermissionError:
            raise
        except Exception as exc:
            raise FieldActivityError("Field report history could not be read") from exc

    def refer_external_work(
        self, credential: str, *, handoff_id: UUID, field_activity_id: UUID,
        target_division: str, handoff_kind: str, source_refs: tuple[str, ...] | list[str],
        authority_ref: str, reason: str, source_ref: str,
        idempotency_key: str, effective_tick: int,
    ) -> dict:
        handoff_id = self._uuid(handoff_id, "handoff_id")
        activity_id = self._uuid(field_activity_id, "field_activity_id")
        owner_kinds = {
            "BP15": "case_referral", "BP16": "investigation_referral",
            "BP19": "interview_referral", "BP20": "surveillance_referral",
            "BP21": "intelligence_referral", "BP22": "scene_protection",
            "BP23": "exhibit_referral", "BP25": "arrest_referral",
            "BP26": "custody_referral", "BP30": "interagency_authority_request",
            "BP31": "professional_standards_referral",
            "BP35": "environment_disruption_report",
            "BP41": "performance_metric_source", "BP42": "access_control_request",
        }
        if target_division not in owner_kinds or owner_kinds[target_division] != handoff_kind:
            raise ValueError("External handoff kind does not match its owning division")
        if not isinstance(source_refs, (tuple, list)) or not 1 <= len(source_refs) <= 12:
            raise ValueError("External handoff requires between one and twelve source references")
        refs = tuple(self._text(ref, "source_ref", 200) for ref in source_refs)
        if len(set(refs)) != len(refs):
            raise ValueError("External handoff source references must be unique")
        authority_ref = self._text(authority_ref, "authority_ref", 200)
        reason = self._text(reason, "reason", 1000)
        source_ref = self._text(source_ref, "source_ref", 200)
        idempotency_key = self._text(idempotency_key, "idempotency_key", 128)
        tick = self._tick(effective_tick)
        actor_ref = self._actor(
            credential, "bp10.field_activity.external_handoff.request",
            f"field-activity:{activity_id}",
        )
        try:
            result = self._port.request_field_activity_external_handoff(
                handoff_id=handoff_id, field_activity_id=activity_id,
                target_division=target_division, handoff_kind=handoff_kind,
                source_refs=refs, authority_ref=authority_ref, actor_ref=actor_ref,
                reason=reason, source_ref=source_ref,
                idempotency_key=idempotency_key, effective_tick=tick,
            )
            if (
                not isinstance(result, dict)
                or result.get("handoff_id") != handoff_id
                or result.get("target_division") != target_division
                or result.get("handoff_state") != "queued"
                or type(result.get("requested_tick")) is not int
                or type(result.get("event_id")) is not int
                or result["event_id"] < 1
            ):
                raise FieldActivityError("BP10 external handoff writer returned an invalid result")
            return result
        except (PermissionError, ValueError, FieldActivityError):
            raise
        except Exception as exc:
            raise FieldActivityError("External operational referral could not be queued") from exc

    def external_handoff_history(
        self, credential: str, *, field_activity_id: UUID, limit: int = 20,
    ) -> list[dict]:
        activity_id = self._uuid(field_activity_id, "field_activity_id")
        if type(limit) is not int or not 1 <= limit <= 100:
            raise ValueError("external handoff history limit must be between 1 and 100")
        self._actor(
            credential, "bp10.field_activity.external_handoff.read",
            f"field-activity:{activity_id}",
        )
        try:
            return self._port.field_activity_external_handoff_history(activity_id, limit)
        except PermissionError:
            raise
        except Exception as exc:
            raise FieldActivityError("External operational referral history could not be read") from exc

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


    def start_contact(
        self, credential: str, *, contact_id: UUID, field_activity_id: UUID,
        contact_kind: str, person_ref: str | None, identity_status: str,
        contact_basis: str, consent_state: str, detention_state: str,
        detention_authority_ref: str | None, location_ref: str,
        source_ref: str, idempotency_key: str, effective_tick: int,
    ) -> dict:
        contact_id=self._uuid(contact_id,"contact_id")
        activity_id=self._uuid(field_activity_id,"field_activity_id")
        if contact_kind not in {"public_assistance","welfare_check","voluntary_enquiry","traffic_contact","other"}:
            raise ValueError("Unsupported contact kind")
        if identity_status not in {"unknown","self_reported","document_supported","independently_confirmed"}:
            raise ValueError("Unsupported identity status")
        if (person_ref is None) != (identity_status=="unknown"):
            raise ValueError("Unknown identity must not be assigned a person reference")
        if consent_state not in {"not_applicable","unknown","given","declined","withdrawn"}:
            raise ValueError("Unsupported consent state")
        if detention_state not in {"not_detained","detained_under_separate_authority"}:
            raise ValueError("Unsupported detention state")
        if (detention_state=="detained_under_separate_authority") != (detention_authority_ref is not None):
            raise ValueError("Detention requires a separate authority reference")
        if person_ref is not None: person_ref=self._text(person_ref,"person_ref",200)
        if detention_authority_ref is not None: detention_authority_ref=self._text(detention_authority_ref,"detention_authority_ref",240)
        basis=self._text(contact_basis,"contact_basis",1000)
        location=self._text(location_ref,"location_ref",200)
        source_ref=self._text(source_ref,"source_ref",200)
        idempotency_key=self._text(idempotency_key,"idempotency_key",128)
        tick=self._tick(effective_tick)
        actor_ref=self._actor(credential,"bp10.field_activity.contact.start",f"field-activity:{activity_id}")
        try:
            result=self._port.start_field_activity_contact(
                contact_id=contact_id,field_activity_id=activity_id,contact_kind=contact_kind,
                person_ref=person_ref,identity_status=identity_status,contact_basis=basis,
                consent_state=consent_state,detention_state=detention_state,
                detention_authority_ref=detention_authority_ref,location_ref=location,
                actor_ref=actor_ref,source_ref=source_ref,idempotency_key=idempotency_key,effective_tick=tick,
            )
            if not isinstance(result,dict) or result.get("contact_state")!="open":
                raise FieldActivityError("BP10 contact writer returned an invalid result")
            return result
        except (PermissionError,ValueError,FieldActivityError): raise
        except Exception as exc: raise FieldActivityError("Public contact could not be recorded") from exc

    def end_contact(
        self, credential: str, *, contact_id: UUID, outcome: str, location_ref: str,
        source_ref: str, idempotency_key: str, effective_tick: int,
    ) -> dict:
        contact_id=self._uuid(contact_id,"contact_id")
        outcome=self._text(outcome,"outcome",1000);location=self._text(location_ref,"location_ref",200)
        source_ref=self._text(source_ref,"source_ref",200);idempotency_key=self._text(idempotency_key,"idempotency_key",128)
        tick=self._tick(effective_tick)
        actor_ref=self._actor(credential,"bp10.field_activity.contact.end",f"field-activity-contact:{contact_id}")
        try:
            result=self._port.end_field_activity_contact(
                contact_id=contact_id,outcome=outcome,location_ref=location,actor_ref=actor_ref,
                source_ref=source_ref,idempotency_key=idempotency_key,effective_tick=tick,
            )
            if not isinstance(result,dict) or result.get("contact_state")!="ended":
                raise FieldActivityError("BP10 contact closure returned an invalid result")
            return result
        except (PermissionError,ValueError,FieldActivityError): raise
        except Exception as exc: raise FieldActivityError("Public contact could not be closed") from exc

    def start_traffic_event(
        self, credential: str, *, traffic_event_id: UUID, contact_id: UUID,
        vehicle_ref: str, observed_registration: str | None, registration_check_ref: str | None,
        stop_reason: str, safe_location_ref: str, authority_ref: str,
        source_ref: str, idempotency_key: str, effective_tick: int,
    ) -> dict:
        traffic_id=self._uuid(traffic_event_id,"traffic_event_id");contact_id=self._uuid(contact_id,"contact_id")
        vehicle_ref=self._text(vehicle_ref,"vehicle_ref",200)
        if observed_registration is not None: observed_registration=self._text(observed_registration,"observed_registration",40)
        if registration_check_ref is not None: registration_check_ref=self._text(registration_check_ref,"registration_check_ref",240)
        reason=self._text(stop_reason,"stop_reason",1000);safe_location=self._text(safe_location_ref,"safe_location_ref",200)
        authority_ref=self._text(authority_ref,"authority_ref",200);source_ref=self._text(source_ref,"source_ref",200)
        idempotency_key=self._text(idempotency_key,"idempotency_key",128);tick=self._tick(effective_tick)
        actor_ref=self._actor(credential,"bp10.field_activity.traffic.start",f"field-activity-contact:{contact_id}")
        try:
            result=self._port.start_field_activity_traffic_event(
                traffic_event_id=traffic_id,contact_id=contact_id,vehicle_ref=vehicle_ref,
                observed_registration=observed_registration,registration_check_ref=registration_check_ref,
                stop_reason=reason,safe_location_ref=safe_location,authority_ref=authority_ref,
                actor_ref=actor_ref,source_ref=source_ref,idempotency_key=idempotency_key,effective_tick=tick,
            )
            if not isinstance(result,dict) or result.get("traffic_state")!="active":
                raise FieldActivityError("BP10 traffic writer returned an invalid result")
            return result
        except (PermissionError,ValueError,FieldActivityError): raise
        except Exception as exc: raise FieldActivityError("Traffic activity could not be recorded") from exc

    def end_traffic_event(
        self, credential: str, *, traffic_event_id: UUID, outcome: str,
        incident_ref: str | None, source_ref: str, idempotency_key: str, effective_tick: int,
    ) -> dict:
        traffic_id=self._uuid(traffic_event_id,"traffic_event_id")
        if outcome not in {"ended","collision_referred","abandoned"}: raise ValueError("Unsupported traffic outcome")
        if (outcome=="collision_referred") != (incident_ref is not None):
            raise ValueError("Collision referral requires a BP12 incident reference")
        if incident_ref is not None: incident_ref=self._text(incident_ref,"incident_ref",200)
        source_ref=self._text(source_ref,"source_ref",200);idempotency_key=self._text(idempotency_key,"idempotency_key",128)
        tick=self._tick(effective_tick)
        actor_ref=self._actor(credential,"bp10.field_activity.traffic.end",f"field-activity-traffic:{traffic_id}")
        try:
            result=self._port.end_field_activity_traffic_event(
                traffic_event_id=traffic_id,outcome=outcome,incident_ref=incident_ref,
                actor_ref=actor_ref,source_ref=source_ref,idempotency_key=idempotency_key,effective_tick=tick,
            )
            if not isinstance(result,dict) or result.get("traffic_state")!=outcome:
                raise FieldActivityError("BP10 traffic closure returned an invalid result")
            return result
        except (PermissionError,ValueError,FieldActivityError): raise
        except Exception as exc: raise FieldActivityError("Traffic activity could not be closed") from exc

    def record_checkpoint(
        self, credential: str, *, checkpoint_event_id: UUID, plan_id: UUID,
        beat_id: UUID, field_activity_id: UUID, checkpoint_ref: str, result: str,
        reason: str, source_ref: str, idempotency_key: str, effective_tick: int,
    ) -> dict:
        checkpoint_id=self._uuid(checkpoint_event_id,"checkpoint_event_id")
        plan_id=self._uuid(plan_id,"plan_id");beat_id=self._uuid(beat_id,"beat_id")
        activity_id=self._uuid(field_activity_id,"field_activity_id")
        if result not in {"reached","missed"}: raise ValueError("Unsupported checkpoint result")
        checkpoint_ref=self._text(checkpoint_ref,"checkpoint_ref",200)
        reason=self._text(reason,"reason",1000);source_ref=self._text(source_ref,"source_ref",200)
        idempotency_key=self._text(idempotency_key,"idempotency_key",128);tick=self._tick(effective_tick)
        actor_ref=self._actor(credential,"bp10.patrol.checkpoint.record",f"coverage-plan:{plan_id}/beat:{beat_id}")
        try:
            record=self._port.record_patrol_checkpoint(
                checkpoint_event_id=checkpoint_id,plan_id=plan_id,beat_id=beat_id,
                field_activity_id=activity_id,checkpoint_ref=checkpoint_ref,result=result,
                actor_ref=actor_ref,reason=reason,source_ref=source_ref,
                idempotency_key=idempotency_key,effective_tick=tick,
            )
            if not isinstance(record,dict) or record.get("checkpoint_result")!=result:
                raise FieldActivityError("BP10 checkpoint writer returned an invalid result")
            return record
        except (PermissionError,ValueError,FieldActivityError): raise
        except Exception as exc: raise FieldActivityError("Patrol checkpoint could not be recorded") from exc


    def request_assistance(
        self, credential: str, *, assistance_request_id: UUID, field_activity_id: UUID,
        request_kind: str, urgency: str, reason: str, location_ref: str,
        source_ref: str, idempotency_key: str, effective_tick: int,
    ) -> dict:
        request_id=self._uuid(assistance_request_id,"assistance_request_id")
        activity_id=self._uuid(field_activity_id,"field_activity_id")
        if request_kind not in {"backup","medical","supervisor","specialist","distress","interagency"}:
            raise ValueError("Unsupported assistance request kind")
        if urgency not in {"routine","urgent","emergency"}:
            raise ValueError("Unsupported assistance urgency")
        if request_kind=="distress" and urgency!="emergency":
            raise ValueError("Officer distress requests must be emergency priority")
        reason=self._text(reason,"reason",1000);location=self._text(location_ref,"location_ref",200)
        source_ref=self._text(source_ref,"source_ref",200);idempotency_key=self._text(idempotency_key,"idempotency_key",128)
        tick=self._tick(effective_tick)
        actor_ref=self._actor(credential,"bp10.field_activity.assistance.request",f"field-activity:{activity_id}")
        try:
            result=self._port.request_field_activity_assistance(
                assistance_request_id=request_id,field_activity_id=activity_id,
                request_kind=request_kind,urgency=urgency,reason=reason,location_ref=location,
                actor_ref=actor_ref,source_ref=source_ref,idempotency_key=idempotency_key,effective_tick=tick,
            )
            if not isinstance(result,dict) or result.get("request_state")!="requested":
                raise FieldActivityError("BP10 assistance writer returned an invalid result")
            return result
        except (PermissionError,ValueError,FieldActivityError): raise
        except Exception as exc: raise FieldActivityError("Field assistance request could not be recorded") from exc
