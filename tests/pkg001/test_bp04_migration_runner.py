import tempfile
import unittest
from pathlib import Path

from scripts import migrate_bp04


class BP04MigrationRunnerTests(unittest.TestCase):
    def test_discover_requires_contiguous_versions(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "0001_first.sql").write_text("-- first\nBEGIN; SELECT 1; COMMIT;")
            (root / "0002_second.sql").write_text("-- second\nBEGIN; SELECT 2; COMMIT;")
            self.assertEqual([1, 2], [m.version for m in migrate_bp04.discover(root)])
            (root / "0003_gap.sql").write_text("-- third\nBEGIN; SELECT 3; COMMIT;")
            (root / "0005_gap.sql").write_text("-- fifth\nBEGIN; SELECT 5; COMMIT;")
            with self.assertRaises(ValueError):
                migrate_bp04.discover(root)

    def test_unwrap_transaction(self):
        sql = "-- header\nBEGIN;\nSELECT 1;\nCOMMIT;\n"
        self.assertEqual("\nSELECT 1;\n", migrate_bp04.unwrap_transaction(sql))

    def test_unwrap_rejects_missing_outer_transaction(self):
        with self.assertRaises(ValueError):
            migrate_bp04.unwrap_transaction("SELECT 1;")

    def test_select_migrations_requires_exact_bound(self):
        migrations = [
            migrate_bp04.Migration(1, "first", Path("0001_first.sql"), "a" * 64),
            migrate_bp04.Migration(2, "second", Path("0002_second.sql"), "b" * 64),
        ]
        self.assertEqual([1], [m.version for m in migrate_bp04.select_migrations(migrations, 1)])
        with self.assertRaises(ValueError):
            migrate_bp04.select_migrations(migrations, 3)


if __name__ == "__main__":
    unittest.main()
