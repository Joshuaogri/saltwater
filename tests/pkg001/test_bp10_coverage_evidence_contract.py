"""Source contracts for BP10 coverage evidence measurement."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]


class BP10CoverageEvidenceContractTests(unittest.TestCase):
    def test_coverage_reader_measures_verified_checkpoint_presence_not_planned_minutes(self):
        sql = (ROOT / "db/proposals/0192_bp10_patrol_coverage_evidence.sql").read_text()
        self.assertIn("CREATE OR REPLACE FUNCTION sw_police.patrol_coverage_evidence", sql)
        self.assertIn("verified_checkpoint_presence", sql)
        self.assertIn("no_verified_presence", sql)
        self.assertIn("target_presence_minutes", sql)
        self.assertIn("DISTINCT ON (c.plan_id,c.beat_id,c.checkpoint_ref)", sql)
        self.assertIn("c.effective_tick DESC,c.checkpoint_event_id DESC", sql)
        self.assertIn("unverified_checkpoint_count", sql)
        self.assertIn("checkpoint_gap_count", sql)
        self.assertIn("checkpoint_gap_percent", sql)
        self.assertIn("GRANT EXECUTE ON FUNCTION sw_police.patrol_coverage_evidence(uuid)", sql)

    def test_disposable_workflow_applies_and_accepts_coverage_evidence(self):
        workflow = (ROOT / ".github/workflows/pkg001-disposable-postgres.yml").read_text()
        apply = "psql -v ON_ERROR_STOP=1 -f db/proposals/0192_bp10_patrol_coverage_evidence.sql"
        test = "psql -v ON_ERROR_STOP=1 -f tests/pkg001/bp10_patrol_coverage_evidence_acceptance.sql"
        self.assertEqual(workflow.count(apply), 1)
        self.assertEqual(workflow.count(test), 1)
        self.assertLess(workflow.index(apply), workflow.index(test))


if __name__ == "__main__":
    unittest.main()
