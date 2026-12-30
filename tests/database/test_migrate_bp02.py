import unittest
from unittest.mock import patch

from scripts.migrate_bp02 import verify_bp02


class _Result:
    def __init__(self, one=None, many=None):
        self._one = one
        self._many = many

    def fetchone(self):
        return self._one

    def fetchall(self):
        return self._many


class _ReadOnlyConnection:
    def __init__(self, rows, ledger_exists=True):
        self.rows = rows
        self.ledger_exists = ledger_exists
        self.statements = []

    def execute(self, sql):
        self.statements.append(sql.strip())
        if sql.strip().upper() in {"SET ROLE SW_GEO_OWNER", "RESET ROLE"}:
            return _Result()
        if "resolve_bp02_location_record" in sql:
            return _Result(one=(True, True, True, True, False, "jsonb"))
        if "resolve_bp02_location(text)" in sql:
            return _Result(one=(True, True, True, False))
        if "current_database()" in sql:
            return _Result(one=("saltwater_test",))
        if "FROM sw_runtime.state" in sql:
            return _Result(one=(2, True, False, 68))
        if "pg_get_userbyid(nspowner)" in sql:
            return _Result(one=("sw_geo_owner",))
        if "to_regclass('sw_geo.bp02_schema_migration')" in sql:
            return _Result(one=(self.ledger_exists,))
        if "FROM sw_geo.bp02_schema_migration" in sql:
            return _Result(many=self.rows)
        raise AssertionError(f"Unexpected query in read-only verifier: {sql}")


PLAN = [
    {"version": 1, "migration_name": "0001_source_archive", "checksum_sha256": "a" * 64},
    {"version": 2, "migration_name": "0002_operational_geography", "checksum_sha256": "b" * 64},
    {"version": 3, "migration_name": "0003_bp02_sw_uns_geography_verifier", "checksum_sha256": "c" * 64},
    {"version": 4, "migration_name": "0004_bp02_spatial_location_resolver", "checksum_sha256": "d" * 64},
    {"version": 5, "migration_name": "0005_bp02_canonical_location_record_resolver", "checksum_sha256": "e" * 64},
]


class BP02ReadOnlyLedgerVerificationTests(unittest.TestCase):
    def test_exact_ledger_verifies_without_writes(self):
        conn = _ReadOnlyConnection([
            (1, PLAN[0]["migration_name"], PLAN[0]["checksum_sha256"]),
            (2, PLAN[1]["migration_name"], PLAN[1]["checksum_sha256"]),
        ])
        with patch("scripts.migrate_bp02.migration_plan", return_value=PLAN):
            result = verify_bp02(conn, "saltwater_test")
        self.assertEqual(result["status"], "verified")
        self.assertEqual(result["current_version"], 2)
        self.assertEqual(result["pending_migrations"], [row["migration_name"] for row in PLAN[2:]])
        self.assertTrue(all(sql.upper().startswith(("SELECT", "SET ROLE", "RESET ROLE")) for sql in conn.statements))

    def test_pending_source_migration_is_reported_without_apply(self):
        conn = _ReadOnlyConnection([
            (1, PLAN[0]["migration_name"], PLAN[0]["checksum_sha256"]),
        ])
        with patch("scripts.migrate_bp02.migration_plan", return_value=PLAN):
            result = verify_bp02(conn, "saltwater_test")
        self.assertEqual(result["pending_migrations"], [row["migration_name"] for row in PLAN[1:]])
        self.assertTrue(all(sql.upper().startswith(("SELECT", "SET ROLE", "RESET ROLE")) for sql in conn.statements))

    def test_checksum_mismatch_fails_closed(self):
        conn = _ReadOnlyConnection([
            (1, PLAN[0]["migration_name"], "f" * 64),
        ])
        with patch("scripts.migrate_bp02.migration_plan", return_value=PLAN):
            with self.assertRaisesRegex(RuntimeError, "ledger mismatch"):
                verify_bp02(conn, "saltwater_test")

    def test_unknown_future_version_fails_closed(self):
        conn = _ReadOnlyConnection([
            (1, PLAN[0]["migration_name"], PLAN[0]["checksum_sha256"]),
            (2, PLAN[1]["migration_name"], PLAN[1]["checksum_sha256"]),
            (3, "unknown", "c" * 64),
        ])
        with patch("scripts.migrate_bp02.migration_plan", return_value=PLAN):
            with self.assertRaisesRegex(RuntimeError, "ledger mismatch"):
                verify_bp02(conn, "saltwater_test")

    def test_missing_independent_ledger_fails_closed(self):
        conn = _ReadOnlyConnection([], ledger_exists=False)
        with patch("scripts.migrate_bp02.migration_plan", return_value=PLAN):
            with self.assertRaisesRegex(RuntimeError, "ledger is absent"):
                verify_bp02(conn, "saltwater_test")

    def test_spatial_and_canonical_record_resolvers_are_verified_at_their_versions(self):
        conn = _ReadOnlyConnection([
            (1, PLAN[0]["migration_name"], PLAN[0]["checksum_sha256"]),
            (2, PLAN[1]["migration_name"], PLAN[1]["checksum_sha256"]),
            (3, PLAN[2]["migration_name"], PLAN[2]["checksum_sha256"]),
            (4, PLAN[3]["migration_name"], PLAN[3]["checksum_sha256"]),
            (5, PLAN[4]["migration_name"], PLAN[4]["checksum_sha256"]),
        ])
        with patch("scripts.migrate_bp02.migration_plan", return_value=PLAN):
            result = verify_bp02(conn, "saltwater_test")
        self.assertTrue(result["spatial_location_resolver_ready"])
        self.assertTrue(result["canonical_location_record_resolver_ready"])
        self.assertTrue(all(sql.upper().startswith(("SELECT", "SET ROLE", "RESET ROLE")) for sql in conn.statements))


    def test_known_runtime_legacy_checksums_require_explicit_runtime_flag(self):
        from scripts.migrate_bp02 import RUNTIME_LEGACY_CHECKSUMS
        rows = [
            (version, migration_name, checksum)
            for version, (migration_name, checksum) in sorted(RUNTIME_LEGACY_CHECKSUMS.items())
        ]
        conn = _ReadOnlyConnection(rows)
        with patch("scripts.migrate_bp02.migration_plan", return_value=PLAN):
            with self.assertRaisesRegex(RuntimeError, "ledger mismatch"):
                verify_bp02(conn, "saltwater_test")
        conn = _ReadOnlyConnection(rows)
        with patch("scripts.migrate_bp02.migration_plan", return_value=PLAN):
            result = verify_bp02(conn, "saltwater_test", allow_game_runtime_lineage=True)
        self.assertEqual(result["current_version"], 2)
        self.assertEqual(result["status"], "verified")

    def test_wrong_database_fails_closed(self):
        conn = _ReadOnlyConnection([])
        with patch("scripts.migrate_bp02.migration_plan", return_value=PLAN):
            with self.assertRaisesRegex(ValueError, "Database mismatch"):
                verify_bp02(conn, "another_database")


if __name__ == "__main__":
    unittest.main()
