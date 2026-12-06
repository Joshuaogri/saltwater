"""Structural reconciliation of the original BP10 PAT-001–PAT-090 scenarios."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
SPEC = ROOT / "docs/blueprint/divisions/BP-10-PATROL-OPERATIONS.md"
MATRIX = ROOT / "docs/blueprint/divisions/BP10-PAT-TRACEABILITY.md"


def markdown_rows(path: Path, header: str):
    lines = path.read_text(encoding="utf-8").splitlines()
    start = lines.index(header)
    rows = []
    for line in lines[start + 2:]:
        if not line.startswith("| PAT-"):
            break
        rows.append([part.strip() for part in line.strip("|").split("|")])
    return rows


class BP10PATScenarioMatrixTests(unittest.TestCase):
    def test_all_ninety_original_scenarios_are_reconciled_once(self):
        original = markdown_rows(SPEC, "| ID | Scenario | Required result |")
        matrix = markdown_rows(
            MATRIX,
            "| ID | Scenario | Required result | Owner / interface | Functional evidence | Status |",
        )
        self.assertEqual(len(original), 90)
        self.assertEqual(len(matrix), 90)
        self.assertEqual([row[0] for row in original], [row[0] for row in matrix])
        self.assertEqual(len({row[0] for row in matrix}), 90)
        for source, mapped in zip(original, matrix, strict=True):
            with self.subTest(scenario=mapped[0]):
                self.assertEqual(mapped[1:3], source[1:3])
                self.assertTrue(mapped[3], "Every scenario needs an accountable owner/interface.")
                self.assertTrue(mapped[4], "Every scenario needs evidence or an explicit pending owner.")
                self.assertIn(mapped[5], {
                    "BP10_PASS", "BP10_INTERFACE_PASS",
                    "PARTIAL_EVIDENCE", "CROSS_DIVISION_PENDING",
                })
                if mapped[5] == "BP10_PASS":
                    self.assertIn("BP10", mapped[3])
                if mapped[5] == "BP10_INTERFACE_PASS":
                    self.assertIn("BP10", mapped[3])
                    self.assertTrue(any(
                        token in mapped[3].lower()
                        for token in ("interface", "boundary", "resolver", "consumes", "recheck")
                    ))

    def test_every_non_pending_evidence_path_exists(self):
        matrix = markdown_rows(
            MATRIX,
            "| ID | Scenario | Required result | Owner / interface | Functional evidence | Status |",
        )
        for row in matrix:
            if row[5] == "CROSS_DIVISION_PENDING":
                self.assertIn("target owner acknowledgement remains pending", row[4], row[0])
            evidence_path = row[4].split(";")[0].strip()
            path = ROOT / evidence_path
            self.assertTrue(path.is_file(), f"{row[0]} evidence path missing: {evidence_path}")
            if row[5] != "CROSS_DIVISION_PENDING":
                for evidence in row[4].split(";"):
                    path = ROOT / evidence.strip()
                    self.assertTrue(path.is_file(), f"{row[0]} evidence path missing: {evidence}")

    def test_cross_division_rows_claim_only_the_bp10_interface_boundary(self):
        matrix = markdown_rows(
            MATRIX,
            "| ID | Scenario | Required result | Owner / interface | Functional evidence | Status |",
        )
        interface_rows = [row for row in matrix if row[5] == "BP10_INTERFACE_PASS"]
        pending = [row[0] for row in matrix if row[5] == "CROSS_DIVISION_PENDING"]
        partial = [row[0] for row in matrix if row[5] == "PARTIAL_EVIDENCE"]
        self.assertEqual(len(interface_rows), 56)
        self.assertEqual(pending, [])
        self.assertEqual(partial, [])
        for row in interface_rows:
            with self.subTest(scenario=row[0]):
                self.assertIn("BP10", row[3])
                owners = row[3].split(";")[0].strip()
                self.assertIn("BP10", row[3])
                self.assertNotEqual(owners, "BP10")


if __name__ == "__main__":
    unittest.main()
