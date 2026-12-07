import re
import unittest
from pathlib import Path


class BP11COMTraceabilityTests(unittest.TestCase):
    def test_all_120_com_scenarios_have_unique_ids_owner_evidence_and_disposition(self):
        path = Path("docs/implementation/BP11-COM-001-120-TRACEABILITY-2026-12-06.md")
        rows = [
            line for line in path.read_text(encoding="utf-8").splitlines()
            if line.startswith("| COM-")
        ]
        identifiers = []
        for row in rows:
            match = re.match(r"\| (COM-\d{3}) \|", row)
            self.assertIsNotNone(match, row)
            identifiers.append(match.group(1))
            cells = [cell.strip() for cell in row.strip("|").split("|")]
            self.assertEqual(len(cells), 6, f"COM row must have exactly six columns: {row}")
            self.assertTrue(cells[3], f"Missing owning blueprint for {match.group(1)}")
            self.assertTrue(cells[4], f"Missing evidence/disposition source for {match.group(1)}")
            self.assertTrue(cells[5], f"Missing status/disposition for {match.group(1)}")
            self.assertTrue(
                cells[5].startswith(("PASS", "NOT APPLICABLE")),
                f"BP11 release row is not closed: {match.group(1)} — {cells[5]}",
            )
        self.assertEqual(len(rows), 120)
        self.assertEqual(len(set(identifiers)), 120)
        self.assertEqual(set(identifiers), {f"COM-{n:03d}" for n in range(1, 121)})
        self.assertEqual(
            [row.split("|")[1].strip() for row in rows if "NOT APPLICABLE" in row],
            ["COM-039", "COM-083"],
        )


if __name__ == "__main__":
    unittest.main()
