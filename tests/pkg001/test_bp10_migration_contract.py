from pathlib import Path
import ast
import unittest
import re

ROOT = Path(__file__).resolve().parents[2]
BP10 = ROOT / "db" / "domain-migrations" / "bp10"

class BP10MigrationContractTests(unittest.TestCase):
    def test_owner_chain_is_contiguous_and_complete(self):
        files = sorted(BP10.glob("[0-9][0-9][0-9][0-9]_*.sql"))
        self.assertEqual(len(files), 29)
        self.assertEqual([int(p.name[:4]) for p in files], list(range(1, 30)))

    def test_chain_contains_runtime_owned_interfaces(self):
        sql = "\n".join(p.read_text(encoding="utf-8") for p in sorted(BP10.glob("*.sql")))
        for name in (
            "start_field_activity", "record_field_activity_arrival",
            "record_field_activity_attendance", "record_field_activity_movement",
            "record_field_activity_observation", "create_patrol_coverage_plan",
            "patrol_coverage_evidence", "resolve_patrol_access_node",
            "submit_field_activity_report", "request_field_activity_external_handoff",
            "record_dispatch_route_assessment", "record_dispatch_route_correction", "acknowledge_dispatch_route_update",
            "authorise_bp02_gameworld_access_points", "resolve_bp10_distance_exceptions",
        ):
            self.assertIn("FUNCTION sw_police." + name, sql)

    def test_cross_owner_contracts_and_unwired_proposals_stay_out(self):
        sql = "\n".join(p.read_text(encoding="utf-8") for p in sorted(BP10.glob("*.sql")))
        self.assertNotIn("CREATE VIEW sw_incident.operational_timeline", sql)
        self.assertNotIn("CREATE TABLE sw_police.patrol_access_node_review", sql)
        self.assertIn("sw_runtime.submit_event_work", sql)
        self.assertNotRegex(sql, r"(?is)\b(?:FROM|JOIN)\s+sw_auth\.(?:session|principal)\b")
        self.assertNotIn("sw_police.record_bp10_event", sql)
        runner = (ROOT / "scripts" / "migrate_bp10.py").read_text(encoding="utf-8")
        self.assertNotIn('"sw_hr.actual_attendance_reference"', runner)
        for path in (
            "db/domain-migrations/bp02/0007_bp02_bp10_consumer_reference_grants.sql",
            "db/domain-migrations/bp30/0006_bp30_bp10_governance_reader_grant.sql",
            "db/domain-migrations/bp42/0010_bp42_bp10_player_session_reference_grant.sql",
            "db/domain-migrations/bp08/0016_bp08_assignment_attendance_reconciliation.sql",
        ):
            self.assertTrue((ROOT / path).exists(), path)
        self.assertFalse((ROOT / "db" / "proposals").exists())

    def test_migrations_do_not_seed_operational_records(self):
        sql = "\n".join(p.read_text(encoding="utf-8") for p in sorted(BP10.glob("*.sql")))
        # Runtime function bodies legitimately INSERT their own operational
        # records when the game runs. Strip those deferred bodies and reject
        # only migration-time data seeding in top-level SQL/DO blocks.
        migration_time_sql = re.sub(
            r"(?is)CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\b.*?\bAS\s+(\$[A-Za-z_][A-Za-z0-9_]*\$|\$\$).*?\1\s*;",
            "",
            sql,
        )
        for table in (
            "field_activity", "patrol_beat", "patrol_coverage_plan",
            "patrol_access_node_connector", "bp10_release_gameworld_approval",
            "bp10_access_point_mapping_review", "bp10_access_point_mapping_resolution", "dispatch_route_assessment", "dispatch_route_update_queue", "dispatch_route_update_acknowledgement",
        ):
            self.assertNotRegex(migration_time_sql, rf"(?is)INSERT\s+INTO\s+sw_police\.{table}\s*\(")

    def test_runner_is_guarded_and_read_only_by_default(self):
        runner = (ROOT / "scripts" / "migrate_bp10.py").read_text(encoding="utf-8")
        self.assertIn("verify_provider_target", runner)
        self.assertIn("--allow-production", runner)
        self.assertIn("--expected-database-bytes", runner)
        self.assertIn("--max-growth-bytes", runner)
        self.assertIn("SET LOCAL ROLE sw_police_owner", runner)
        ast.parse(runner)

if __name__ == "__main__":
    unittest.main()
