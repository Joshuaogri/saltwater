"""Acceptance of the adopted BP10 operational policy baseline."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
POLICY = ROOT / "docs/blueprint/divisions/BP10-POLICY-BASELINE.md"
SPEC = ROOT / "docs/blueprint/divisions/BP-10-PATROL-OPERATIONS.md"


class BP10OperationalPolicyTests(unittest.TestCase):
    def test_all_twenty_five_design_decisions_have_an_owner_and_rule(self):
        lines = POLICY.read_text(encoding="utf-8").splitlines()
        rows = [
            line for line in lines
            if line.startswith("| ") and len(line.strip().strip("|").split("|")) == 4
            and line.split("|")[1].strip().isdigit()
        ]
        self.assertEqual(len(rows), 25)
        ids = [int(line.split("|")[1].strip()) for line in rows]
        self.assertEqual(ids, list(range(1, 26)))
        for line in rows:
            cells = [cell.strip() for cell in line.strip("|").split("|")]
            self.assertTrue(cells[1], line)
            self.assertTrue(cells[2], line)
            self.assertTrue(cells[3], line)

    def test_policy_preserves_authority_and_text_first_boundaries(self):
        policy = POLICY.read_text(encoding="utf-8")
        self.assertIn("no audio, video or body-worn footage", policy)
        self.assertIn("does not authorise or autonomously initiate pursuit", policy)
        self.assertIn("remains queued until BP30 acknowledges/authorises it", policy)
        self.assertIn("pedestrian 80 m/tick; motor vehicle 500 m/tick", policy)
        self.assertIn("Every submitted terminal field report requires independent review", policy)
        self.assertIn("no path or unresolved access means no route", policy)

    def test_blueprint_spec_adopts_the_policy_baseline(self):
        spec = SPEC.read_text(encoding="utf-8")
        self.assertIn("BP10-POLICY-BASELINE.md", spec)
        self.assertIn("All 25 decisions previously listed here are resolved", spec)


if __name__ == "__main__":
    unittest.main()
