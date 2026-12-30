"""Regression tests for the restored BP02-owned migration stream."""
import unittest
from scripts.migrate_bp02 import MIGRATION, MIGRATIONS, migration_checksum, migration_plan

class BP02DomainMigrationTests(unittest.TestCase):
    def test_bp02_migration_stream_is_contiguous_and_independent(self):
        self.assertEqual(len(MIGRATIONS), 11)
        self.assertEqual([p.name for p in MIGRATIONS], [
            "0001_source_archive.sql",
            "0002_operational_geography.sql",
            "0003_bp02_sw_uns_geography_verifier.sql",
            "0004_bp02_spatial_location_resolver.sql",
            "0005_bp02_canonical_location_record_resolver.sql",
            "0006_bp02_player_graph_reader_grants.sql",
            "0007_bp02_bp10_consumer_reference_grants.sql",
            "0008_bp02_bp10_corrected_destination_address_reader.sql",
            "0009_bp02_restore_police_location_record_resolver_grant.sql",
            "0010_bp02_z_bp03_location_resolver_grant.sql",
            "0011_bp02_address_parcel_spatial_identity_compatibility.sql",
        ])
        self.assertEqual(MIGRATION, MIGRATIONS[0])
        plan = migration_plan()
        self.assertEqual([row["version"] for row in plan], list(range(1, 12)))
        self.assertEqual([row["migration_name"] for row in plan], [
            "0001_source_archive", "0002_operational_geography",
            "0003_bp02_sw_uns_geography_verifier",
            "0004_bp02_spatial_location_resolver",
            "0005_bp02_canonical_location_record_resolver",
            "0006_bp02_player_graph_reader_grants",
            "bp02_bp10_consumer_reference_grants",
            "bp02_bp10_corrected_destination_address_reader",
            "bp02_restore_police_location_record_resolver_grant",
            "bp02_z_bp03_location_resolver_grant",
            "bp02_address_parcel_spatial_identity_compatibility",
        ])
        self.assertTrue(all(len(row["checksum_sha256"]) == 64 for row in plan))
        self.assertEqual(migration_checksum(), plan[0]["checksum_sha256"])
        self.assertTrue(all(row["path"].is_file() for row in plan))

if __name__ == "__main__":
    unittest.main()
