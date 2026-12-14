"""Authenticated officer command entry point for Saltwater's text-first patrol workflow.

Credentials and actor identity are supplied only by trusted host context. All
field-operation commands delegate to the BP42-authorised dispatcher console.
"""
from __future__ import annotations

import shlex
from datetime import datetime, timezone
from dataclasses import dataclass
from typing import Any, Callable
from uuid import UUID

from runtime.application import create_postgres_dispatcher_application
from runtime.bp12_incident_service import PostgresIncidentService
from runtime.security import PrincipalKind, PrincipalStatus, SessionStatus


@dataclass(frozen=True, slots=True)
class OfficerCommandResult:
    ok: bool
    output: str


class OfficerCommandRuntime:
    """Verify an officer session, validate command grammar, then execute it."""

    _OPERATIONS = {
        "start": ("start_field_activity",
            {"field_activity_id", "deployment_id", "activity_type", "reason", "source_ref", "idempotency_key", "effective_tick"},
            {"start_location_ref"}, "Patrol departure"),
        "attendance": ("record_field_activity_attendance",
            {"field_activity_id", "membership_id", "attendance_status", "reason", "source_ref", "idempotency_key", "effective_tick"},
            set(), "Crew attendance"),
        "move": ("record_field_activity_movement",
            {"field_activity_id", "from_location_ref", "to_location_ref", "reason", "source_ref", "idempotency_key", "effective_tick"},
            set(), "Movement checkpoint"),
        "observe": ("record_field_activity_observation",
            {"observation_id", "field_activity_id", "observation_type", "description", "reason", "source_ref", "idempotency_key", "effective_tick"},
            {"subject_ref", "location_ref"}, "Field observation"),
        "arrive": ("record_field_activity_arrival",
            {"field_activity_id", "location_ref", "reason", "source_ref", "idempotency_key", "effective_tick"},
            set(), "Patrol arrival"),
        "complete": ("complete_field_activity",
            {"field_activity_id", "result_text", "source_ref", "idempotency_key", "effective_tick"},
            set(), "Patrol completion"),
    }
    _UUID_FIELDS = {"field_activity_id", "deployment_id", "membership_id", "observation_id"}

    def __init__(self, connect: Callable[[], Any], verifier: Any, authorization: Any,
                 *, application_factory: Callable[..., Any] = create_postgres_dispatcher_application,
                 incident_service_factory: Callable[..., Any] = PostgresIncidentService):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        if not callable(getattr(verifier, "verify", None)):
            raise TypeError("verifier must provide verify(credential)")
        if not callable(getattr(authorization, "decide", None)):
            raise TypeError("authorization must provide decide")
        if not callable(application_factory):
            raise TypeError("application_factory must be callable")
        if not callable(incident_service_factory):
            raise TypeError("incident_service_factory must be callable")
        self._connect = connect
        self._verifier = verifier
        self._authorization = authorization
        self._application_factory = application_factory
        self._incident_service_factory = incident_service_factory

    @staticmethod
    def _parse_arguments(tokens: list[str], required: set[str], optional: set[str]) -> dict[str, str]:
        values: dict[str, str] = {}
        allowed = required | optional
        for token in tokens:
            if "=" not in token:
                raise ValueError("Arguments must use key=value syntax.")
            key, value = token.split("=", 1)
            if key not in allowed or key in values or not value.strip():
                raise ValueError("Unknown, duplicate or empty command argument.")
            values[key] = value
        if required - values.keys():
            raise ValueError("Required command arguments are missing.")
        return values

    @classmethod
    def _coerce_arguments(cls, values: dict[str, str]) -> dict[str, Any]:
        converted: dict[str, Any] = {}
        for key, value in values.items():
            if key in cls._UUID_FIELDS:
                try:
                    converted[key] = UUID(value)
                except ValueError as exc:
                    raise ValueError(f"{key} must be a UUID.") from exc
            elif key == "effective_tick":
                try:
                    converted[key] = int(value)
                except ValueError as exc:
                    raise ValueError("effective_tick must be a non-negative integer.") from exc
                if converted[key] < 0:
                    raise ValueError("effective_tick must be a non-negative integer.")
            else:
                converted[key] = value
        return converted

    @staticmethod
    def _render_operation(label: str, result: Any) -> str:
        if not isinstance(result, dict):
            raise ValueError("Operation returned an invalid result.")
        status = result.get("status") or result.get("attendance_status") or "recorded"
        identity = result.get("field_activity_id") or result.get("observation_id") or "withheld"
        return f"{label} recorded. Activity: {identity}. Status: {status}."

    def execute(self, credential: str, command_text: str) -> OfficerCommandResult:
        """Execute one officer command without accepting identity from command text."""
        if not isinstance(credential, str) or not credential.strip():
            return OfficerCommandResult(False, "Access denied.")
        if not isinstance(command_text, str) or not command_text.strip():
            return OfficerCommandResult(False, "Enter an officer command. Use help for commands.")
        try:
            session = self._verifier.verify(credential)
            if (session is None or session.principal_kind != PrincipalKind.OFFICER
                    or not isinstance(session.principal_id, UUID)
                    or session.principal_status != PrincipalStatus.ACTIVE
                    or session.session_status != SessionStatus.ACTIVE
                    or "officer" not in session.roles
                    or type(session.active_person_id) is not int or session.active_person_id < 1
                    or not isinstance(session.issued_at, datetime)
                    or not isinstance(session.expires_at, datetime)
                    or session.issued_at.tzinfo is None or session.expires_at.tzinfo is None
                    or session.issued_at.utcoffset() is None or session.expires_at.utcoffset() is None
                    or datetime.now(timezone.utc) < session.issued_at
                    or datetime.now(timezone.utc) >= session.expires_at):
                return OfficerCommandResult(False, "Access denied.")

            parts = shlex.split(command_text, posix=True)
            if not parts:
                return OfficerCommandResult(False, "Enter an officer command.")
            if parts == ["help"]:
                return OfficerCommandResult(True,
                    "Officer commands\n"
                    "  dispatch\n"
                    "  incident report source_type=<police_call|officer_report|other> source_record_id=<source-ref> narrative=<quoted-report> idempotency_key=<key> [caller_identity_state=<state>] [category_code=<code>] [priority=<1-5>] [severity_code=<level>] [location_raw=<quoted-location>] [location_ref=<ref>] [location_type=<type>] [location_confidence=<level>]\n"
                    "  patrol review activity_id=<uuid>\n"
                    "  patrol start field_activity_id=<uuid> deployment_id=<uuid> activity_type=<type> reason=<text> source_ref=<ref> idempotency_key=<key> effective_tick=<tick> [start_location_ref=<ref>]\n"
                    "  patrol attendance field_activity_id=<uuid> membership_id=<uuid> attendance_status=<present|absent|excused> reason=<text> source_ref=<ref> idempotency_key=<key> effective_tick=<tick>\n"
                    "  patrol move field_activity_id=<uuid> from_location_ref=<ref> to_location_ref=<ref> reason=<text> source_ref=<ref> idempotency_key=<key> effective_tick=<tick>\n"
                    "  patrol observe observation_id=<uuid> field_activity_id=<uuid> observation_type=<type> description=<text> reason=<text> source_ref=<ref> idempotency_key=<key> effective_tick=<tick> [subject_ref=<ref>] [location_ref=<ref>]\n"
                    "  patrol arrive field_activity_id=<uuid> location_ref=<ref> reason=<text> source_ref=<ref> idempotency_key=<key> effective_tick=<tick>\n"
                    "  patrol complete field_activity_id=<uuid> result_text=<text> source_ref=<ref> idempotency_key=<key> effective_tick=<tick>\n"
                    "Quote multi-word values. Use a new idempotency key for a new action.")

            if parts == ["dispatch"]:
                operation = ("dispatch", None)
            elif len(parts) >= 3 and parts[:2] == ["incident", "report"]:
                required = {"source_type", "source_record_id", "narrative", "idempotency_key"}
                optional = {"caller_identity_state", "category_code", "priority", "severity_code",
                            "location_raw", "location_ref", "location_type", "location_confidence"}
                args = self._parse_arguments(parts[2:], required, optional)
                if "priority" in args:
                    try:
                        args["priority"] = int(args["priority"])
                    except ValueError as exc:
                        raise ValueError("priority must be an integer from 1 to 5.") from exc
                    if not 1 <= args["priority"] <= 5:
                        raise ValueError("priority must be an integer from 1 to 5.")
                operation = ("incident", args)
            elif len(parts) >= 3 and parts[:2] == ["patrol", "review"]:
                args = self._parse_arguments(parts[2:], {"activity_id"}, set())
                try:
                    operation = ("review", UUID(args["activity_id"]))
                except ValueError as exc:
                    raise ValueError("activity_id must be a UUID.") from exc
            elif len(parts) >= 3 and parts[0] == "patrol" and parts[1] in self._OPERATIONS:
                method, required, optional, label = self._OPERATIONS[parts[1]]
                args = self._coerce_arguments(self._parse_arguments(parts[2:], required, optional))
                operation = ("field", (method, args, label))
            else:
                return OfficerCommandResult(False, "Unknown officer command. Use help, dispatch, or a patrol operation.")

            if operation[0] == "incident":
                incident_service = self._incident_service_factory(
                    self._connect, self._authorization, session.principal_id
                )
                incident_id = incident_service.create(
                    credential, **operation[1]
                )
                return OfficerCommandResult(True, f"Incident recorded. Incident ID: {incident_id}.")

            # Only construct the dispatch application for validated dispatch/patrol commands.
            application = self._application_factory(
                self._connect, self._authorization, session.principal_id, credential
            )
            if operation[0] == "dispatch":
                return OfficerCommandResult(True, application.console.render(application.console.snapshot()))
            if operation[0] == "review":
                review = application.console.review_field_activity(operation[1])
                return OfficerCommandResult(True, application.console.render_field_activity_review(review))
            method, args, label = operation[1]
            result = getattr(application.console, method)(**args)
            return OfficerCommandResult(True, self._render_operation(label, result))
        except (ValueError, TypeError) as exc:
            return OfficerCommandResult(False, f"Invalid officer command: {exc}")
        except Exception:
            # Database, authorization, and internal details must not reach command output.
            return OfficerCommandResult(False, "Officer command unavailable.")
