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
                self.assertTrue(
                    "postgresql://" in content or "postgres://" in content,
                    "database acceptance must target the disposable PostgreSQL service",
                )

    def test_production_source_has_no_common_committed_secret_formats(self):
        import re

        patterns = (
            ("GitHub token", re.compile(r"\\bgh[pousr]_[A-Za-z0-9]{20,}\\b")),
            ("GitHub fine-grained token", re.compile(r"\\bgithub_pat_[A-Za-z0-9_]{20,}\\b")),
            ("private key", re.compile(r"-----BEGIN (?:RSA |EC |OPENSSH |)PRIVATE KEY-----")),
            ("AWS access key", re.compile(r"\\bAKIA[0-9A-Z]{16}\\b")),
            ("Neon credential URL", re.compile(
                r"postgres(?:ql)?://[^\\s/@:]+:[^\\s/@]+@[^\\s/]*\\.neon\\.tech",
                re.IGNORECASE,
            )),
        )
        roots = (ROOT / "api", ROOT / "runtime", ROOT / "website")
        findings = []
        for base in roots:
            if not base.exists():
                continue
            for path in base.rglob("*"):
                if not path.is_file() or path.suffix.lower() not in {
                    ".py", ".js", ".ts", ".tsx", ".json", ".sql", ".yml", ".yaml", ".toml",
                }:
                    continue
                if "node_modules" in path.parts or "__pycache__" in path.parts or "tests" in path.parts:
                    continue
                try:
                    source = path.read_text(encoding="utf-8")
                except (UnicodeDecodeError, OSError):
                    continue
                for label, pattern in patterns:
                    if pattern.search(source):
                        findings.append(f"{path.relative_to(ROOT)}: {label}")
        self.assertEqual(findings, [], "Potential committed secrets detected: " + ", ".join(findings))

    def test_focused_bp42_workflow_does_not_apply_database_migrations(self):
        content = self._workflow("bp42-focused.yml").casefold()
        self.assertNotIn("psql ", content)
        self.assertNotIn("db/migrations/", content)
        self.assertNotIn("neon", content)


if __name__ == "__main__":
    unittest.main()
