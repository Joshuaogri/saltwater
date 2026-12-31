import copy
import json
import unittest
from pathlib import Path

from runtime.parcel_candidate_generator import build_candidates
from runtime.parcel_dossier_generator import build_parcel_dossiers
from runtime.physical_asset_inventory_generator import build_asset_inventory
from runtime.building_access_candidate_audit import audit_building_access_candidates
from runtime.building_access_connector_audit import audit_direct_access_connectors
from runtime.building_access_connector_topology_audit import audit_connector_topology
from runtime.building_access_route_corridor_audit import build_route_corridor_candidates
from runtime.bp02_npc_access_validation import (
    GEOMETRY_PASS, REVIEW_REQUIRED, review_access_points,
)

ROOT = Path(__file__).resolve().parents[2]
SOURCE = json.loads((ROOT / "data/geography/saltwater-geography-v1.json").read_text())


class BP02NPCAccessValidationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.candidates = build_candidates(SOURCE)
        cls.dossiers = build_parcel_dossiers(SOURCE, cls.candidates)
        cls.inventory = build_asset_inventory(SOURCE, cls.candidates, cls.dossiers)
        cls.direct = audit_direct_access_connectors(
            SOURCE, cls.candidates, cls.dossiers, cls.inventory
        )
        cls.topology = audit_connector_topology(
            SOURCE, cls.candidates, cls.dossiers, cls.inventory
        )
        cls.corridors = build_route_corridor_candidates(
            SOURCE, cls.candidates, cls.dossiers, cls.inventory
        )
        cls.report = review_access_points(
            cls.inventory, cls.direct, cls.topology, cls.corridors
        )

    def test_npc_director_accounts_for_all_2948_locators(self):
        self.assertEqual(self.report["total_access_points_reviewed"], 2948)
        self.assertEqual(len(self.report["records"]), 2948)
        self.assertEqual(
            self.report["geometry_review_passed_frontage_candidates"]
            + self.report["npc_review_required"],
            2948,
        )
        self.assertEqual(len({
            row["access_point_id"] for row in self.report["records"]
        }), 2948)
        self.assertGreater(
            self.report["geometry_review_passed_frontage_candidates"], 0,
            "Valid frontage candidates must not all be rejected by the NPC precheck",
        )

    def test_no_candidate_is_misrepresented_as_a_verified_entrance(self):
        self.assertEqual(self.report["entrances_verified"], 0)
        self.assertTrue(all(
            row["entrance_verification_status"] == "NOT_VERIFIED_NO_PHYSICAL_OR_GAMEPLAY_ACCESS_EVIDENCE"
            for row in self.report["records"]
        ))
        self.assertTrue(all(
            row["vehicle_access_status"] == "NOT_ASSESSED"
            and row["pedestrian_access_status"] == "NOT_ASSESSED"
            for row in self.report["records"]
        ))

    def test_point_contact_candidates_are_never_geometry_passed(self):
        rows = [
            row for row in self.report["records"]
            if row["road_link_basis"] == "NEAREST_ROAD_RESERVE_PROXIMITY_CANDIDATE"
        ]
        self.assertEqual(len(rows), 4)
        self.assertTrue(all(row["geometry_review_status"] == REVIEW_REQUIRED for row in rows))

    def test_geometry_pass_is_only_a_frontage_candidate(self):
        passed = [
            row for row in self.report["records"]
            if row["geometry_review_status"] == GEOMETRY_PASS
        ]
        self.assertTrue(all(
            row["road_link_basis"] == "NEAREST_STRAIGHT_LINE_FRONTAGE_CANDIDATE"
            and row["candidate_route_corridor_id"]
            for row in passed
        ))
        self.assertTrue(all(
            "not proof of a built or usable entrance" in row["reason"]
            for row in passed
        ))

    def test_rejects_operational_inventory_and_write_evidence(self):
        bad_inventory = copy.deepcopy(self.inventory)
        bad_inventory["operational_approval"] = True
        with self.assertRaisesRegex(ValueError, "non-operational"):
            review_access_points(bad_inventory, self.direct, self.topology, self.corridors)
        bad_direct = copy.deepcopy(self.direct)
        bad_direct["database_write_performed"] = True
        with self.assertRaisesRegex(ValueError, "read-only"):
            review_access_points(self.inventory, bad_direct, self.topology, self.corridors)

    def test_reports_zero_database_writes(self):
        self.assertFalse(self.report["database_write_performed"])
        self.assertFalse(self.report["neon_write_performed"])


if __name__ == "__main__":
    unittest.main()
