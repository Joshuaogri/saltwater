"""Source-level safeguards for the BP09 resource lifecycle migration chain."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
PROPOSALS = ROOT / "db" / "proposals"
WORKFLOW = ROOT / ".github" / "workflows" / "pkg001-disposable-postgres.yml"


class BP09LifecycleChainContractTests(unittest.TestCase):
    def test_asset_receipt_reuses_canonical_append_only_guard(self):
        sql = (PROPOSALS / "0170_bp09_staged_asset_receipt_acceptance.sql").read_text()
        base = (PROPOSALS / "0027_bp09_police_resource_readiness.sql").read_text()
        self.assertIn("CREATE FUNCTION sw_police.reject_resource_history_mutation()", base)
        self.assertNotIn("CREATE FUNCTION sw_police.reject_resource_history_mutation()", sql)
        self.assertGreaterEqual(sql.count("sw_police.reject_resource_history_mutation()"), 2)

    def test_receipt_inspection_uses_the_same_canonical_guard(self):
        sql = (PROPOSALS / "0171_bp09_receipt_inspection_evidence_gate.sql").read_text()
        self.assertIn("sw_police.reject_resource_history_mutation()", sql)

    def test_vehicle_integrations_follow_their_dependency_schemas(self):
        workflow = WORKFLOW.read_text()
        order = [
            "db/proposals/0073_bp10_field_activity_lifecycle.sql",
            "db/proposals/0074_bp10_field_activity_read_model.sql",
            "db/proposals/0080_bp10_field_activity_review_read_model.sql",
            "db/proposals/0186_bp10_mobile_patrol_vehicle_readiness.sql",
            "db/proposals/0187_bp11_dispatch_time_vehicle_readiness.sql",
        ]
        apply_start = workflow.index("# BP09 complete resource-lifecycle proposal chain")
        apply_workflow = workflow[apply_start:]
        positions = [apply_workflow.index(item) for item in order]
        self.assertEqual(positions, sorted(positions))

    def test_complete_bp09_lifecycle_chain_is_applied_once(self):
        workflow = WORKFLOW.read_text()
        expected = [
            "0155_bp09_", "0156_bp09_", "0157_bp09_", "0158_bp09_",
            "0159_bp09_", "0160_bp09_", "0161_bp09_", "0162_bp09_",
            "0163_bp09_", "0164_bp09_", "0165_bp09_", "0166_bp09_",
            "0167_bp09_", "0168_bp09_", "0169_bp09_", "0170_bp09_",
            "0171_bp09_", "0172_bp09_", "0173_bp09_", "0174_bp09_",
            "0179_bp09_", "0180_bp09_", "0181_bp09_", "0182_bp09_",
            "0183_bp09_", "0184_bp09_",
        ]
        for prefix in expected:
            self.assertEqual(workflow.count(prefix), 1, prefix)

    def test_digital_entitlement_check_uses_trusted_current_tick(self):
        sql = (PROPOSALS / "0183_bp09_digital_entitlement_consumption_integration.sql").read_text()
        self.assertIn("p_at_tick=(SELECT s.world_tick FROM sw_runtime.state s", sql)
        self.assertIn("s.state=2 AND s.player_present", sql)

    def test_event_subject_reference_migration_precedes_bp09_writers(self):
        migration = (ROOT / "db" / "migrations" / "0098_bp38_simulation_event_subject_reference.sql").read_text()
        self.assertIn("ADD COLUMN subject_ref text", migration)
        workflow = WORKFLOW.read_text()
        self.assertLess(
            workflow.index("db/migrations/0098_bp38_simulation_event_subject_reference.sql"),
            workflow.index("# BP09 complete resource-lifecycle proposal chain"),
        )

    def test_resource_categories_are_governed_and_extensible(self):
        sql = (PROPOSALS / "0188_bp09_extensible_resource_category_catalogue.sql").read_text()
        self.assertIn("CREATE TABLE sw_police.resource_category", sql)
        self.assertIn("FOREIGN KEY(category_code) REFERENCES sw_police.resource_category", sql)
        self.assertIn("DROP CONSTRAINT resource_model_category_code_check", sql)
        self.assertIn("source_ref text NOT NULL,", sql)
        self.assertNotIn("source_ref text NOT NULL UNIQUE", sql)

    def test_category_catalogue_migration_is_in_disposable_chain(self):
        workflow = WORKFLOW.read_text()
        self.assertIn("db/proposals/0188_bp09_extensible_resource_category_catalogue.sql", workflow)
        apply_start = workflow.index("# BP09 complete resource-lifecycle proposal chain")
        apply_workflow = workflow[apply_start:]
        self.assertLess(
            apply_workflow.index("0184_bp09_stock_request_substitute_approval.sql"),
            apply_workflow.index("0188_bp09_extensible_resource_category_catalogue.sql"),
        )
        self.assertEqual(apply_workflow.count("0188_bp09_extensible_resource_category_catalogue.sql"), 1)


    def test_bp09_non_person_event_subjects_use_text_attributes_not_integer_subject_id(self):
        import re
        for path in sorted(PROPOSALS.glob("01[5-8][0-9]_bp09_*.sql")):
            sql = path.read_text()
            if "INSERT INTO sw_core.simulation_event" not in sql:
                continue
            values = re.findall(
                r"INSERT INTO sw_core\.simulation_event[\s\S]*?VALUES\s*\(\s*"
                r"[^,]+,\s*[^,]+,\s*[^,]+,\s*[^,]+,\s*([^,\s]+)",
                sql,
                re.IGNORECASE,
            )
            self.assertTrue(values, path.name)
            self.assertTrue(all(value.upper() == "NULL" for value in values), path.name)
            columns = re.findall(
                r"INSERT INTO sw_core\.simulation_event\s*\(([^)]*)\)",
                sql,
                re.IGNORECASE,
            )
            self.assertTrue(columns, path.name)
            self.assertTrue(all(cols.count("subject_ref") == 1 for cols in columns), path.name)
            subject_refs = re.findall(
                r"INSERT INTO sw_core\.simulation_event[\s\S]*?VALUES\s*\(\s*"
                r"[^,]+,\s*[^,]+,\s*[^,]+,\s*[^,]+,\s*NULL,\s*([^,\s]+)",
                sql,
                re.IGNORECASE,
            )
            self.assertEqual(len(subject_refs), len(columns), path.name)
            self.assertTrue(all(value.upper() != "NULL" for value in subject_refs), path.name)
            self.assertFalse(any(value.startswith(("p_source_ref", "v_source_ref")) for value in subject_refs), path.name)
            self.assertNotRegex(sql, r"\.subject_id\s*(?:<>|=)\s*[pv]_", path.name)

    def test_bp11_vehicle_inspection_fixture_uses_non_person_event_subject(self):
        sql = (ROOT / "tests" / "pkg001" / "bp11_deployment_vehicle_reservation_acceptance.sql").read_text()
        self.assertIn("'resource_asset',NULL", sql)
        self.assertIn("'asset_id',v_asset_id", sql)

    def test_bp11_vehicle_reservation_fixture_satisfies_bp09_readiness(self):
        sql = (ROOT / "tests" / "pkg001" / "bp11_deployment_vehicle_reservation_acceptance.sql").read_text()
        self.assertIn("INSERT INTO sw_police.vehicle_profile", sql)
        self.assertIn("'pre_use','passed'", sql)
        self.assertIn("next_due_tick", sql)

    def test_bp11_vehicle_gate_comment_is_valid_sql_and_path_is_watched(self):
        sql = (PROPOSALS / "0185_bp11_bp09_vehicle_dispatch_readiness_gate.sql").read_text()
        self.assertIn("vehicle''s condition", sql)
        self.assertNotIn("vehicle's condition", sql)
        workflow = WORKFLOW.read_text()
        self.assertIn("db/proposals/0185_bp11_bp09_vehicle_dispatch_readiness_gate.sql", workflow)


    def test_bp09_lifecycle_closure_controls_are_installed(self):
        sql = (PROPOSALS / "0189_bp09_work_order_cancellation_and_data_sanitisation.sql").read_text()
        self.assertIn("CREATE FUNCTION sw_police.cancel_resource_work_order", sql)
        self.assertIn("work_state NOT IN ('open','in_progress')", sql)
        self.assertIn("does not restore asset serviceability", sql)
        self.assertIn("CREATE FUNCTION sw_police.record_resource_data_sanitisation", sql)
        self.assertIn("CREATE TRIGGER resource_exception_data_disposal_gate", sql)
        self.assertIn("data-bearing asset disposal requires passed sanitisation", sql)

    def test_bp09_lifecycle_closure_proposal_is_in_disposable_chain(self):
        workflow = WORKFLOW.read_text()
        apply_start = workflow.index("# BP09 complete resource-lifecycle proposal chain")
        apply_workflow = workflow[apply_start:]
        self.assertLess(
            apply_workflow.index("0188_bp09_extensible_resource_category_catalogue.sql"),
            apply_workflow.index("0189_bp09_work_order_cancellation_and_data_sanitisation.sql"),
        )
        self.assertEqual(
            apply_workflow.count("0189_bp09_work_order_cancellation_and_data_sanitisation.sql"), 1
        )

    def test_resource_readiness_acceptance_runs_in_disposable_workflow(self):
        workflow = WORKFLOW.read_text()
        self.assertIn("tests/pkg001/resource_readiness_acceptance.sql", workflow)


if __name__ == "__main__":
    unittest.main()
