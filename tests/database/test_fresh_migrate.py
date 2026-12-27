import json
import tempfile
import unittest
from pathlib import Path

from scripts.fresh_migrate import (
    Migration, _plan, _set_migration_context, _pre_0012_domain_overlay_present,
    discover, unwrap_transaction, validate_ledger_rows,
    _is_known_production_v12_overlay,
)
from scripts.fresh_schema_fingerprint import load_manifest


class FreshMigrationRunnerTests(unittest.TestCase):
    def test_known_v12_overlay_requires_exact_production_target_and_hash(self):
        migration = Migration(
            12, "bp35_bp05_chief_term_event_interface", Path("0012.sql"),
            "a" * 64, Path("0012.json"), "b" * 64,
        )
        target = {
            "project_id": "misty-breeze-20463094",
            "branch_id": "br-still-cloud-bdvaw8u4",
            "database": "neondb",
        }
        self.assertTrue(_is_known_production_v12_overlay(
            migration,
            "32ca74dea96f7e23be5360be9a3b8f3b5089f322adb405ece5ba17015a0f28cb",
            "55f7df31f3e13ac0caeee116f4c1cbf0a9dd5e8c8a90a9e6d779b169502e22bb",
            target,
        ))
        wrong_branch = dict(target, branch_id="br-not-production")
        self.assertFalse(_is_known_production_v12_overlay(
            migration,
            "32ca74dea96f7e23be5360be9a3b8f3b5089f322adb405ece5ba17015a0f28cb",
            "55f7df31f3e13ac0caeee116f4c1cbf0a9dd5e8c8a90a9e6d779b169502e22bb",
            wrong_branch,
        ))
        self.assertFalse(_is_known_production_v12_overlay(
            migration,
            "32ca74dea96f7e23be5360be9a3b8f3b5089f322adb405ece5ba17015a0f28cb",
            "55f7df31f3e13ac0caeee116f4c1cbf0a9dd5e8c8a90a9e6d779b169502e22bc",
            target,
        ))

    def test_pre_0012_overlay_accepts_a_reviewed_partial_domain_schema_set(self):
        root = Path(__file__).resolve().parents[2]
        manifest = load_manifest(root / "db/schema-manifests" / "0012.json")

        class Result:
            def __init__(self, rows):
                self.rows = rows
            def fetchall(self):
                return self.rows

        class Connection:
            def __init__(self, schemas, roles, extensions):
                self.values = (schemas, roles, extensions)
            def execute(self, sql):
                if "FROM pg_namespace" in sql:
                    return Result([(value,) for value in sorted(self.values[0])])
                if "FROM pg_roles" in sql:
                    return Result([(value,) for value in sorted(self.values[1])])
                if "FROM pg_extension" in sql:
                    return Result([(value,) for value in sorted(self.values[2])])
                raise AssertionError(f"Unexpected catalogue query: {sql}")

        schemas = set(manifest["schemas"]) | {"sw_auth"}
        roles = set(manifest["roles"]) | {"sw_auth_owner"}
        extensions = set(manifest["extensions"]) | {"pgcrypto"}
        self.assertTrue(_pre_0012_domain_overlay_present(
            Connection(schemas, roles, extensions), manifest
        ))

    def test_pre_0012_overlay_rejects_unreviewed_domain_role(self):
        root = Path(__file__).resolve().parents[2]
        manifest = load_manifest(root / "db/schema-manifests" / "0012.json")

        class Result:
            def __init__(self, rows):
                self.rows = rows
            def fetchall(self):
                return self.rows

        class Connection:
            def execute(self, sql):
                if "FROM pg_namespace" in sql:
                    return Result([(value,) for value in manifest["schemas"]])
                if "FROM pg_roles" in sql:
                    return Result([(value,) for value in sorted(set(manifest["roles"]) | {"sw_unapproved_owner"})])
                if "FROM pg_extension" in sql:
                    return Result([(value,) for value in manifest["extensions"]])
                raise AssertionError(f"Unexpected catalogue query: {sql}")

        with self.assertRaisesRegex(RuntimeError, "Unreviewed pre-0012 catalogue inventory"):
            _pre_0012_domain_overlay_present(Connection(), manifest)

    def test_discover_requires_matching_versioned_manifest(self):
        manifest = load_manifest()
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            migrations = root / "migrations"
            manifests = root / "manifests"
            migrations.mkdir()
            manifests.mkdir()
            (migrations / "0001_database_bootstrap.sql").write_text(
                "-- bootstrap\nBEGIN;\nSELECT 1;\nCOMMIT;\n", encoding="utf-8"
            )
            (manifests / "0001.json").write_text(json.dumps(manifest), encoding="utf-8")
            found = discover(migrations, manifests)
            self.assertEqual([item.version for item in found], [1])
            self.assertEqual(found[0].name, "database_bootstrap")

    def test_discover_rejects_missing_manifest(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            migrations = root / "migrations"
            manifests = root / "manifests"
            migrations.mkdir()
            manifests.mkdir()
            (migrations / "0001_first.sql").write_text("BEGIN; SELECT 1; COMMIT;")
            with self.assertRaisesRegex(ValueError, "Missing versioned schema manifest"):
                discover(migrations, manifests)

    def test_discover_rejects_migration_gap(self):
        manifest = load_manifest()
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            migrations = root / "migrations"
            manifests = root / "manifests"
            migrations.mkdir()
            manifests.mkdir()
            (migrations / "0001_first.sql").write_text("BEGIN; SELECT 1; COMMIT;")
            (migrations / "0003_third.sql").write_text("BEGIN; SELECT 3; COMMIT;")
            (manifests / "0001.json").write_text(json.dumps(manifest), encoding="utf-8")
            manifest["migration_version"] = 3
            (manifests / "0003.json").write_text(json.dumps(manifest), encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "contiguous"):
                discover(migrations, manifests)

    def test_unwraps_exact_outer_transaction(self):
        source = "-- migration header\nBEGIN;\nSELECT 1;\nCOMMIT;\n"
        self.assertEqual(unwrap_transaction(source), "\nSELECT 1;\n")

    def test_rejects_nested_transaction_control(self):
        source = "BEGIN;\nSELECT 1;\nBEGIN;\nSELECT 2;\nCOMMIT;\nCOMMIT;"
        with self.assertRaisesRegex(ValueError, "Nested transaction control"):
            unwrap_transaction(source)

    def test_ledger_validation_requires_exact_migration_and_manifest_hashes(self):
        with tempfile.TemporaryDirectory() as tmp:
            migration_path = Path(tmp) / "0001_database_bootstrap.sql"
            migration_path.write_bytes(b"x" * 100)
            migration = Migration(
                1, "database_bootstrap", migration_path,
                "a" * 64, Path("0001.json"), "b" * 64,
            )
            row = (1, "database_bootstrap", "a" * 64, "b" * 64, "c" * 40, 100, "d" * 64)
            self.assertEqual(validate_ledger_rows([row], [migration]), {1})
            bad = (1, "database_bootstrap", "a" * 64, "f" * 64, "c" * 40, 100, "d" * 64)
            with self.assertRaisesRegex(RuntimeError, "manifest checksum drift"):
                validate_ledger_rows([bad], [migration])


    def test_apply_context_is_set_transaction_locally_for_sql_migrations(self):
        class Cursor:
            def __init__(self):
                self.calls=[]
            def execute(self, sql, params):
                self.calls.append((sql, params))
        cursor=Cursor()
        _set_migration_context(
            cursor,
            approval_reference="APPROVED:" + "a" * 64,
            database_bytes_before=132218880,
            target_project_id="misty-breeze-20463094",
            target_branch_id="br-still-cloud-bdvaw8u4",
        )
        self.assertEqual(len(cursor.calls),4)
        self.assertTrue(all(sql=="SELECT set_config(%s,%s,true)" for sql,_ in cursor.calls))
        self.assertEqual([params[0] for _,params in cursor.calls], [
            "sw_migration.approval_reference",
            "sw_migration.database_bytes_before",
            "sw_migration.target_project_id",
            "sw_migration.target_branch_id",
        ])
        self.assertEqual(cursor.calls[0][1][1], "APPROVED:" + "a" * 64)
        self.assertEqual(cursor.calls[1][1][1], "132218880")
        self.assertEqual(cursor.calls[2][1][1], "misty-breeze-20463094")
        self.assertEqual(cursor.calls[3][1][1], "br-still-cloud-bdvaw8u4")

    def test_preflight_plan_is_bound_to_target_and_artifact(self):
        with tempfile.TemporaryDirectory() as tmp:
            migration_path = Path(tmp) / "0001_database_bootstrap.sql"
            migration_path.write_bytes(b"x" * 100)
            migration = Migration(
                1, "database_bootstrap", migration_path,
                "a" * 64, Path("0001.json"), "b" * 64,
            )
            pending_a, hash_a, bytes_a = _plan([migration], set(), 1, {"branch_id": "production"})
            pending_b, hash_b, bytes_b = _plan([migration], set(), 1, {"branch_id": "other"})
            self.assertEqual(len(pending_a), 1)
            self.assertEqual(bytes_a, 100)
            self.assertEqual(bytes_b, bytes_a)
            self.assertNotEqual(hash_a, hash_b)


if __name__ == "__main__":
    unittest.main()
