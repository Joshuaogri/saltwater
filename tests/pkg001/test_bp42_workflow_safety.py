from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[2]


class BP42WorkflowSafetyTests(unittest.TestCase):
    def _workflow(self, name: str) -> str:
        return (ROOT / ".github" / "workflows" / name).read_text(encoding="utf-8")

    def test_bp42_and_pkg001_database_workflows_do_not_use_neon(self):
        names = (
            "bp42-focused.yml",
            "bp42-disposable-postgres.yml",
            "pkg001-disposable-postgres.yml",
        )
        for name in names:
            with self.subTest(workflow=name):
                content = self._workflow(name).casefold()
                for forbidden in (
                    "neon_database_url",
                    "neon_api_key",
                    "neonctl",
                    "console.neon.tech",
                    "mcp__neon__",
                ):
                    self.assertNotIn(forbidden, content)

    def test_database_acceptance_workflows_use_disposable_postgres_services(self):
        for name in ("bp42-disposable-postgres.yml", "pkg001-disposable-postgres.yml"):
            with self.subTest(workflow=name):
                content = self._workflow(name).casefold()
                self.assertIn("services:", content)
                self.assertIn("postgres:", content)
                self.assertIn("postgres_user:", content)
                self.assertIn("postgres_password:", content)
                self.assertIn("postgres_db:", content)
                self.assertIn("pghost:", content)

    def test_test_database_credentials_are_local_and_nonproduction(self):
        names = (
            "bp42-focused.yml",
            "bp42-disposable-postgres.yml",
            "pkg001-disposable-postgres.yml",
            "bp11-disposable-sql.yml",
        )
        for name in names:
            with self.subTest(workflow=name):
                content = self._workflow(name).casefold()
                self.assertNotIn("neon.tech", content)
                self.assertNotIn("neon_database_url", content)
                self.assertNotIn("neon_api_key", content)
                if "database_url:" in content:
                    self.assertIn("@localhost:", content)
                    self.assertIn("test-only", content)
                if "pghost:" in content:
                    self.assertIn("pghost: localhost", content)
                    self.assertIn("pgpassword: test-only", content)

    def test_production_source_has_no_common_committed_secret_formats(self):
        import re

        patterns = (
            ("GitHub token", re.compile(r"\bgh[pousr]_[A-Za-z0-9]{20,}\b")),
            ("GitHub fine-grained token", re.compile(r"\bgithub_pat_[A-Za-z0-9_]{20,}\b")),
            ("private key", re.compile(r"-----BEGIN (?:RSA |EC |OPENSSH |)PRIVATE KEY-----")),
            ("AWS access key", re.compile(r"\bAKIA[0-9A-Z]{16}\b")),
            ("Neon credential URL", re.compile(
                r"postgres(?:ql)?://[^\s/@:]+:[^\s/@]+@[^\s/]*\.neon\.tech",
                re.IGNORECASE,
            )),
        )
        findings = []
        for path in ROOT.rglob("*"):
            if not path.is_file() or path.suffix.lower() not in {
                ".py", ".js", ".ts", ".tsx", ".json", ".sql", ".yml", ".yaml",
                ".toml", ".sh", ".md", ".txt", ".env",
            }:
                continue
            if any(part in {
                ".git", ".venv", "node_modules", "__pycache__", ".pytest_cache",
                "dist", "build", "tests",
            } for part in path.parts):
                continue
            try:
                source = path.read_text(encoding="utf-8")
            except (UnicodeDecodeError, OSError):
                continue
            for label, pattern in patterns:
                if pattern.search(source):
                    findings.append(f"{path.relative_to(ROOT)}: {label}")
        self.assertEqual(findings, [], "Potential committed secrets detected: " + ", ".join(findings))

    def test_player_api_responses_are_no_store_and_no_download_route_is_exposed(self):
        import asyncio
        from types import SimpleNamespace
        from api import server

        async def call_next(_request):
            return SimpleNamespace(headers={})

        response = asyncio.run(server.no_store_headers(object(), call_next))
        self.assertEqual(response.headers["Cache-Control"], "no-store")
        self.assertEqual(response.headers["X-Content-Type-Options"], "nosniff")
        self.assertEqual(response.headers["Referrer-Policy"], "no-referrer")

        route_paths = {
            route.path for route in server.app.routes if hasattr(route, "path")
        }
        self.assertTrue({
            "/api/player/bootstrap", "/api/player/logout", "/api/player/command",
        }.issubset(route_paths))
        self.assertFalse(any(
            any(token in path.casefold() for token in ("upload", "download", "export", "media", "attachment", "thumbnail", "ocr", "transcript", "caption"))
            for path in route_paths
        ))

    def test_focused_bp42_workflow_does_not_apply_database_migrations(self):
        content = self._workflow("bp42-focused.yml").casefold()
        self.assertNotIn("psql ", content)
        # A migration filename in the push path filter only triggers CI; it does not apply SQL.
        self.assertNotIn("psql -f db/migrations/", content)
        self.assertNotIn("neon_database_url", content)
        self.assertNotIn("neon_api_key", content)
        self.assertNotIn("neonctl", content)


if __name__ == "__main__":
    unittest.main()
