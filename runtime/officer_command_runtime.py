"""Authenticated officer command entry point for the text-first police simulation.

This boundary is deliberately separate from the player command router: an
officer session is required for operational dispatch and patrol review.
"""
from __future__ import annotations

import shlex
from dataclasses import dataclass
from typing import Any, Callable
from uuid import UUID

from runtime.application import create_postgres_dispatcher_application
from runtime.security import PrincipalKind


@dataclass(frozen=True, slots=True)
class OfficerCommandResult:
    ok: bool
    output: str


class OfficerCommandRuntime:
    """Verify an officer session, then route a small canonical command grammar."""

    def __init__(
        self,
        connect: Callable[[], Any],
        verifier: Any,
        authorization: Any,
        *,
        application_factory: Callable[..., Any] = create_postgres_dispatcher_application,
    ):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        if not callable(getattr(verifier, "verify", None)):
            raise TypeError("verifier must provide verify(credential)")
        if not callable(getattr(authorization, "decide", None)):
            raise TypeError("authorization must provide decide")
        if not callable(application_factory):
            raise TypeError("application_factory must be callable")
        self._connect = connect
        self._verifier = verifier
        self._authorization = authorization
        self._application_factory = application_factory

    def execute(self, credential: str, command_text: str) -> OfficerCommandResult:
        """Execute one officer command without accepting identity from command text."""
        if not isinstance(credential, str) or not credential.strip():
            return OfficerCommandResult(False, "Access denied.")
        if not isinstance(command_text, str) or not command_text.strip():
            return OfficerCommandResult(False, "Enter a command: dispatch or patrol review <activity-uuid>.")
        try:
            session = self._verifier.verify(credential)
            if (
                session is None
                or session.principal_kind != PrincipalKind.OFFICER
                or not isinstance(session.principal_id, UUID)
                or type(session.active_person_id) is not int
                or session.active_person_id < 1
            ):
                return OfficerCommandResult(False, "Access denied.")

            parts = shlex.split(command_text, posix=True)
            if not parts:
                return OfficerCommandResult(False, "Enter an officer command.")
            if parts == ["help"]:
                return OfficerCommandResult(
                    True,
                    "Officer commands\n  dispatch  Show the authorised dispatch board"
                    "\n  patrol review <activity-uuid>  Review an active or completed field activity",
                )
            application = self._application_factory(
                self._connect, self._authorization, session.principal_id, credential
            )
            if parts == ["dispatch"]:
                snapshot = application.console.snapshot()
                return OfficerCommandResult(True, application.console.render(snapshot))
            if len(parts) == 3 and parts[:2] == ["patrol", "review"]:
                try:
                    activity_id = UUID(parts[2])
                except (ValueError, AttributeError):
                    return OfficerCommandResult(False, "Use patrol review <valid-activity-uuid>.")
                review = application.console.review_field_activity(activity_id)
                return OfficerCommandResult(
                    True, application.console.render_field_activity_review(review)
                )
            return OfficerCommandResult(
                False,
                "Unknown officer command. Use help, dispatch, or patrol review <activity-uuid>.",
            )
        except Exception:
            # Database, authorization, and internal details must not reach command output.
            return OfficerCommandResult(False, "Officer command unavailable.")
