import json
import unittest
from pathlib import Path

from runtime.property_world_generator import build_property_world, to_columnar_document, _bp02_stable_id

ROOT = Path(__file__).resolve().parents[2]


class CanonicalPropertyWorldTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        source = json.loads((ROOT / "data/geography/saltwater-geography-v1.json").read_text())
        cls.world = build_property_world(source)

    def test_dataset_is_canonical_fictional_game_world(self):
        self.assertEqual(self.world["dataset_id"], "SW-PROPERTY-WORLD-V1")
        self.assertEqual(self.world["canon_status"], "CANONICAL_FICTIONAL_GAME_WORLD")
        self.assertTrue(self.world["lineage"]["fictional_world_facts"])

    def test_property_building_premises_unit_hierarchy_is_resolvable(self):
        w = self.world
        properties = {x["property_id"]: x for x in w["properties"]}
        buildings = {x["building_id"]: x for x in w["buildings"]}
        premises = {x["premises_id"]: x for x in w["premises"]}
        units = {x["unit_id"]: x for x in w["units"]}
        self.assertEqual(len(properties), len(w["properties"]))
        self.assertEqual(len(buildings), len(w["buildings"]))
        self.assertEqual(len(premises), len(w["premises"]))
        self.assertEqual(len(units), len(w["units"]))
        for b in buildings.values():
            self.assertIn(b["property_id"], properties)
            self.assertGreaterEqual(len(b["premises_ids"]), 1)
            for prem_id in b["premises_ids"]:
                self.assertIn(prem_id, premises)
                self.assertEqual(premises[prem_id]["building_id"], b["building_id"])
        for p in premises.values():
            self.assertIn(p["building_id"], buildings)
            self.assertGreaterEqual(len(p["unit_ids"]), 1)
            for unit_id in p["unit_ids"]:
                self.assertIn(unit_id, units)
                self.assertEqual(units[unit_id]["premises_id"], p["premises_id"])

    def test_every_property_has_address_and_ownership(self):
        w = self.world
        addresses = {x["address_id"]: x for x in w["addresses"]}
        owners = {x["organisation_id"] for x in w["owner_organisations"]}
        interests = {x["property_id"]: x for x in w["ownership_interests"]}
        self.assertEqual(len(addresses), len(w["properties"]))
        self.assertEqual(len(interests), len(w["properties"]))
        self.assertEqual(len({p["bp02_parcel_id"] for p in w["properties"]}), len(w["properties"]))
        self.assertEqual(len({p["bp02_address_id"] for p in w["properties"]}), len(w["properties"]))
        for p in w["properties"]:
            self.assertEqual(p["bp02_parcel_id"], _bp02_stable_id("SWP", p["source_candidate_parcel_id"]))
            self.assertEqual(p["bp02_address_id"], _bp02_stable_id("SWA", p["address_id"]))
            self.assertEqual(addresses[p["address_id"]]["bp02_parcel_id"], p["bp02_parcel_id"])
            self.assertEqual(addresses[p["address_id"]]["bp02_address_id"], p["bp02_address_id"])
            self.assertIn(p["address_id"], addresses)
            self.assertIn(p["property_id"], interests)
            self.assertIn(interests[p["property_id"]]["owner_organisation_id"], owners)
            self.assertTrue(addresses[p["address_id"]]["address_label"])

    def test_every_access_point_has_constructed_route_to_named_road(self):
        w = self.world
        routes = {x["access_point_id"]: x for x in w["access_routes"]}
        access_ids = {x["access_point_id"] for x in w["access_points"]}
        self.assertEqual(len(routes), len(w["access_routes"]))
        self.assertEqual(access_ids, set(routes))
        for a in w["access_points"]:
            route = routes[a["access_point_id"]]
            self.assertEqual(route["route_state"], "open")
            self.assertTrue(route["road_id"])
            self.assertTrue(route["road_segment_ids"])
            self.assertTrue(route["pedestrian_access"])
            self.assertTrue(route["emergency_access"])
            self.assertGreaterEqual(route["width_m"], 1.8)

    def test_access_points_are_linked_to_building_or_site(self):
        buildings = {x["building_id"] for x in self.world["buildings"]}
        properties = {x["property_id"] for x in self.world["properties"]}
        for a in self.world["access_points"]:
            self.assertTrue(a["access_point_id"])
            self.assertEqual(a["effective_from_tick"], 0)
            self.assertIsNone(a["effective_to_tick"])
            self.assertEqual(a["bp02_coordinate_reference"], "SW-LOCAL-METRE-GRID-V1")
            self.assertIn(a["canonical_status"], ("active", "ACTIVE"))
            self.assertIn(a["bp02_locator_status"], ("BOUND_TO_BP02_ACCESS_POINT", "BP04_SITE_LOCATOR_IN_BP02_LOCAL_CRS"))
            self.assertEqual(len(a["point_m"]), 2)
            self.assertTrue(all(isinstance(value, (int, float)) for value in a["point_m"]))
            if a["bp02_locator_status"] == "BOUND_TO_BP02_ACCESS_POINT":
                self.assertEqual(a["bp02_access_point_id"], a["access_point_id"])
            else:
                self.assertIsNone(a["bp02_access_point_id"])
            self.assertIn(a["property_id"], properties)
            if a["building_id"] is not None:
                self.assertIn(a["building_id"], buildings)
            else:
                self.assertEqual(a["access_type"], "site_entrance_gate")

    def test_four_proximity_sites_receive_shared_access_spurs(self):
        spurs = [r for r in self.world["access_routes"] if r["route_type"] == "shared_access_spur"]
        self.assertGreaterEqual(len(spurs), 4)
        self.assertTrue(all(r["fictional_access_basis"] == "constructed_in_game_route" for r in spurs))


    def test_multi_building_campuses_have_distinct_building_numbers_and_access(self):
        grouped = {}
        for building in self.world["buildings"]:
            grouped.setdefault(building["property_id"], []).append(building)
        campuses = [rows for rows in grouped.values() if len(rows) > 1]
        self.assertGreater(len(campuses), 0)
        routes = {x["access_point_id"] for x in self.world["access_routes"]}
        access = {x["access_point_id"] for x in self.world["access_points"]}
        self.assertEqual(routes, access)
        for rows in campuses:
            self.assertEqual(len({x["building_number"] for x in rows}), len(rows))
            self.assertEqual(len({x["building_id"] for x in rows}), len(rows))
            for row in rows:
                self.assertGreaterEqual(len(row["access_point_ids"]), 2)

    def test_every_unit_has_controlled_readiness_and_fictional_provenance(self):
        vocabularies = {
            "availability_status": {"available", "occupied", "reserved", "under_maintenance", "not_available"},
            "suitability_state": {"suitable", "restricted", "unsuitable", "not_assessed"},
            "fitout_state": {"complete", "partial", "incomplete", "not_assessed"},
        }
        for unit in self.world["units"]:
            for field, allowed in vocabularies.items():
                self.assertIn(unit[field], allowed)
            self.assertEqual(unit["readiness_effective_from_tick"], 0)
            self.assertEqual(
                unit["readiness_source_ref"],
                f"SW-PROPERTY-WORLD-GENERATOR-001:{unit['unit_id']}:readiness-v1",
            )
            self.assertEqual(unit["readiness_evidence_class"], "generated_fictional_canon")

    def test_readiness_values_are_deterministic_for_stable_unit_ids(self):
        from runtime.property_world_generator import _pick
        unit = self.world["units"][0]
        uid = unit["unit_id"]
        self.assertEqual(
            unit["availability_status"],
            _pick(
                ["available", "available", "available", "available", "occupied",
                 "reserved", "under_maintenance", "not_available"],
                uid + "-readiness-availability-v1",
            ),
        )
        self.assertEqual(
            unit["suitability_state"],
            _pick(
                ["suitable", "suitable", "suitable", "suitable", "suitable",
                 "restricted", "unsuitable", "not_assessed"],
                uid + "-readiness-suitability-v1",
            ),
        )
        self.assertEqual(
            unit["fitout_state"],
            _pick(
                ["complete", "complete", "complete", "complete", "complete",
                 "partial", "incomplete", "not_assessed"],
                uid + "-readiness-fitout-v1",
            ),
        )

    def test_unit_occupancy_does_not_create_people(self):
        self.assertEqual(self.world["summary"]["population_created"], 0)
        self.assertEqual(self.world["summary"]["unassigned_resident_count"], 0)
        self.assertEqual(self.world["population_admission_policy"], "UNCAPPED")
        self.assertNotIn("city_population_hard_cap", self.world)
        self.assertTrue(all(not u["occupant_person_ids"] for u in self.world["units"]))

    def test_all_identifiers_are_unique_within_entity_type(self):
        groups = [
            self.world["properties"], self.world["addresses"], self.world["buildings"],
            self.world["premises"], self.world["units"], self.world["access_points"],
            self.world["access_routes"], self.world["site_features"],
            self.world["building_components"], self.world["premises_rooms"],
            self.world["ownership_interests"], self.world["owner_organisations"],
        ]
        fields = [
            "property_id","address_id","building_id","premises_id","unit_id",
            "access_point_id","route_id","site_feature_id","component_id",
            "room_id","ownership_interest_id","organisation_id",
        ]
        for rows, field in zip(groups, fields):
            values = [x[field] for x in rows]
            self.assertEqual(len(values), len(set(values)), field)

    def test_persisted_textual_dataset_is_valid_json_and_count_consistent(self):
        path = ROOT / "data/property/saltwater-property-world-v1.json"
        document = json.loads(path.read_text(encoding="utf-8"))
        self.assertEqual(document["schema"], "saltwater-canonical-property-world-columnar/1.0")
        self.assertEqual(document["metadata"]["summary"]["property_count"], 420)
        self.assertEqual(len(document["tables"]["units"]["rows"]), self.world["summary"]["unit_count"])
        self.assertEqual(len(document["tables"]["access_routes"]["rows"]), self.world["summary"]["constructed_access_route_count"])
        self.assertGreater(path.stat().st_size, 0)

    def test_textual_storage_format_is_columnar_and_lossless_for_counts(self):
        document = to_columnar_document(self.world)
        self.assertEqual(document["storage_format"], "textual_json_columnar_v1")
        self.assertEqual(document["record_schema"], "saltwater-canonical-property-world/1.0")
        self.assertEqual(len(document["tables"]["properties"]["rows"]), self.world["summary"]["property_count"])
        self.assertEqual(len(document["tables"]["units"]["rows"]), self.world["summary"]["unit_count"])
        self.assertIn("unit_id", document["tables"]["units"]["columns"])
        self.assertIn("occupant_person_ids", document["tables"]["units"]["columns"])

    def test_summary_counts_match_records(self):
        w = self.world
        self.assertEqual(w["summary"]["property_count"], len(w["properties"]))
        self.assertEqual(w["summary"]["building_count"], len(w["buildings"]))
        self.assertEqual(w["summary"]["premises_count"], len(w["premises"]))
        self.assertEqual(w["summary"]["unit_count"], len(w["units"]))
        residential_ids = {p["property_id"] for p in w["properties"] if p["primary_use"] == "dwelling"}
        residential_units = [u for u in w["units"] if u["unit_class"] == "dwelling" and u["property_id"] in residential_ids]
        self.assertEqual(w["summary"]["residential_property_count"], len(residential_ids))
        self.assertEqual(w["summary"]["residential_dwelling_unit_count"], len(residential_units))
        self.assertTrue(residential_units)
        self.assertTrue(all(u["physical_capacity"] is None for u in residential_units))
        mixed_ids = {p["property_id"] for p in w["properties"] if p["primary_use"] == "mixed_use"}
        mixed_units = [u for u in w["units"] if u["unit_class"] == "dwelling" and u["property_id"] in mixed_ids]
        self.assertEqual(w["summary"]["mixed_use_property_count"], len(mixed_ids))
        self.assertEqual(w["summary"]["mixed_use_dwelling_unit_count"], len(mixed_units))
        self.assertTrue(mixed_units, "mixed-use sites must contribute dwelling units")
        self.assertEqual(w["summary"]["household_eligible_dwelling_unit_count"], len(residential_units) + len(mixed_units))
        mixed_building_ids = {
            b["building_id"] for b in w["buildings"] if b["property_id"] in mixed_ids
        }
        mixed_dwelling_premises = {
            p["premises_id"] for p in w["premises"]
            if p["building_id"] in mixed_building_ids and p["premises_type"] == "residential_common"
        }
        self.assertTrue(mixed_dwelling_premises)
        self.assertTrue(all(u["premises_id"] in mixed_dwelling_premises for u in mixed_units))
        self.assertEqual(w["summary"]["address_count"], len(w["addresses"]))
        self.assertEqual(w["summary"]["access_point_count"], len(w["access_points"]))
        self.assertEqual(w["summary"]["constructed_access_route_count"], len(w["access_routes"]))


if __name__ == "__main__":
    unittest.main()
