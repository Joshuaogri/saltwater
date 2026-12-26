from pathlib import Path
import ast
import unittest

ROOT = Path(__file__).resolve().parents[2]
BP35 = ROOT / "db" / "domain-migrations" / "bp35"

class BP35MigrationContractTests(unittest.TestCase):
    def test_owner_chain_is_contiguous(self):
        files = sorted(BP35.glob("[0-9][0-9][0-9][0-9]_*.sql"))
        self.assertEqual(len(files), 9)
        self.assertEqual([int(p.name[:4]) for p in files], [1, 2, 3, 4, 5, 6, 7, 8, 9])

    def test_bp35_owns_event_work_and_grants_bp10_submit_only(self):
        sql = (BP35 / "0004_bp35_durable_event_work.sql").read_text(encoding="utf-8")
        for token in (
            "CREATE TABLE sw_runtime.event_work",
            "CREATE TABLE sw_runtime.event_work_prerequisite",
            "CREATE TABLE sw_runtime.event_work_attempt",
            "FUNCTION sw_runtime.submit_event_work",
            "FUNCTION sw_runtime.add_event_prerequisite",
            "FUNCTION sw_runtime.claim_due_event_work",
            "FUNCTION sw_runtime.finish_event_work",
            "TO sw_police_owner",
        ):
            self.assertIn(token, sql)
        self.assertNotIn("GRANT EXECUTE ON FUNCTION sw_runtime.claim_due_event_work() TO sw_police_owner", sql)
        self.assertNotIn("GRANT EXECUTE ON FUNCTION sw_runtime.finish_event_work", sql)
        self.assertNotIn("CREATE TABLE sw_runtime.state", sql)
        self.assertNotIn("CREATE TABLE sw_core.simulation_event", sql)

    def test_runner_switches_to_runtime_owner_for_bp35_01(self):
        runner = (ROOT / "scripts" / "migrate_bp35.py").read_text(encoding="utf-8")
        self.assertIn('SET ROLE sw_runtime_owner', runner)
        self.assertIn('0004_bp35_durable_event_work.sql', runner)
        self.assertIn('GRANT USAGE ON SCHEMA sw_core TO sw_runtime_owner', runner)
        self.assertIn('GRANT SELECT, REFERENCES ON TABLE sw_core.simulation_event TO sw_runtime_owner', runner)
        self.assertIn('SET LOCAL ROLE sw_runtime_owner', runner)
        ast.parse(runner)

    def test_bp15_case_owner_event_is_registered_by_bp35(self):
        sql = (BP35 / "0005_bp35_bp15_case_owner_assigned_event.sql").read_text(encoding="utf-8")
        self.assertIn("'CASE_OWNER_ASSIGNED'", sql)
        self.assertIn("BP15 case-owner event type conflicts", sql)

    def test_bp11_corrected_route_ack_event_is_registered(self):
        sql = (BP35 / '0009_bp35_dispatch_route_update_acknowledged.sql').read_text(encoding='utf-8')
        self.assertIn('DISPATCH_ROUTE_UPDATE_ACKNOWLEDGED', sql)
        self.assertIn('SET LOCAL ROLE sw_core_owner', sql)

    def test_bp08_deployment_resource_event_is_registered(self):
        sql = (BP35 / '0008_bp35_deployment_resource_event_type.sql').read_text(encoding='utf-8')
        self.assertIn('UNIT_DEPLOYMENT_RESOURCE_ASSIGNED', sql)
        self.assertIn('SET LOCAL ROLE sw_core_owner', sql)

    def test_submit_event_work_is_guarded_definer_for_game_commands(self):
        sql = (BP35 / "0006_bp35_submit_event_work_definer_access.sql").read_text(encoding="utf-8")
        self.assertIn(") SECURITY DEFINER;", sql)
        self.assertIn("SET search_path = pg_catalog, sw_runtime, sw_core", sql)
        self.assertIn("TO sw_police_owner, sw_game_command", sql)
        self.assertIn("FROM PUBLIC", sql)
        runner = (ROOT / "scripts" / "migrate_bp35.py").read_text(encoding="utf-8")
        self.assertIn('0006_bp35_submit_event_work_definer_access.sql', runner)
        self.assertIn('SET ROLE sw_runtime_owner', runner)

    def test_event_log_supports_canonical_text_subject_references(self):
        sql = (BP35 / "0007_bp35_text_subject_reference.sql").read_text(encoding="utf-8")
        self.assertIn("ADD COLUMN subject_ref text", sql)
        self.assertIn("length(btrim(subject_ref)) BETWEEN 1 AND 200", sql)

if __name__ == "__main__":
    unittest.main()
