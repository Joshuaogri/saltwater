"""Strict ChatGPT tool boundary for authenticated Saltwater officer commands."""
from __future__ import annotations

import json
from datetime import datetime, timezone
from typing import Any

from runtime.officer_host_adapter import (
    OfficerHostCommandRequest, OfficerHostCommandResponse, TrustedOfficerHostAdapter,
)
from runtime.player_host_adapter import TrustedHostContext

_ALLOWED_KEYS = frozenset({"command_text", "request_reference"})
_MAX_COMMAND_LENGTH = 2048


def _parse_arguments(arguments: Any) -> dict[str, Any] | None:
    if isinstance(arguments, str):
        try:
            arguments = json.loads(arguments)
        except (json.JSONDecodeError, TypeError):
            return None
    if not isinstance(arguments, dict) or set(arguments) - _ALLOWED_KEYS:
        return None
    command = arguments.get("command_text")
    if not isinstance(command, str) or not command or len(command) > _MAX_COMMAND_LENGTH:
        return None
    if any(ord(char) < 32 and char not in "\t" for char in command):
        return None
    reference = arguments.get("request_reference")
    if reference is not None and (
        not isinstance(reference, str) or not reference.strip() or len(reference) > 128
    ):
        return None
    return {"command_text": command, "request_reference": reference}


def handle_officer_command(
    tool_arguments: Any,
    trusted_context: TrustedHostContext | None,
    adapter: TrustedOfficerHostAdapter,
) -> dict[str, bool | str]:
    """Accept only command text from the model; authority comes from trusted host context."""
    parsed = _parse_arguments(tool_arguments)
    if parsed is None:
        return {"ok": False, "message": "Invalid command request."}
    if not isinstance(trusted_context, TrustedHostContext):
        return {"ok": False, "message": "Access denied."}
    if trusted_context.expires_at <= datetime.now(timezone.utc):
        return {"ok": False, "message": "Access denied."}
    try:
        request = OfficerHostCommandRequest(**parsed)
        response = adapter.execute(trusted_context, request)
        if not isinstance(response, OfficerHostCommandResponse):
            return {"ok": False, "message": "Command unavailable."}
        if type(response.ok) is not bool or not isinstance(response.message, str):
            return {"ok": False, "message": "Command unavailable."}
        if trusted_context.host_session_ref in response.message:
            return {"ok": False, "message": "Command unavailable."}
        return {"ok": response.ok, "message": response.message}
    except Exception:
        return {"ok": False, "message": "Command unavailable."}
