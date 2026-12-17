import hashlib
import tempfile
import unittest
from pathlib import Path

from scripts.migrate import discover, schema_fingerprint, select_migrations, unwrap_transaction


class MigrationDiscoveryTests(unittest.TestCase):
    def test_discovers_ordered_files_and_hashes_exact_bytes(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            first = b"-- one\nBEGIN;\nSELECT 1;\nCOMMIT;\n"
            second = b"-- two\nBEGIN;\nSELECT 2;\nCOMMIT;\n"
            (root / "0001_first.sql").write_bytes(first)
            (root / "0002_second.sql").write_bytes(second)
            result = discover(root)
            self.assertEqual([m.version for m in result], [1, 2])
            self.assertEqual(result[0].checksum, hashlib.sha256(first).hexdigest())


    def test_selects_only_the_requested_migration_prefix(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for version in range(1, 5):
                (root / f"{version:04d}_migration_{version}.sql").write_text(
                    f"BEGIN; SELECT {version}; COMMIT;"
                )
            migrations = discover(root)
            selected = select_migrations(migrations, through_version=3)
            self.assertEqual([m.version for m in selected], [1, 2, 3])

    def test_rejects_unknown_migration_upper_bound(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "0001_first.sql").write_text("BEGIN; SELECT 1; COMMIT;")
            migrations = discover(root)
            with self.assertRaisesRegex(ValueError, "Unknown migration upper bound"):
                select_migrations(migrations, through_version=2)

    def test_default_selection_keeps_the_full_sequence(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for version in range(1, 4):
                (root / f"{version:04d}_migration_{version}.sql").write_text(
                    f"BEGIN; SELECT {version}; COMMIT;"
                )
            migrations = discover(root)
            self.assertEqual(select_migrations(migrations), migrations)

    def test_rejects_version_gap(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "0001_first.sql").write_text("BEGIN; SELECT 1; COMMIT;")
            (root / "0003_third.sql").write_text("BEGIN; SELECT 3; COMMIT;")
            with self.assertRaisesRegex(ValueError, "contiguous"):
                discover(root)

    def test_rejects_unrecognised_filename(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "first.sql").write_text("BEGIN; SELECT 1; COMMIT;")
            with self.assertRaisesRegex(ValueError, "Invalid migration filename"):
                discover(root)


    def test_schema_fingerprint_excludes_only_bp02_owned_runtime_objects(self):
        class Cursor:
            def __init__(self, statements):
                self.statements = statements
            def __enter__(self):
                return self
            def __exit__(self, *args):
                return False
            def execute(self, sql):
                self.statements.append(sql)
            def fetchall(self):
                return []

        class Connection:
            def __init__(self):
                self.statements = []
            def cursor(self):
                return Cursor(self.statements)

        conn = Connection()
        schema_fingerprint(conn)
        joined = "\\n".join(conn.statements)
        self.assertIn("c.relname='bp02_identity_map'", joined)
        self.assertIn("p.proname='resolve_bp02_location'", joined)
        self.assertNotIn("p.proargtypes='25'::oidvector", joined)
        self.assertNotIn("pg_get_function_identity_arguments(p.oid)='p_location_ref text'", joined)
        self.assertIn("schemaname='sw_runtime' AND tablename='bp02_identity_map'", joined)
        self.assertNotIn("n.nspname <> 'sw_runtime'", joined)
        self.assertIn("n.nspname='sw_runtime'", joined)
        for routine in (
            "sync_geography_name", "sync_person_name",
            "validate_person_routine_location", "validate_person_movement_locations",
            "validate_person_name_completeness", "sync_recruit_person_name",
        ):
            self.assertIn(f"p.proname IN", joined)
            self.assertIn(routine, joined)
        for trigger in (
            "person_name_completeness_guard", "person_name_registry_sync",
            "person_routine_bp02_location_guard", "person_movement_bp02_location_guard",
            "recruit_person_name_registry_sync",
        ):
            self.assertIn(trigger, joined)

    def test_unwraps_outer_transaction_only(self):
        source = "-- header\nBEGIN;\nSELECT 1;\nCOMMIT;\n"
        self.assertEqual(unwrap_transaction(source), "\nSELECT 1;\n")

    def test_rejects_missing_transaction_wrapper(self):
        with self.assertRaisesRegex(ValueError, "outer BEGIN"):
            unwrap_transaction("SELECT 1;")

    def test_rejects_nested_transaction_control(self):
        source = "BEGIN;\nSELECT 1;\nCOMMIT;\n"
        # An inner boundary must not be mistaken for the outer wrapper.
        source = "BEGIN;\nSELECT 1;\nBEGIN;\nSELECT 2;\nCOMMIT;\nCOMMIT;\n"
        with self.assertRaisesRegex(ValueError, "Nested"):
            unwrap_transaction(source)


if __name__ == "__main__":
    unittest.main()
