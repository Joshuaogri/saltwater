import importlib.util
import json
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[2] / "scripts" / "build_city_explorer_index.py"
SPEC = importlib.util.spec_from_file_location("city_explorer_index", SCRIPT)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)

class CityExplorerIndexTests(unittest.TestCase):
    def test_builds_all_four_categories_from_canonical_source(self):
        source = {
            "dataset_id": "fixture-v1",
            "operational_release": "release-1",
            "districts": [{"id": "SW-D01", "name": "Westgate", "role": "Western district"}],
            "neighbourhoods": [{"id": "SW-D01-N1", "name": "Westgate Gardens", "district_id": "SW-D01"}],
            "roads": [{"id": "SWR-01", "name": "Crown Street", "class": "primary_arterial", "axis": "north_south"}],
            "features": [{"id": "SW-POI-001", "properties": {"entity_type": "landmark", "name": "Assembly Hall"}}],
        }
        result = MODULE.build_index(source)
        self.assertEqual(result["counts"], {"districts": 1, "neighbourhoods": 1, "roads": 1, "landmarks": 1})
        self.assertEqual(result["categories"]["neighbourhoods"][0]["district_name"], "Westgate")
        self.assertEqual(result["categories"]["roads"][0]["id"], "SWR-01")
        self.assertEqual(result["categories"]["landmarks"][0]["name"], "Assembly Hall")

    def test_ignores_non_landmark_features(self):
        result = MODULE.build_index({"features": [
            {"id": "SW-GEO-001", "properties": {"entity_type": "city_state_boundary", "name": "Boundary"}},
            {"id": "SW-POI-001", "properties": {"entity_type": "landmark", "name": "Assembly Hall"}},
        ]})
        self.assertEqual([x["id"] for x in result["categories"]["landmarks"]], ["SW-POI-001"])

if __name__ == "__main__":
    unittest.main()
