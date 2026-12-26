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
    def test_exactly_thirty_suites_cover_each_active_criterion_once(self):
        mapping = compact_catalogue_mapping()
        not_applicable = {"INV-AT-062", "INV-AT-064", "INV-AT-076",
            "INV-AT-087", "INV-AT-088", "INV-AT-089", "INV-AT-104",
            "INV-AT-105", "INV-AT-117"}
        self.assertEqual(len({suite for suite in mapping.values()}), 30)
        self.assertEqual(set(mapping),
            {f"INV-AT-{number:03d}" for number in range(1, 121)} - not_applicable)
        self.assertEqual(len(mapping), 111)

    def test_original_passes_and_newly_verified_passes_are_preserved(self):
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
        original_passes = {
            "INV-AT-002",
            "INV-AT-003",
            "INV-AT-004",
            "INV-AT-005",
            "INV-AT-006",
            "INV-AT-009",
            "INV-AT-010",
            "INV-AT-011",
            "INV-AT-012",
            "INV-AT-013",
            "INV-AT-014",
            "INV-AT-015",
            "INV-AT-016",
            "INV-AT-018",
            "INV-AT-019",
            "INV-AT-020",
            "INV-AT-023",
            "INV-AT-024",
            "INV-AT-025",
            "INV-AT-026",
            "INV-AT-027",
            "INV-AT-028",
            "INV-AT-030",
            "INV-AT-032",
            "INV-AT-034",
            "INV-AT-036",
            "INV-AT-037",
            "INV-AT-040",
            "INV-AT-041",
            "INV-AT-045",
            "INV-AT-046",
            "INV-AT-047",
            "INV-AT-048",
            "INV-AT-051",
            "INV-AT-055",
            "INV-AT-056",
            "INV-AT-057",
            "INV-AT-060",
            "INV-AT-061",
            "INV-AT-065",
            "INV-AT-066",
            "INV-AT-067",
            "INV-AT-068",
            "INV-AT-071",
            "INV-AT-072",
            "INV-AT-080",
            "INV-AT-082",
            "INV-AT-094",
            "INV-AT-096",
            "INV-AT-098",
            "INV-AT-100",
            "INV-AT-102",
            "INV-AT-107",
            "INV-AT-112",
            "INV-AT-113",
            "INV-AT-118",
            "INV-AT-120",
        }
        recorded_passes = {key for key, value in evidence_status.items() if value == "PASS"}
        newly_accepted = {
            "INV-AT-001", "INV-AT-008", "INV-AT-017", "INV-AT-049",
            "INV-AT-007", "INV-AT-029", "INV-AT-035", "INV-AT-042", "INV-AT-058", "INV-AT-063", "INV-AT-069", "INV-AT-070", "INV-AT-078", "INV-AT-021", "INV-AT-053", "INV-AT-054", "INV-AT-079", "INV-AT-103", "INV-AT-106", "INV-AT-044", "INV-AT-050", "INV-AT-043", "INV-AT-033", "INV-AT-022", "INV-AT-031", "INV-AT-038", "INV-AT-052", "INV-AT-059", "INV-AT-097", "INV-AT-074", "INV-AT-092", "INV-AT-114",
            "INV-AT-039", "INV-AT-081", "INV-AT-073", "INV-AT-110", "INV-AT-091", "INV-AT-085", "INV-AT-086", "INV-AT-108", "INV-AT-095", "INV-AT-109", "INV-AT-111", "INV-AT-099", "INV-AT-101", "INV-AT-090", "INV-AT-119", "INV-AT-116", "INV-AT-083", "INV-AT-084", "INV-AT-093", "INV-AT-115", "INV-AT-075", "INV-AT-077",
        }
        self.assertEqual(len(original_passes), 57)
        self.assertEqual({key for key, value in ledger_status.items() if value == "PASS"},
                         original_passes | newly_accepted)
        self.assertTrue(original_passes.issubset(recorded_passes))
        self.assertEqual(recorded_passes, original_passes | newly_accepted)

    def test_partial_and_out_of_scope_legacy_criteria_keep_their_dispositions(self):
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
