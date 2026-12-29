"""BP43 self-audit: acceptance inventory and evidence-register integrity."""
from __future__ import annotations

import json
import re
import unittest
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DIVISIONS = ROOT / "docs" / "blueprint" / "divisions"
BP43_SPEC = DIVISIONS / "BP-43-TESTING-AND-QUALITY-ASSURANCE.md"
EVIDENCE_MAP = ROOT / "docs" / "implementation" / "BP43-criterion-test-evidence-map.json"


class BP43AcceptanceInventoryTests(unittest.TestCase):
    def test_all_44_division_owners_have_a_blueprint_source(self):
        files = [p.name for p in DIVISIONS.glob("BP-*.md")]
        owners = {
            int(match.group(1))
            for name in files
            if (match := re.match(r"BP-(\d{2})-", name))
        }
        self.assertEqual(owners, set(range(1, 45)))

    def test_bp43_acceptance_ids_are_unique_and_contiguous(self):
        text = BP43_SPEC.read_text(encoding="utf-8")
        ids = re.findall(r"\bQA-AT-(\d{3})\b", text)
        self.assertEqual(len(ids), len(set(ids)))
        self.assertEqual(ids, [f"{n:03d}" for n in range(1, len(ids) + 1)])
        self.assertGreaterEqual(len(ids), 40)

    def test_evidence_map_covers_all_twelve_bp43_acceptance_areas(self):
        data = json.loads(EVIDENCE_MAP.read_text(encoding="utf-8"))
        criteria = data["criteria"]
        ids = [item["id"] for item in criteria]
        self.assertEqual(len(ids), 12)
        self.assertEqual(len(ids), len(set(ids)))
        self.assertEqual(set(ids), {f"BP43-AT-{n:02d}" for n in range(1, 13)})
        self.assertTrue(all(item.get("title") and item.get("tests") for item in criteria))

    def test_registered_workflow_evidence_is_self_consistent(self):
        data = json.loads(EVIDENCE_MAP.read_text(encoding="utf-8"))
        registry = data["evidence_run_registry"]
        for run_id, item in registry.items():
            self.assertEqual(item["run_id"], run_id)
            self.assertEqual(item["status"], "completed")
            self.assertEqual(item["conclusion"], "success")
            self.assertRegex(item["head_sha"], r"^[0-9a-f]{40}$")
            self.assertEqual(item["expected_commit"], item["head_sha"])
            self.assertEqual(
                item["workflow_url"],
                f"https://github.com/Joshuaogri/saltwater/actions/runs/{run_id}",
            )
            created = datetime.fromisoformat(item["created_at"].replace("Z", "+00:00"))
            updated = datetime.fromisoformat(item["updated_at"].replace("Z", "+00:00"))
            self.assertIsNotNone(created.tzinfo)
            self.assertIsNotNone(updated.tzinfo)
            self.assertGreaterEqual(updated, created)

    def test_incomplete_acceptance_cannot_be_reported_release_ready(self):
        data = json.loads(EVIDENCE_MAP.read_text(encoding="utf-8"))
        gate = data["release_gate_assessment"]
        self.assertEqual(len(gate["required_criteria"]), 12)
        statuses = {item["status"] for item in data["criteria"]}
        if statuses.intersection({"partial", "blocked", "not_evidenced"}):
            self.assertFalse(gate["release_ready"])

    def test_bp43_spec_prohibits_unapproved_production_writes(self):
        text = BP43_SPEC.read_text(encoding="utf-8")
        self.assertIn("does not authorise any write", text)
        self.assertIn("explicit user approval", text)
        self.assertIn("No Neon write", text)


if __name__ == "__main__":
    unittest.main()
