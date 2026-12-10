"""One-player session bootstrap for the SSO-protected Saltwater deployment."""
from __future__ import annotations

import json
import os
from http.cookies import SimpleCookie
from http.server import BaseHTTPRequestHandler
from uuid import UUID
from urllib.parse import urlsplit

import psycopg

from runtime.player_activation import PostgresPlayerActivationService
from runtime.postgres_security import PostgresSessionVerifier
from runtime.postgres_sessions import PostgresSessionLifecycle


def _connect():
    return psycopg.connect(os.environ["SALTWATER_RUNTIME_DATABASE_URL"])


def _same_origin(handler: BaseHTTPRequestHandler) -> bool:
    origin = handler.headers.get("Origin")
    host = handler.headers.get("Host")
    if not origin or not host:
        return False
    parsed = urlsplit(origin)
    return parsed.scheme == "https" and parsed.netloc.lower() == host.lower()


class handler(BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        # Do not log cookies, credentials, or request bodies.
        return

    def _respond(self, status: int, payload: dict, cookie: str | None = None):
        body = json.dumps(payload, separators=(",", ":")).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        if cookie:
            self.send_header("Set-Cookie", cookie)
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        if urlsplit(self.path).path != "/api/player/bootstrap":
            return self._respond(404, {"ok": False, "message": "Not found."})
        if not _same_origin(self):
            return self._respond(403, {"ok": False, "message": "Access denied."})
        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            length = 0
        if length > 256:
            return self._respond(400, {"ok": False, "message": "Invalid request."})

        try:
            cookies = SimpleCookie()
            cookies.load(self.headers.get("Cookie", ""))
            current = cookies.get("saltwater_session")
            credential = current.value if current else None

            connect = _connect
            if credential:
                verified = PostgresSessionVerifier(connect).verify(credential)
                if verified is not None and str(verified.principal_id) == os.environ["SALTWATER_PLAYER_PRINCIPAL_ID"]:
                    return self._respond(200, {"ok": True, "active": True})

            player_id = UUID(os.environ["SALTWATER_PLAYER_ID"])
            principal_id = UUID(os.environ["SALTWATER_PLAYER_PRINCIPAL_ID"])
            with connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT person_id
                        FROM sw_player.identity_binding
                        WHERE player_id=%s AND principal_id=%s
                        """,
                        (player_id, principal_id),
                    )
                    binding = cur.fetchone()

            if binding is not None:
                issued = PostgresSessionLifecycle(connect).issue(
                    principal_id, active_person_id=int(binding[0])
                )
                session = issued
            else:
                activated = PostgresPlayerActivationService(connect).activate(
                    principal_id, player_id
                )
                session = activated.session

            cookie = (
                f"saltwater_session={session.credential}; Path=/; Max-Age=43200; "
                "HttpOnly; Secure; SameSite=Strict"
            )
            return self._respond(200, {"ok": True, "active": True}, cookie)
        except Exception:
            return self._respond(503, {"ok": False, "message": "Player session unavailable."})
