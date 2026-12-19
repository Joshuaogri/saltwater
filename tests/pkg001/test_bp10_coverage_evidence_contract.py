"""Regression sentinel for the retired BP10 proposal-only coverage evidence SQL."""
from pathlib import Path
import unittest

class BP10RetiredCoverageEvidenceContractTests(unittest.TestCase):
    def test_legacy_coverage_proposal_is_absent_and_not_a_live_runtime_dependency(self):
        retired = Path("db/proposals/0192_bp10_patrol_coverage_evidence.sql")
        self.assertFalse(retired.exists())
        workflow = Path(".github/workflows/saltwater-fast-feedback.yml").read_text()
        live = workflow.split("name: legacy-artifact-retirement", 1)[0]
        self.assertNotIn(retired.as_posix(), live)
        source = Path("runtime/bp10_npc_patrol_scheduler.py").read_text()
        self.assertNotIn("db/proposals/", source)
