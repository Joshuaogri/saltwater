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

    def test_focused_bp42_workflow_does_not_apply_database_migrations(self):
        content = self._workflow("bp42-focused.yml").casefold()
        self.assertNotIn("psql ", content)
        self.assertNotIn("db/migrations/", content)
        self.assertNotIn("neon", content)


if __name__ == "__main__":
    unittest.main()
