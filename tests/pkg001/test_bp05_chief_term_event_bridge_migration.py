"""Retirement sentinel for the pre-fresh-schema BP05/BP35 bridge migration."""
from pathlib import Path
import unittest

class BP05RetiredChiefTermBridgeMigrationTests(unittest.TestCase):
    def test_legacy_bridge_migration_is_absent_and_not_a_live_acceptance_dependency(self):
        retired = Path("db/migrations/0104_bp05_chief_term_event_bp35_bridge.sql")
        self.assertFalse(retired.exists())
        workflow = Path(".github/workflows/bp41-focused.yml").read_text()
        self.assertNotIn(retired.as_posix(), workflow)
        self.assertNotIn("test_bp05_chief_term_event_bridge_migration", workflow)
