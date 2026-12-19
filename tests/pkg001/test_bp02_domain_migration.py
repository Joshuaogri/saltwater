"""Current BP02 migration-source retirement contract after the fresh-schema reset."""
import unittest
from scripts.migrate_bp02 import MIGRATION, MIGRATIONS, migration_checksum, migration_plan

class BP02RetiredDomainMigrationTests(unittest.TestCase):
    def test_legacy_domain_migration_stream_is_absent_and_runner_fails_closed(self):
        self.assertEqual(MIGRATIONS, [])
        self.assertIsNone(MIGRATION)
        with self.assertRaisesRegex(RuntimeError, "No BP02 domain migrations"):
            migration_plan()
        with self.assertRaisesRegex(RuntimeError, "No BP02 domain migrations"):
            migration_checksum()

if __name__ == "__main__":
    unittest.main()
