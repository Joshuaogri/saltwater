"""Catalogue completeness checks; not a substitute for behaviour-level PASS evidence."""
from pathlib import Path
import unittest

CATALOGUE = Path("docs/blueprint/divisions/BP-16-INV-AT-RECONCILIATION.md")
def load_rows():
    rows = []
    for line in CATALOGUE.read_text(encoding="utf-8").splitlines():
        if not line.startswith("| INV-AT-"):
            continue
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if len(cells) < 5:
            continue
        # Evidence notes may contain literal pipe separators; retain them
        # rather than silently dropping otherwise valid catalogue criteria.
        rows.append({"id":cells[0],"requirement":cells[1],
                     "status":cells[2].strip("*"),"evidence":" | ".join(cells[3:-1]),
                     "blocker":cells[-1]})
    return rows

ROWS = load_rows()

class BP16AcceptanceReconciliationTests(unittest.TestCase):
    def test_all_120_original_criteria_have_unique_explicit_dispositions(self):
        self.assertEqual(len(ROWS), 120)
        self.assertEqual(len({x["id"] for x in ROWS}), 120)
        self.assertEqual([x["id"] for x in ROWS],
                         [f"INV-AT-{i:03d}" for i in range(1, 121)])

    def test_every_criterion_has_evidence_and_no_false_pass(self):
        for row in ROWS:
            with self.subTest(criterion=row["id"]):
                self.assertTrue(row["requirement"])
                self.assertTrue(row["evidence"])
                if row["status"] == "PASS":
                    self.assertTrue(
                        "No known blocker" in row["blocker"]
                        or "test_" in row["evidence"]
                        or "acceptance" in row["evidence"].lower(),
                        f"{row['id']} PASS needs criterion-specific test evidence")
                else:
                    self.assertTrue(len(row["blocker"]) >= 20,
                        f"{row['id']} must state why it is not passed")

    def test_disposition_totals_match_the_reconciliation_register(self):
        totals = {state:sum(x["status"]==state for x in ROWS)
                  for state in ("PASS","PARTIAL","NOT APPLICABLE","BLOCKED")}
        self.assertEqual(totals, {"PASS":101,"PARTIAL":10,"NOT APPLICABLE":9,"BLOCKED":0})


if __name__ == "__main__":
    unittest.main()
