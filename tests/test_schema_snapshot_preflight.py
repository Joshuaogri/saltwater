"""Unit tests for the offline production schema snapshot preflight."""
from __future__ import annotations

import contextlib
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from scripts import preflight_production_schema_snapshot as preflight


class SchemaSnapshotPreflightTests(unittest.TestCase):
    def invoke(self, dump_text: str, extra_args: list[str] | None = None):
        with tempfile.TemporaryDirectory() as tmp:
            dump = Path(tmp) / "schema.sql"
            output = Path(tmp) / "metadata.json"
            dump.write_text(dump_text, encoding="utf-8")
            argv = [
                "preflight", str(dump),
                "--project-id", "test-project",
                "--branch-id", "test-branch",
                "--database-name", "test-db",
                "--server-version", "18.0",
                "--pg-dump-version", "18.0",
                "--schema-only-confirmed",
                "--output", str(output),
            ]
            if extra_args:
                argv.extend(extra_args)
            stdout = io.StringIO()
            stderr = io.StringIO()
            with patch("sys.argv", argv), contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
                code = preflight.main()
            metadata = json.loads(output.read_text(encoding="utf-8")) if output.exists() else None
            return code, metadata, stdout.getvalue(), stderr.getvalue()

    def test_accepts_schema_only_shaped_dump_and_records_hash(self):
        source = (
            "-- PostgreSQL database dump\n"
            "-- Dumped from database version 18.0\n"
            "-- Dumped by pg_dump version 18.0\n"
            "CREATE SCHEMA example;\n"
            "CREATE TABLE example.sample (id integer);\n"
        )
        code, metadata, stdout, _ = self.invoke(source)
        self.assertEqual(code, 0)
        self.assertEqual(metadata["data_statement_scan"], "passed")
        self.assertEqual(metadata["restore_and_catalog_comparison"], "not_run")
        self.assertFalse(metadata["production_changed"])
        self.assertEqual(metadata["dump_header_server_version"], "18.0")
        self.assertEqual(metadata["dump_header_client_version"], "18.0")
        self.assertEqual(len(metadata["sha256"]), 64)
        self.assertIn('"production_changed": false', stdout)

    def test_rejects_insert_copy_and_sequence_data(self):
        statements = (
            "INSERT INTO example.sample VALUES (1);",
            "COPY example.sample (id) FROM stdin;",
            "SELECT pg_catalog.setval('example.seq', 1, true);",
        )
        for statement in statements:
            with self.subTest(statement=statement):
                source = "-- PostgreSQL database dump\n" + statement + "\n"
                code, metadata, _, stderr = self.invoke(source)
                self.assertEqual(code, 2)
                self.assertIsNone(metadata)
                self.assertIn("REJECTED", stderr)

    def test_rejects_non_pg_dump_input(self):
        code, metadata, _, stderr = self.invoke("CREATE TABLE sample (id integer);")
        self.assertEqual(code, 2)
        self.assertIsNone(metadata)
        self.assertIn("does not look like", stderr)


if __name__ == "__main__":
    unittest.main()
