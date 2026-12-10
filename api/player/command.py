"""Vercel HTTP adapter for the existing Saltwater PKG-006 WSGI transport."""
from __future__ import annotations

import io
import os
from datetime import datetime, timedelta, timezone
from functools import lru_cache
from http.cookies import SimpleCookie
from http.server import BaseHTTPRequestHandler
from urllib.parse import urlsplit

import psycopg

from runtime.player_command_runtime import PostgresPlayerCommandRuntime
from runtime.player_host_adapter import TrustedHostContext, TrustedPlayerHostAdapter
from runtime.player_http import create_player_command_wsgi_app
from runtime.postgres_security import (
    PostgresAuditSink,
    PostgresGrantProvider,
    PostgresSessionVerifier,
)
from runtime.security import AuthorizationService


def _connect():
    return psycopg.connect(os.environ["SALTWATER_RUNTIME_DATABASE_URL"])


class _CookieCredentialProvider:
    def resolve(self, context: TrustedHostContext) -> str | None:
        return context.host_session_ref


def _trusted_context(environ: dict, body: dict):
    cookies = SimpleCookie()
    cookies.load(environ.get("HTTP_COOKIE", ""))
    item = cookies.get("saltwater_session")
    if item is None or not item.value:
        return None
    # The cookie is HttpOnly and is set only by the same-origin bootstrap route.
    # Vercel SSO protects every deployment route; the database verifier checks
    # the actual game's expiry, status, principal and bound player on each call.
    return TrustedHostContext(
        host_session_ref=item.value,
        expires_at=datetime.now(timezone.utc) + timedelta(minutes=2),
    )


@lru_cache(maxsize=1)
def _wsgi_app():
    connect = _connect
    verifier = PostgresSessionVerifier(connect)
    authorization = AuthorizationService(
        verifier,
        PostgresAuditSink(connect),
        PostgresGrantProvider(connect),
    )
    runtime = PostgresPlayerCommandRuntime(connect, verifier, authorization)
    adapter = TrustedPlayerHostAdapter(_CookieCredentialProvider(), runtime)
    return create_player_command_wsgi_app(adapter, _trusted_context)


class handler(BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        # Never log cookies, credentials, or command payloads.
        return

    def do_POST(self):
        if urlsplit(self.path).path != "/api/player/command":
            return self._send(404, b'{"ok":false,"message":"Not found."}', [])
        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            length = 0
        if length < 1 or length > 2048:
            return self._send(400, b'{"ok":false,"message":"Invalid request."}', [])

        body = self.rfile.read(length)
        environ = {
            "REQUEST_METHOD": "POST",
            "PATH_INFO": "/api/player/command",
            "QUERY_STRING": "",
            "CONTENT_TYPE": self.headers.get("Content-Type", ""),
            "CONTENT_LENGTH": str(length),
            "HTTP_COOKIE": self.headers.get("Cookie", ""),
            "HTTP_ORIGIN": self.headers.get("Origin", ""),
            "wsgi.version": (1, 0),
            "wsgi.url_scheme": "https",
            "wsgi.input": io.BytesIO(body),
            "wsgi.errors": io.StringIO(),
            "wsgi.multithread": False,
            "wsgi.multiprocess": True,
            "wsgi.run_once": False,
            "SERVER_NAME": self.headers.get("Host", "localhost").split(":", 1)[0],
            "SERVER_PORT": "443",
        }
        captured = {}

        def start_response(status, headers, exc_info=None):
            captured["status"] = int(status.split(" ", 1)[0])
            captured["headers"] = headers

        try:
            response_body = b"".join(_wsgi_app()(environ, start_response))
            self._send(captured.get("status", 503), response_body, captured.get("headers", []))
        except Exception:
            self._send(503, b'{"ok":false,"message":"Command unavailable."}', [])

    def _send(self, status: int, body: bytes, headers: list):
        self.send_response(status)
        sent = {name.lower() for name, _ in headers}
        for name, value in headers:
            if name.lower() not in {"content-length", "connection", "transfer-encoding"}:
                self.send_header(name, value)
        if "content-type" not in sent:
            self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        self.wfile.write(body)
