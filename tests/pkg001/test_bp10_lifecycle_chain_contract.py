"""Focused source contracts for the BP10 patrol lifecycle chain."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
PROPOSALS = ROOT / "db" / "proposals"
WORKFLOW = ROOT / ".github" / "workflows" / "pkg001-disposable-postgres.yml"
FAST = ROOT / ".github" / "workflows" / "saltwater-fast-feedback.yml"


class BP10LifecycleChainContractTests(unittest.TestCase):
    def test_terminal_outcomes_are_authorised_idempotent_and_deployment_scoped(self):
        sql = (PROPOSALS / "0175_bp10_field_activity_terminal_outcomes.sql").read_text()
        self.assertIn("terminate_field_activity", sql)
        self.assertIn("BP10:FIELD:TERMINATE:", sql)
        self.assertIn("v_runtime.state<>2 OR NOT v_runtime.player_present", sql)
        self.assertIn("v_deployment.status<>'active'", sql)
        self.assertIn("FIELD_ACTIVITY_CANCELLED", sql)
        self.assertIn("FIELD_ACTIVITY_UNABLE", sql)

    def test_handover_offer_reuses_one_canonical_accepted_transfer(self):
        sql = (PROPOSALS / "0176_bp10_field_activity_handover.sql").read_text()
        self.assertIn("CREATE TABLE sw_police.field_activity_handover_offer", sql)
        self.assertIn("CREATE TABLE sw_police.field_activity_handover_offer_event", sql)
        self.assertNotIn("CREATE TABLE sw_police.field_activity_handover (", sql)
        self.assertIn("sw_police.accept_field_activity_handover(", sql)
        self.assertIn("only the designated recipient may accept/decline", sql)
        self.assertIn("BP10:HANDOVER:OFFER:", sql)
        self.assertIn("BP10:HANDOVER:RESOLVE:", sql)
        self.assertIn("v_handover.resolved_tick=p_effective_tick", sql)

    def test_pause_preserves_phase_and_keeps_one_open_activity_per_deployment(self):
        sql = (PROPOSALS / "0177_bp10_field_activity_pause_resume.sql").read_text()
        self.assertIn("DROP INDEX IF EXISTS sw_police.field_activity_one_open_per_deployment", sql)
        self.assertIn("WHERE status IN ('en_route','on_scene','paused')", sql)
        self.assertIn("CREATE FUNCTION sw_police.current_field_activities", sql)
        self.assertIn("pause.paused_tick", sql)
        self.assertIn("WHERE fa.status IN ('en_route','on_scene','paused')", sql)
        self.assertIn("v_pause.prior_status", sql)
        self.assertIn("v_existing.paused_tick<>p_effective_tick", sql)
        self.assertIn("v_pause.resumed_tick=p_effective_tick", sql)

    def test_coverage_plans_are_versioned_replaceable_and_cancellable(self):
        schema = (PROPOSALS / "0178_bp10_patrol_beats_and_coverage_plans.sql").read_text()
        lifecycle = (PROPOSALS / "0190_bp10_patrol_coverage_lifecycle_readers.sql").read_text()
        self.assertIn("CREATE TABLE sw_police.patrol_beat", schema)
        self.assertIn("CREATE TABLE sw_police.patrol_coverage_plan", schema)
        self.assertIn("ADD COLUMN request_fingerprint text", lifecycle)
        self.assertIn("ALTER COLUMN request_fingerprint SET NOT NULL", lifecycle)
        self.assertIn("UNIQUE INDEX patrol_coverage_plan_deployment_version_uq", lifecycle)
        self.assertIn("PATROL_COVERAGE_PLAN_SUPERSEDED", lifecycle)
        self.assertIn("CREATE FUNCTION sw_police.cancel_patrol_coverage_plan", lifecycle)
        self.assertIn("CREATE FUNCTION sw_police.supersede_patrol_coverage_plan", lifecycle)
        self.assertIn("CREATE FUNCTION sw_police.retire_patrol_beat", lifecycle)
        self.assertIn("CREATE FUNCTION sw_police.current_patrol_beats", lifecycle)
        self.assertIn("CREATE FUNCTION sw_police.current_patrol_coverage_plans", lifecycle)
        self.assertIn("CREATE FUNCTION sw_police.patrol_coverage_plan_targets", lifecycle)
        self.assertIn("checkpoint references must be an array", lifecycle)

    def test_contacts_traffic_and_checkpoints_preserve_distinct_observed_facts(self):
        sql = (PROPOSALS / "0191_bp10_contacts_traffic_checkpoints.sql").read_text()
        self.assertIn("field_activity_contact", sql)
        self.assertIn("identity_status", sql)
        self.assertIn("detention_authority_ref", sql)
        self.assertIn("field_activity_traffic_event", sql)
        self.assertIn("observed_registration", sql)
        self.assertIn("registration_check_ref", sql)
        self.assertIn("collision_referred", sql)
        self.assertIn("patrol_checkpoint_event", sql)
        self.assertIn("matching recorded movement checkpoint", sql)
        self.assertIn("sw_runtime.resolve_bp02_location", sql)
        self.assertIn("reject_bp10_contact_history_mutation", sql)
        self.assertIn("field_activity_open_contact_terminal_guard", sql)
        self.assertIn("field_activity_assistance_request", sql)
        self.assertIn("request_field_activity_assistance", sql)
        self.assertIn("FIELD_ACTIVITY_ASSISTANCE_REQUESTED", sql)
        self.assertIn("p_request_kind='distress' AND p_urgency<>'emergency'", sql)
        self.assertIn("traffic contact must be closed through its traffic-event writer", sql)

    def test_director_handover_routes_through_the_recipient_offer_and_accept_workflow(self):
        sql = (PROPOSALS / "0152_bp10_director_handover.sql").read_text()
        self.assertIn("sw_police.offer_field_activity_handover(", sql)
        self.assertIn("sw_police.resolve_field_activity_handover(", sql)
        self.assertIn("resolved.field_activity_status", sql)
        self.assertIn("p_field_activity_id,", sql)
        self.assertIn("resolved.field_activity_status", sql)

    def test_mobile_patrol_consumes_bp09_readiness_without_imposing_vehicle_on_foot_patrol(self):
        sql = (PROPOSALS / "0186_bp10_mobile_patrol_vehicle_readiness.sql").read_text()
        self.assertIn("NEW.activity_type<>'mobile_patrol'", sql)
        self.assertIn("v.resource_readiness='resource_eligible'", sql)
        self.assertIn("field_activity_mobile_patrol_vehicle_start", sql)
        self.assertIn("field_activity_mobile_patrol_vehicle_arrival", sql)

    def test_disposable_workflow_applies_and_accepts_bp10_chain_once(self):
        workflow = WORKFLOW.read_text()
        for filename in (
            "0175_bp10_field_activity_terminal_outcomes.sql",
            "0176_bp10_field_activity_handover.sql",
            "0177_bp10_field_activity_pause_resume.sql",
            "0178_bp10_patrol_beats_and_coverage_plans.sql",
            "0190_bp10_patrol_coverage_lifecycle_readers.sql",
            "0191_bp10_contacts_traffic_checkpoints.sql",
            "bp10_patrol_lifecycle_acceptance.sql",
        ):
            expected = f"psql -v ON_ERROR_STOP=1 -f db/proposals/{filename}" if filename.startswith(("017","019")) else f"psql -v ON_ERROR_STOP=1 -f tests/pkg001/{filename}"
            self.assertEqual(workflow.count(expected), 1, filename)
        # Canonical accepted handover and BP12 timeline are migrations 0096/0097.
        # Their similarly named proposals are historical duplicates and must not be applied.
        self.assertEqual(
            workflow.count("psql -v ON_ERROR_STOP=1 -f db/proposals/0143_bp10_accepted_field_activity_handover.sql"),
            0,
        )
        self.assertEqual(
            workflow.count("psql -v ON_ERROR_STOP=1 -f db/proposals/0144_bp12_bp10_handover_timeline_projection.sql"),
            0,
        )
        self.assertEqual(
            workflow.count("psql -v ON_ERROR_STOP=1 -f tests/pkg001/bp10_accepted_field_activity_handover_acceptance.sql"),
            1,
        )
        self.assertEqual(
            workflow.count("psql -v ON_ERROR_STOP=1 -f db/migrations/0096_bp10_accepted_field_activity_handover.sql"),
            1,
        )
        self.assertEqual(
            workflow.count("psql -v ON_ERROR_STOP=1 -f db/migrations/0097_bp12_bp10_handover_timeline_projection.sql"),
            1,
        )
        self.assertLess(
            workflow.index("psql -v ON_ERROR_STOP=1 -f db/migrations/0096_bp10_accepted_field_activity_handover.sql"),
            workflow.index("psql -v ON_ERROR_STOP=1 -f tests/pkg001/bp10_accepted_field_activity_handover_acceptance.sql"),
        )
        apply = workflow[workflow.index("# BP10 terminal, two-sided handover"):]
        self.assertLess(
            apply.index("0178_bp10_patrol_beats_and_coverage_plans.sql"),
            apply.index("0190_bp10_patrol_coverage_lifecycle_readers.sql"),
        )
        self.assertLess(
            apply.index("0190_bp10_patrol_coverage_lifecycle_readers.sql"),
            apply.index("0191_bp10_contacts_traffic_checkpoints.sql"),
        )
        self.assertLess(
            apply.index("0191_bp10_contacts_traffic_checkpoints.sql"),
            apply.index("0152_bp10_director_handover.sql"),
        )

    def test_final_disposable_workflow_runs_consolidated_bp10_acceptance_after_all_migrations(self):
        workflow = WORKFLOW.read_text()
        gate = "psql -v ON_ERROR_STOP=1 -f tests/pkg001/bp10_consolidated_acceptance.sql"
        self.assertEqual(workflow.count(gate), 1)
        self.assertGreater(
            workflow.index(gate),
            workflow.index("psql -v ON_ERROR_STOP=1 -f db/proposals/0194_bp10_field_reports_and_review.sql"),
        )
        handoff_apply = "psql -v ON_ERROR_STOP=1 -f db/proposals/0195_bp10_external_handoff_outbox.sql"
        handoff_test = "psql -v ON_ERROR_STOP=1 -f tests/pkg001/bp10_external_handoff_acceptance.sql"
        self.assertEqual(workflow.count(handoff_apply), 1)
        self.assertEqual(workflow.count(handoff_test), 1)
        self.assertLess(workflow.index(handoff_apply), workflow.index(handoff_test))
        self.assertIn(chr(92) + "ir bp10_external_handoff_acceptance.sql",
                      (ROOT / "tests/pkg001/bp10_consolidated_acceptance.sql").read_text())
        self.assertEqual(
            workflow.count("psql -v ON_ERROR_STOP=1 -f tests/pkg001/bp12_bp10_handover_timeline_acceptance.sql"),
            1,
        )
        stateful = "psql -v ON_ERROR_STOP=1 -f tests/pkg001/bp10_field_activity_acceptance.sql"
        bp07_setup = "psql -v ON_ERROR_STOP=1 -f tests/pkg001/bp07_npc_post_concurrency_setup.sql"
        self.assertEqual(workflow.count(stateful), 1)
        self.assertLess(workflow.index(stateful), workflow.index(bp07_setup))
        consolidated = (ROOT / "tests/pkg001/bp10_consolidated_acceptance.sql").read_text()
        self.assertNotIn(chr(92) + "ir bp10_field_activity_acceptance.sql", consolidated)

    def test_fast_feedback_includes_bp10_service_and_console_regressions(self):
        workflow = FAST.read_text()
        self.assertIn("patrol-operations", workflow)
        self.assertIn("test_bp10_lifecycle_chain_contract", workflow)
        self.assertIn("test_bp10_field_activity_read", workflow)
        self.assertIn("test_bp11_dispatcher_console", workflow)


if __name__ == "__main__":
    unittest.main()
