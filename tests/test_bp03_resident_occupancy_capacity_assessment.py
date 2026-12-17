"""Unit tests for the read-only BP03 occupancy assessment."""
import unittest

from runtime.bp03_resident_occupancy_capacity_assessment import assess


def table(columns, rows):
    return {"columns": columns, "rows": rows}


class OccupancyAssessmentTests(unittest.TestCase):
    def fixture(self):
        records = []
        units = []
        for i in range(9000):
            records.append({
                "unit_id": f"U{i}", "property_id": f"P{i}", "building_id": f"B{i}",
                "premises_id": f"M{i}", "neighbourhood_id": "N1",
            })
            area = 60 if i == 0 else (None if i == 1 else 50)
            condition = "unsafe" if i == 2 else "good"
            availability = None if i == 3 else "available"
            suitability = "restricted" if i == 4 else "suitable"
            fitout = "partial" if i == 5 else "complete"
            evidence_class = "unknown" if i == 6 else "generated_fictional_canon"
            units.append([
                f"U{i}", area, condition, availability, "unassigned",
                suitability, fitout, evidence_class,
                f"SW-PROPERTY-WORLD-GENERATOR-001:U{i}:readiness-v1", 0,
            ])
        document = {"metadata": {"dataset_id": "SW-PROPERTY-WORLD-V1"}, "tables": {
            "properties": table(["property_id"], [[f"P{i}"] for i in range(9000)]),
            "buildings": table(["building_id"], [[f"B{i}"] for i in range(9000)]),
            "premises": table(["premises_id"], [[f"M{i}"] for i in range(9000)]),
            "units": table([
                "unit_id", "floor_area_m2", "unit_condition", "availability_status",
                "occupancy_state", "suitability_state", "fitout_state",
                "readiness_evidence_class", "readiness_source_ref",
                "readiness_effective_from_tick",
            ], units),
        }}
        allocation = {"candidate_count": 9000, "manifest_sha256": "test", "records": records}
        return document, allocation

    def test_exact_selected_units_and_neighbourhood_breakdown(self):
        document, allocation = self.fixture()
        result = assess(document, allocation)
        self.assertEqual(result["selected_unit_count"], 9000)
        self.assertEqual(result["neighbourhood_count"], 1)
        self.assertEqual(result["totals"]["selected_units"], 9000)
        self.assertEqual(result["neighbourhoods"][0]["neighbourhood_id"], "N1")

    def test_missing_area_and_unsuitable_condition_are_not_counted(self):
        document, allocation = self.fixture()
        result = assess(document, allocation)
        self.assertEqual(result["totals"]["missing_floor_area_units"], 1)
        self.assertEqual(result["totals"]["unsuitable_condition_units"], 1)
        # 8,997 units at 50 sqm plus one good 60 sqm unit.
        self.assertEqual(result["totals"]["conservative_capacity"], 8993 * 1 + 2)
        self.assertEqual(result["totals"]["planning_capacity"], 8993 * 2 + 2)
        self.assertEqual(result["totals"]["upper_illustrative_capacity"], 8993 * 2 + 3)
        self.assertEqual(result["totals"]["readiness_capacity_eligible_units"], 8994)

    def test_unknown_availability_and_households_are_explicitly_unverified(self):
        document, allocation = self.fixture()
        result = assess(document, allocation)
        self.assertEqual(result["totals"]["availability_unverified_units"], 1)
        self.assertEqual(result["totals"]["suitability_unverified_units"], 0)
        self.assertEqual(result["totals"]["fitout_unverified_units"], 0)
        self.assertEqual(result["totals"]["readiness_qualified_units"], 8997)
        self.assertEqual(result["totals"]["readiness_not_qualified_units"], 3)
        self.assertEqual(result["totals"]["readiness_provenance_verified_units"], 8999)
        self.assertEqual(result["totals"]["readiness_provenance_unverified_units"], 1)
        self.assertEqual(result["status"], "READINESS_SHORTFALL")
        self.assertEqual(result["limitations"]["readiness_shortfall_units"], 3)
        self.assertEqual(result["totals"]["residential_allocation_unassigned_units"], 9000)
        self.assertEqual(result["limitations"]["actual_habitability"], "UNVERIFIED")
        self.assertEqual(result["limitations"]["actual_household_composition"], "UNVERIFIED")
        self.assertEqual(result["limitations"]["infrastructure_capacity"], "UNVERIFIED")
        self.assertFalse(result["database_write_performed"])
        self.assertFalse(result["neon_write_performed"])

    def test_rejects_non_exact_selection(self):
        document, allocation = self.fixture()
        allocation["records"].pop()
        with self.assertRaisesRegex(ValueError, "exactly 9,000"):
            assess(document, allocation)


    def test_neighbourhood_capacity_rows_reconcile_to_all_selected_units(self):
        document, allocation = self.fixture()
        for index, record in enumerate(allocation["records"]):
            record["neighbourhood_id"] = "N1" if index < 4500 else "N2"
        result = assess(document, allocation)
        self.assertEqual(result["neighbourhood_count"], 2)
        for metric in (
            "selected_units", "floor_area_verified_units", "missing_floor_area_units",
            "unsuitable_condition_units", "availability_available_units",
            "availability_unverified_units", "suitability_suitable_units",
            "suitability_restricted_units", "fitout_complete_units",
            "fitout_partial_units", "readiness_qualified_units",
            "readiness_provenance_verified_units", "readiness_capacity_eligible_units",
            "conservative_capacity", "planning_capacity", "upper_illustrative_capacity",
        ):
            self.assertEqual(
                sum(row[metric] for row in result["neighbourhoods"]),
                result["totals"][metric],
                msg=f"neighbourhood values do not reconcile for {metric}",
            )


if __name__ == "__main__":
    unittest.main()
