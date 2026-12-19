import json
import tempfile
import unittest
from pathlib import Path

from scripts.fresh_schema_fingerprint import (
    FingerprintError, canonical_json, load_manifest, sha256_json,
)


class FreshSchemaFingerprintTests(unittest.TestCase):
    def test_canonical_json_is_independent_of_mapping_insertion_order(self):
        left = {"b": 2, "a": {"y": 1, "x": 0}}
        right = {"a": {"x": 0, "y": 1}, "b": 2}
        self.assertEqual(canonical_json(left), canonical_json(right))
        self.assertEqual(sha256_json(left), sha256_json(right))

    def test_loads_versioned_bootstrap_manifest(self):
        manifest = load_manifest()
        self.assertEqual(manifest["migration_version"], 1)
        self.assertEqual(manifest["schemas"], ["public", "sw_core"])
        self.assertEqual(
            sorted(manifest["roles"]),
            ["sw_core_owner", "sw_game_command", "sw_game_readonly",
             "sw_migration_executor", "sw_schema_verifier"],
        )
        self.assertEqual(manifest["extensions"], ["plpgsql"])
        self.assertEqual(manifest["pg_catalog_collations"], ["und-x-icu"])
        self.assertTrue(all(
            role["replication"] is False and role["bypassrls"] is False
            for role in manifest["roles"].values()
        ))

    def test_manifest_preserves_multiple_grants_for_one_role_pair(self):
        value = {
            "manifest_version": 1,
            "migration_version": 1,
            "schemas": ["public", "sw_core"],
            "roles": {"sw_core_owner": {}, "sw_migration_executor": {}},
            "role_memberships": [
                {"granted_role": "sw_core_owner", "member": "sw_migration_executor",
                 "admin_option": False, "inherit_option": False, "set_option": True},
                {"granted_role": "sw_core_owner", "member": "sw_migration_executor",
                 "admin_option": True, "inherit_option": False, "set_option": False},
            ],
            "extensions": ["plpgsql"],
            "pg_catalog_collations": ["und-x-icu"],
        }
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "manifest.json"
            path.write_text(json.dumps(value), encoding="utf-8")
            self.assertEqual(len(load_manifest(path)["role_memberships"]), 2)

    def test_committed_manifests_preserve_expected_role_membership_grants(self):
        root = Path(__file__).resolve().parents[2]
        for version, expected_count in ((2, 3), (3, 3), (4, 5)):
            manifest_path = root / "db/schema-manifests" / f"{version:04d}.json"
            with self.subTest(manifest=manifest_path.name):
                manifest = load_manifest(manifest_path)
                self.assertEqual(len(manifest["role_memberships"]), expected_count)

    def test_rejects_unsorted_or_duplicate_schema_allowlist(self):
        value = {
            "manifest_version": 1,
            "migration_version": 1,
            "schemas": ["sw_core", "public"],
            "roles": {},
            "role_memberships": [],
            "extensions": ["plpgsql"],
            "pg_catalog_collations": ["und-x-icu"],
        }
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "manifest.json"
            path.write_text(json.dumps(value), encoding="utf-8")
            with self.assertRaisesRegex(FingerprintError, "unique and sorted"):
                load_manifest(path)

    def test_rejects_unknown_manifest_version(self):
        value = {
            "manifest_version": 2,
            "migration_version": 1,
            "schemas": ["public", "sw_core"],
            "roles": {},
            "role_memberships": [],
            "extensions": ["plpgsql"],
        }
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "manifest.json"
            path.write_text(json.dumps(value), encoding="utf-8")
            with self.assertRaisesRegex(FingerprintError, "Unsupported"):
                load_manifest(path)


if __name__ == "__main__":
    unittest.main()
