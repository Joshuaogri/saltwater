import unittest

from scripts.fresh_schema_fingerprint import exclude_bp02_domain_objects


class BP02DomainFingerprintBoundaryTests(unittest.TestCase):
    def test_excludes_only_bp02_domain_objects_not_0004_foundation(self):
        catalogue = {
            "relations": [
                ("sw_geo", "bp02_release", "r"),
                ("sw_geo", "bp02_release_pkey", "i"),
                ("sw_geo", "bp02_address", "r"),
                ("sw_geo", "bp02_address_pkey", "i"),
            ],
            "columns": [
                ("sw_geo", "bp02_release", 1, "release_id"),
                ("sw_geo", "bp02_release_pkey", 1, "release_id"),
                ("sw_geo", "bp02_address", 1, "source_id"),
            ],
            "constraints": [
                ("sw_geo", "bp02_release", "bp02_release_pkey"),
                ("sw_geo", "bp02_address", "bp02_address_pkey"),
            ],
            "indexes": [
                ("sw_geo", "bp02_release", "bp02_release_pkey"),
                ("sw_geo", "bp02_address", "bp02_address_pkey"),
            ],
            "sequences": [],
            "types": [
                ("sw_geo", "bp02_release", "c"),
                ("sw_geo", "_bp02_release", "b"),
                ("sw_geo", "bp02_address", "c"),
            ],
            "enum_labels": [],
            "triggers": [],
            "policies": [],
            "rules": [],
            "partitions": [],
            "partitioned_tables": [],
            "publication_tables": [],
        }
        result = exclude_bp02_domain_objects(catalogue)
        self.assertEqual(result["relations"], [
            ("sw_geo", "bp02_address", "r"),
            ("sw_geo", "bp02_address_pkey", "i"),
        ])
        self.assertEqual(result["columns"], [("sw_geo", "bp02_address", 1, "source_id")])
        self.assertEqual(result["constraints"], [("sw_geo", "bp02_address", "bp02_address_pkey")])
        self.assertEqual(result["indexes"], [("sw_geo", "bp02_address", "bp02_address_pkey")])
        self.assertEqual(result["types"], [("sw_geo", "bp02_address", "c")])


if __name__ == "__main__":
    unittest.main()
