"""Regression sentinel for BP10's retired proposal-only SQL chain."""
from pathlib import Path
import unittest

class BP10RetiredProposalChainTests(unittest.TestCase):
    def test_fast_feedback_keeps_current_patrol_runtime_tests_and_drops_removed_sql_contract(self):
        workflow = Path(".github/workflows/saltwater-fast-feedback.yml").read_text()
        live = workflow.split("name: legacy-artifact-retirement", 1)[0]
        self.assertIn("tests.pkg001.test_bp10_patrol_route_execution", live)
        self.assertIn("tests.pkg001.test_bp10_operational_policy", live)
        self.assertNotIn("test_bp10_lifecycle_chain_contract", live)
        for retired in ("0175_bp10_field_activity_terminal_outcomes.sql",
                        "0178_bp10_patrol_beats_and_coverage_plans.sql",
                        "0191_bp10_contacts_traffic_checkpoints.sql"):
            self.assertFalse((Path("db/proposals") / retired).exists())
