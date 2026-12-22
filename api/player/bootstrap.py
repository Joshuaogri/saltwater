"""Retired legacy serverless bootstrap route.

Saltwater player authentication is hosted only by api.server on Render.
This adapter is intentionally fail-closed so an accidental legacy deployment
cannot mint a player session without the configured access-key check.
"""
from __future__ import annotations

import json
from http.server import BaseHTTPRequestHandler


class handler(BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        return

    def do_POST(self):
        body = json.dumps({
            "ok": False,
            "message": "Legacy player bootstrap is disabled.",
        }, separators=(",", ":")).encode("utf-8")
        self.send_response(410)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        self.wfile.write(body)
