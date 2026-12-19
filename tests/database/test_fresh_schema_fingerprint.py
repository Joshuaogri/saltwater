import unittest

from scripts.fresh_schema_fingerprint import (
    canonical_json, normalize_pg_dump, sha256_json,
)


class FreshSchemaFingerprintTests(unittest.TestCase):
    def test_pg_dump_header_and_random_restrict_tokens_are_removed(self):
        first = """-- Dumped from database version: 18.7
-- Dumped by pg_dump version: 18.7
\\restrict random-token-one
CREATE SCHEMA sw_core;
CREATE TABLE sw_core.example (id integer);
\\unrestrict random-token-one
"""
        second = first.replace("random-token-one", "random-token-two")
        self.assertEqual(normalize_pg_dump(first), normalize_pg_dump(second))
        self.assertNotIn("random-token-one", normalize_pg_dump(first))

    def test_canonical_json_is_independent_of_mapping_insertion_order(self):
        left = {"b": 2, "a": {"y": 1, "x": 0}}
        right = {"a": {"x": 0, "y": 1}, "b": 2}
        self.assertEqual(canonical_json(left), canonical_json(right))
        self.assertEqual(sha256_json(left), sha256_json(right))

    def test_pg_dump_normalization_preserves_schema_ddl(self):
        dump = """-- Dumped by pg_dump version: 18.7
CREATE SCHEMA sw_core;
CREATE TABLE sw_core.example (id integer NOT NULL);
ALTER TABLE sw_core.example OWNER TO sw_core_owner;
"""
        normalized = normalize_pg_dump(dump)
        self.assertIn("CREATE SCHEMA sw_core;", normalized)
        self.assertIn("CREATE TABLE sw_core.example", normalized)
        self.assertIn("OWNER TO sw_core_owner", normalized)


if __name__ == "__main__":
    unittest.main()
