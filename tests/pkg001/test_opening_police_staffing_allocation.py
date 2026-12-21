"""Regression tests for the deterministic opening BP08 staffing/qualification overlay."""
from __future__ import annotations

import json
import unittest
from pathlib import Path

from runtime.opening_police_staffing_mapping import expected_mapping, require_academy_staffing_reconciled


ROOT = Path(__file__).resolve().parents[2]
ALLOCATION_PATH = ROOT / "data/people/saltwater-opening-police-initial-staffing-allocation-v1.json"
CATEGORY_PATH = ROOT / "data/people/saltwater-opening-police-person-category-allocation-v1.json"
ACADEMY_PATH = ROOT / "data/people/saltwater-opening-academy-personnel-seed-v1.json"


class OpeningPoliceStaffingAllocationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.allocation = json.loads(ALLOCATION_PATH.read_text(encoding="utf-8"))
        cls.categories = json.loads(CATEGORY_PATH.read_text(encoding="utf-8"))
        cls.expected = expected_mapping(cls.categories, cls.allocation["lottery_salts"])
        cls.actual = {row["candidate_ref"]: row for row in cls.allocation["records"]}

    def test_exact_500_person_allocation_reconciles_to_sha256_contract(self) -> None:
        self.assertEqual(len(self.actual), 500)
        self.assertEqual(set(self.actual), set(self.expected))
        for candidate_ref, expected in self.expected.items():
            actual = self.actual[candidate_ref]
            for key, value in expected.items():
                self.assertEqual(actual.get(key), value, f"{candidate_ref}: {key}")

    def test_opening_staffing_counts_preserve_rank_gated_vacancies_and_reserves(self) -> None:
        records = self.allocation["records"]
        self.assertEqual(self.allocation["counts"], {
            "total_personnel": 500,
            "sworn_officers": 418,
            "civilian_employees": 82,
            "sworn_unit_post_appointments": 288,
            "civilian_unit_post_appointments": 82,
            "total_unit_post_appointments": 370,
            "reserve": 20,
            "progression_pool": 110,
            "vacant_unit_posts": 110,
        })
        self.assertEqual(sum(r["allocation_role"] == "unit_post" and r["personnel_category"] == "sworn_officer" for r in records), 288)
        self.assertEqual(sum(r["allocation_role"] == "unit_post" and r["personnel_category"] == "civilian_employee" for r in records), 82)
        self.assertEqual(sum(r["allocation_role"] == "reserve" for r in records), 20)
        self.assertEqual(sum(r["allocation_role"] == "progression_pool" for r in records), 110)
        self.assertFalse(self.allocation["production_import_authorized"])
        self.assertIn("418 opening sworn NPCs start at substantive Constable", self.allocation["policy"]["sworn"])

    def test_all_288_sworn_post_holders_have_one_scoped_foundation_credential(self) -> None:
        counts: dict[str, int] = {}
        for row in self.allocation["records"]:
            if row["personnel_category"] != "sworn_officer" or row["allocation_role"] != "unit_post":
                continue
            qualification = row.get("opening_qualification_ref")
            self.assertIsNotNone(qualification, row["candidate_ref"])
            counts[qualification] = counts.get(qualification, 0) + 1
        self.assertEqual(counts, {
            "SWPS-QUAL-PATROL-OPERATIONS": 150,
            "SWPS-QUAL-TRAFFIC-OPERATIONS": 20,
            "SWPS-QUAL-PORT-OPERATIONS": 15,
            "SWPS-QUAL-PUBLIC-ORDER": 15,
            "SWPS-QUAL-INVESTIGATIVE-PRACTICE": 48,
            "SWPS-QUAL-SAFEGUARDING-PRACTICE": 20,
            "SWPS-QUAL-TRAINING-DELIVERY": 10,
            "SWPS-QUAL-CUSTODY-PRACTICE": 10,
        })

    def test_authorised_post_slots_are_unique_and_contiguous(self) -> None:
        grouped: dict[tuple[str, str], list[int]] = {}
        for row in self.allocation["records"]:
            if row["allocation_role"] != "unit_post":
                continue
            key = (row["position_id"], row["unit_id"])
            grouped.setdefault(key, []).append(row["slot_no"])
        for key, slots in grouped.items():
            self.assertEqual(sorted(slots), list(range(1, len(slots) + 1)), str(key))


    def test_pre_academy_staffing_lottery_is_blocked_until_academy_posts_are_reconciled(self):
        academy = json.loads(ACADEMY_PATH.read_text(encoding="utf-8"))
        with self.assertRaisesRegex(SystemExit, "BP08 staffing allocation blocked"):
            require_academy_staffing_reconciled(academy, self.allocation)

if __name__ == "__main__":
    unittest.main()
