"""Trusted host adapter for authenticated Saltwater officer commands."""
from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timezone
from typing import Protocol, runtime_checkable

from runtime.officer_command_runtime import OfficerCommandRuntime


@dataclass(frozen=True, slots=True)
class OfficerHostCommandRequest:
    """Model-controlled request: one command string and optional request reference."""
    command_text: str
    request_reference: str | None = None

    def __post_init__(self) -> None:
        if not isinstance(self.command_text, str):
            raise TypeError("command_text must be text")
        if not self.command_text or len(self.command_text) > 2048:
            raise ValueError("officer command must contain 1-2048 characters")
        if any(ord(char) < 32 and char not in "\t" for char in self.command_text):
            raise ValueError("control characters are not permitted")
        if self.request_reference is not None and (
            not isinstance(self.request_reference, str)
            or not self.request_reference.strip()
            or len(self.request_reference) > 128
        ):
            raise ValueError("request reference must be 1-128 nonblank characters")


@dataclass(frozen=True, slots=True)
class OfficerHostCommandResponse:
    ok: bool
    message: str


@runtime_checkable
class OfficerCredentialProvider(Protocol):
    def resolve(self, context) -> str | None: ...


class TrustedOfficerHostAdapter:
    """Resolve host-owned credentials, then invoke the officer runtime once."""

    def __init__(self, credential_provider: OfficerCredentialProvider,
                 command_runtime: OfficerCommandRuntime) -> None:
        if not callable(getattr(credential_provider, "resolve", None)):
            raise TypeError("credential_provider must provide resolve(context)")
        if not callable(getattr(command_runtime, "execute", None)):
            raise TypeError("command_runtime must provide execute(credential, command)")
        self._provider = credential_provider
        self._runtime = command_runtime

    def execute(self, context, request: OfficerHostCommandRequest) -> OfficerHostCommandResponse:
        from runtime.player_host_adapter import TrustedHostContext
        if not isinstance(request, OfficerHostCommandRequest):
            return OfficerHostCommandResponse(False, "Invalid command request.")
        if not isinstance(context, TrustedHostContext):
            return OfficerHostCommandResponse(False, "Access denied.")
        if context.expires_at <= datetime.now(timezone.utc):
            return OfficerHostCommandResponse(False, "Access denied.")
        try:
            credential = self._provider.resolve(context)
            if not isinstance(credential, str) or not credential:
                return OfficerHostCommandResponse(False, "Access denied.")
            result = self._runtime.execute(credential, request.command_text)
            if not hasattr(result, "ok") or not hasattr(result, "output"):
                return OfficerHostCommandResponse(False, "Command unavailable.")
            message = str(result.output)
            if credential in message or context.host_session_ref in message:
                return OfficerHostCommandResponse(False, "Command unavailable.")
            return OfficerHostCommandResponse(bool(result.ok), message)
        except Exception:
            return OfficerHostCommandResponse(False, "Command unavailable.")
