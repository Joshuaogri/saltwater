"""Static contracts for the BP09 fresh-schema owner package."""
from pathlib import Path
import unittest


class BP09FreshSchemaContractTests(unittest.TestCase):
    def test_numbered_migrations_start_at_one_and_runner_is_disposable_only(self):
        migration_dir = Path("db/domain-migrations/bp09")
        migrations = sorted(migration_dir.glob("[0-9][0-9][0-9][0-9]_*.sql"))
        self.assertEqual([path.name[:4] for path in migrations], ["0001", "0002", "0003", "0004", "0005", "0006", "0007", "0008", "0009", "0010", "0011", "0012", "0013"])
        runner = Path("scripts/migrate_bp09.py").read_text(encoding="utf-8")
        self.assertIn("--allow-disposable", runner)
        self.assertNotIn("--allow-production", runner)
        self.assertIn("DISPOSABLE_DATABASES", runner)
        self.assertIn("BP35 canonical event ledger", runner)
        self.assertIn("BP35 event schema and writer/reference grants", runner)
        self.assertIn("sw_core.simulation_event", runner)
        lifecycle = Path("db/domain-migrations/bp09/0002_bp09_authorized_resource_lifecycle_writers.sql").read_text(encoding="utf-8")
        self.assertIn("sw_auth.resource_writer_session_context", lifecycle)
        self.assertIn("sw_governance.decision_authorises", lifecycle)
        self.assertIn("sw_runtime.lock_committed_world_tick", lifecycle)
        self.assertIn("ON CONFLICT (idempotency_key)", lifecycle)
        self.assertIn("GRANT EXECUTE ON FUNCTION sw_police.bp09_register_category", lifecycle)
        self.assertIn("sw_police.bp09_register_asset(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text)", lifecycle)
        self.assertIn("sw_police.bp09_release_allocation(uuid,uuid,text,bigint,text,text,text,text)", lifecycle)
        custody = Path("db/domain-migrations/bp09/0003_bp09_controlled_asset_movement_and_custody.sql").read_text(encoding="utf-8")
        self.assertIn("sw_police.bp09_move_asset", custody)
        self.assertIn("sw_police.bp09_issue_asset", custody)
        self.assertIn("sw_police.bp09_return_asset", custody)
        self.assertIn("resource_asset_custody_event", custody)
        inspection = Path("db/domain-migrations/bp09/0004_bp09_inspection_and_defect_reporting.sql").read_text(encoding="utf-8")
        self.assertIn("sw_police.bp09_record_asset_inspection", inspection)
        self.assertIn("sw_police.bp09_report_asset_defect", inspection)
        self.assertIn("resource_asset_inspection_immutable", inspection)
        work_orders = Path("db/domain-migrations/bp09/0005_bp09_repair_work_orders_and_return_to_service.sql").read_text(encoding="utf-8")
        self.assertIn("sw_police.bp09_open_work_order", work_orders)
        self.assertIn("sw_police.bp09_complete_work_order", work_orders)
        self.assertIn("sw_police.bp09_accept_work_order", work_orders)
        self.assertIn("completed_pending_acceptance", work_orders)
        calibration = Path("db/domain-migrations/bp09/0006_bp09_calibration_controls.sql").read_text(encoding="utf-8")
        self.assertIn("resource_asset_calibration_status", calibration)
        self.assertIn("resource_work_order_calibration_acceptance_gate", calibration)
        self.assertIn("out_of_tolerance", calibration)
        vehicles = Path("db/domain-migrations/bp09/0007_bp09_vehicle_fleet_operations.sql").read_text(encoding="utf-8")
        self.assertIn("sw_police.bp09_register_vehicle_profile", vehicles)
        self.assertIn("sw_police.bp09_record_vehicle_operation", vehicles)
        self.assertIn("resource_vehicle_readiness", vehicles)
        self.assertIn("insurance_expiry_tick", vehicles)
        stock = Path("db/domain-migrations/bp09/0008_bp09_stock_and_consumables_control.sql").read_text(encoding="utf-8")
        self.assertIn("sw_police.bp09_register_stock_item", stock)
        self.assertIn("sw_police.bp09_record_stock_movement", stock)
        self.assertIn("first-expiring-first-out", stock)
        self.assertIn("balance<0", stock)
        recalls = Path("db/domain-migrations/bp09/0009_bp09_recall_and_stock_quarantine.sql").read_text(encoding="utf-8")
        self.assertIn("sw_police.bp09_open_recall", recalls)
        self.assertIn("sw_police.bp09_close_recall", recalls)
        self.assertIn("resource_asset_recall_status", recalls)
        self.assertIn("manually released", recalls)
        reservations = Path("db/domain-migrations/bp09/0010_bp09_asset_reservations.sql").read_text(encoding="utf-8")
        self.assertIn("sw_police.bp09_reserve_asset", reservations)
        self.assertIn("sw_police.bp09_complete_asset_reservation", reservations)
        self.assertIn("overlapping active reservation", reservations)
        loans = Path("db/domain-migrations/bp09/0011_bp09_external_asset_loans.sql").read_text(encoding="utf-8")
        self.assertIn("sw_police.bp09_issue_external_loan", loans)
        self.assertIn("sw_police.bp09_return_external_loan", loans)
        self.assertIn("post_incident", loans)
        facilities = Path("db/domain-migrations/bp09/0012_bp09_facility_use_and_readiness.sql").read_text(encoding="utf-8")
        self.assertIn("sw_police.bp09_register_facility", facilities)
        self.assertIn("sw_police.bp09_record_facility_operation", facilities)
        self.assertIn("resource_facility_readiness", facilities)
        exceptions = Path("db/domain-migrations/bp09/0013_bp09_asset_exception_and_disposition.sql").read_text(encoding="utf-8")
        self.assertIn("sw_police.bp09_record_resource_exception", exceptions)
        self.assertIn("RESOURCE_ASSET_WRITTEN_OFF", exceptions)
        self.assertIn("previously approved write-off", exceptions)

    def test_bp08_attestation_table_and_bp09_projection_are_distinct(self):
        migration = Path(
            "db/domain-migrations/bp09/0001_bp09_resource_catalogue_and_readiness.sql"
        ).read_text(encoding="utf-8")
        self.assertIn("sw_police.unit_resource_readiness_projection", migration)
        self.assertIn("BP08 owns unit_resource_readiness as an attestation table", migration)
        self.assertIn("sw_police.unit_resource_inventory", migration)
        self.assertIn("sw_police.resource_asset_event", migration)
        self.assertIn("sw_police.resource_allocation_event", migration)
        self.assertIn("BEFORE TRUNCATE ON sw_police.resource_asset_event", migration)
        self.assertIn("BEFORE TRUNCATE ON sw_police.resource_allocation_event", migration)

    def test_runtime_reads_the_bp09_projection_and_safe_inventory_view(self):
        runtime = Path("runtime/bp09_resource_service.py").read_text(encoding="utf-8")
        self.assertIn("sw_police.unit_resource_readiness_projection", runtime)
        self.assertIn("sw_police.unit_resource_inventory", runtime)
        self.assertNotIn("FROM sw_police.unit_resource_readiness\n", runtime)

    def test_migration_and_acceptance_do_not_seed_production_gameplay(self):
        migration = Path(
            "db/domain-migrations/bp09/0001_bp09_resource_catalogue_and_readiness.sql"
        ).read_text(encoding="utf-8")
        self.assertNotIn("INSERT INTO sw_police.resource_category", migration)
        self.assertNotIn("INSERT INTO sw_police.resource_model", migration)
        self.assertIn("refuses partially installed resource catalogue objects", migration)


if __name__ == "__main__":
    unittest.main()
