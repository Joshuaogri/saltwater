"""Retired legacy serverless command route.

The authenticated player command API is hosted only by api.server on Render.
This adapter is intentionally fail-closed; it must not become a second host
with a different cookie/SSO trust model.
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
            "message": "Legacy player command route is disabled.",
        }, separators=(",", ":")).encode("utf-8")
        self.send_response(410)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        self.wfile.write(body)
