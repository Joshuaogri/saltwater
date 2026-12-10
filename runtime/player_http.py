"""Small WSGI transport for the existing PKG-006 player host adapter.

The hosting application must authenticate its own session and supply a trusted
context resolver. Browser requests never provide identity or credentials.
"""
from __future__ import annotations

import json
import re
from typing import Callable, Any

from runtime.player_commands import parse_player_command\nfrom runtime.player_host_adapter import (
    HostCommandRequest,
    TrustedHostContext,
    TrustedPlayerHostAdapter,
)

MAX_BODY_BYTES = 2048
_WORKSPACESSGI transport for the existing PKG-006 player host adapter.

The hosting application must authenticate its own session and supply a trusted
context resolver. Browser requests never provide identity or credentials.
"""
from __future__ import annotations

import json
import re
from typing import Callable, Any

from runtime.player_commands import parse_player_command\nfrom runtime.player_host_adapter import (
    HostCommandRequest,
    TrustedHostContext,
    TrustedPlayerHostAdapter,
)

MAX_BODY_BYTES = 2048
_ALLOWED = {"help", "status", "profile", "recruit", "career", "start", "pause",
            "resume", "quit", "home", "workspaces", "workspace", "back", "where", "find", "inspect"}
_WORKSPACES = {"home", "operations", "cases", "people", "evidence-scenes",
               "department", "legal-custody", "resources-finance",
               "reports-notifications", "system-status"}
_FIND = re.compile(r"^find (address|property|business) .{2,}$", re.I)
_INSPECT = re.compile(
    r"^inspect (property|address|building|premises|unit|access_point|business|establishment) [A-Za-z0-9._-]+$",
    re.I,
)


def _allowed_command(value: Any) -> bool:
    if not isinstance(value, str) or not value or len(value) > 256 or value != value.strip():
        return False
    parsed = parse_player_command(value)
    if not parsed.ok or parsed.command.token == "bingo":
        return False
    if parsed.command.token == "workspace":
        return len(parsed.command.arguments) == 1 and parsed.command.arguments[0] in _WORKSPACES
    return True


def create_player_command_wsgi_app(
    adapter: TrustedPlayerHostAdapter,
    trusted_context_resolver: Callable[[dict, dict], TrustedHostContext | None],
):
    """Create a WSGI app; resolver authenticates server-side cookie/session.

    Resolver receives the WSGI environ and parsed body and must construct the
    TrustedHostContext itself. It must never trust identity fields in the body.
    """
    if not isinstance(adapter, TrustedPlayerHostAdapter):
        raise TypeError("adapter must be a TrustedPlayerHostAdapter")
    if not callable(trusted_context_resolver):
        raise TypeError("trusted_context_resolver must be callable")

    def app(environ, start_response):
        def respond(status, payload):
            data = json.dumps(payload, separators=(",", ":")).encode("utf-8")
            start_response(status, [
                ("Content-Type", "application/json; charset=utf-8"),
                ("Content-Length", str(len(data))),
                ("Cache-Control", "no-store"),
                ("X-Content-Type-Options", "nosniff"),
            ])
            return [data]

        if environ.get("REQUEST_METHOD") != "POST" or environ.get("PATH_INFO") != "/api/player/command":
            return respond("404 Not Found", {"ok": False, "message": "Not found."})
        if environ.get("CONTENT_TYPE", "").split(";", 1)[0].strip().lower() != "application/json":
            return respond("415 Unsupported Media Type", {"ok": False, "message": "JSON required."})
        try:
            length = int(environ.get("CONTENT_LENGTH") or "0")
        except ValueError:
            return respond("400 Bad Request", {"ok": False, "message": "Invalid request."})
        if length < 1 or length > MAX_BODY_BYTES:
            return respond("400 Bad Request", {"ok": False, "message": "Invalid request."})
        try:
            body = json.loads(environ["wsgi.input"].read(length).decode("utf-8"))
        except (KeyError, UnicodeDecodeError, json.JSONDecodeError):
            return respond("400 Bad Request", {"ok": False, "message": "Invalid request."})
        if not isinstance(body, dict) or set(body) - {"command_text", "request_reference"}:
            return respond("400 Bad Request", {"ok": False, "message": "Invalid request."})
        command = body.get("command_text")
        reference = body.get("request_reference")
        if not _allowed_command(command):
            return respond("400 Bad Request", {"ok": False, "message": "Invalid command."})
        try:
            request = HostCommandRequest(command, reference)
            context = trusted_context_resolver(environ, body)
            result = adapter.execute(context, request)
            return respond("200 OK", {"ok": result.ok, "message": result.message})
        except (TypeError, ValueError):
            return respond("400 Bad Request", {"ok": False, "message": "Invalid request."})
        except Exception:
            return respond("200 OK", {"ok": False, "message": "Command unavailable."})

    return app
