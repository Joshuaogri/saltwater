"""Guard the compact BP16 catalogue without changing criterion outcomes."""
from pathlib import Path
import re
import unittest


CATALOGUE = Path("docs/implementation/BP16-COMPACT-ACCEPTANCE-SUITE.md")
LEDGER = Path("docs/blueprint/divisions/BP-16-INV-AT-RECONCILIATION.md")
EVIDENCE = Path("docs/implementation/BP16-BP43-criterion-evidence-register-2026-12-09.md")


def criterion_ids_from_range_cell(value):
    """Expand a compact numeric range such as 001–010 into stable INV-AT IDs."""
    match = re.fullmatch(r"(\d{3})(?:–(\d{3}))?", value.strip())
    if not match:
        raise AssertionError(f"invalid criterion range: {value!r}")
    first = int(match.group(1))
    last = int(match.group(2) or match.group(1))
    if last < first:
        raise AssertionError(f"descending criterion range: {value!r}")
    return [f"INV-AT-{number:03d}" for number in range(first, last + 1)]


def compact_catalogue_mapping():
    mapping = {}
    lines = CATALOGUE.read_text(encoding="utf-8").splitlines()
    for line in lines:
        if not line.startswith("| BP16-C"):
            continue
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if len(cells) != 3:
            raise AssertionError(f"malformed compact suite row: {line}")
        suite_id, _description, ranges = cells
        for item in ranges.split(","):
            for criterion_id in criterion_ids_from_range_cell(item):
                if criterion_id in mapping:
                    raise AssertionError(f"{criterion_id} mapped more than once")
                mapping[criterion_id] = suite_id
    return mapping


def markdown_table_rows(path, prefix):
    rows = []
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.startswith("| " + prefix):
            rows.append([cell.strip() for cell in line.strip().strip("|").split("|")])
    return rows


class BP16CompactAcceptanceCatalogueTests(unittest.TestCase):
    def test_exactly_thirty_suites_cover_each_original_criterion_once(self):
        mapping = compact_catalogue_mapping()
        self.assertEqual(len({suite for suite in mapping.values()}), 30)
        self.assertEqual(set(mapping), {f"INV-AT-{number:03d}" for number in range(1, 121)})
        self.assertEqual(len(mapping), 120)

    def test_all_fifty_eight_existing_passes_are_preserved(self):
        ledger_rows = markdown_table_rows(LEDGER, "INV-AT-")
        evidence_rows = markdown_table_rows(EVIDENCE, "BP43-BP16-INV-")
        self.assertEqual(len(ledger_rows), 120)
        self.assertEqual(len(evidence_rows), 120)

        ledger_status = {row[0]: row[2].replace("*", "") for row in ledger_rows}
        evidence_status = {}
        for row in evidence_rows:
            criterion_id = row[1].split(" — ", 1)[0]
            evidence_status[criterion_id] = row[2]

        self.assertEqual(len(evidence_status), 120)
        original_passes = {key for key, value in ledger_status.items() if value == "PASS"}
        recorded_passes = {key for key, value in evidence_status.items() if value == "PASS"}
        self.assertEqual(len(original_passes), 58)
        self.assertEqual(recorded_passes, original_passes)

    def test_no_partial_or_blocked_criterion_is_promoted_by_grouping(self):
        ledger_rows = markdown_table_rows(LEDGER, "INV-AT-")
        evidence_rows = markdown_table_rows(EVIDENCE, "BP43-BP16-INV-")
        ledger_status = {row[0]: row[2].replace("*", "") for row in ledger_rows}
        evidence_status = {
            row[1].split(" — ", 1)[0]: row[2] for row in evidence_rows
        }
        self.assertEqual(set(ledger_status), set(evidence_status))
        for criterion_id, status in ledger_status.items():
            if status != "PASS":
                self.assertEqual(evidence_status[criterion_id], status, criterion_id)


if __name__ == "__main__":
    unittest.main()
