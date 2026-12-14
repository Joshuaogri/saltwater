-- Consolidated BP09 schema acceptance after the disposable proposal chain.
-- This validates installed lifecycle objects; behavioural edge cases remain in focused
-- source-contract and owner-specific integration tests. Never run against production.
DO $bp09_schema_acceptance$
DECLARE
    missing_objects text[];
    missing_functions text[];
BEGIN
    SELECT array_agg(object_name ORDER BY object_name)
      INTO missing_objects
    FROM unnest(ARRAY[
      'sw_police.resource_category',
      'sw_police.resource_data_sanitisation',
      'sw_police.resource_asset_custody',
      'sw_police.resource_asset_custody_event',
      'sw_police.resource_asset_inspection',
      'sw_police.resource_asset_defect',
      'sw_police.resource_work_order',
      'sw_police.resource_work_order_event',
      'sw_police.resource_calibration_requirement',
      'sw_police.resource_asset_calibration',
      'sw_police.resource_asset_calibration_status',
      'sw_police.vehicle_profile',
      'sw_police.vehicle_operational_event',
      'sw_police.vehicle_dispatch_readiness',
      'sw_police.stock_item',
      'sw_police.stock_lot',
      'sw_police.stock_event',
      'sw_police.stock_inventory_status',
      'sw_police.facility_use',
      'sw_police.facility_use_event',
      'sw_police.facility_use_readiness',
      'sw_police.resource_exception_case',
      'sw_police.resource_recall',
      'sw_police.resource_recall_target',
      'sw_police.resource_recall_closure',
      'sw_police.digital_resource_catalog',
      'sw_police.digital_entitlement',
      'sw_police.digital_entitlement_event',
      'sw_police.digital_entitlement_status',
      'sw_police.resource_model_operating_policy',
      'sw_police.resource_model_effective_policy',
      'sw_police.resource_recall_scope_snapshot',
      'sw_police.resource_asset_reservation',
      'sw_police.resource_asset_reservation_event',
      'sw_police.resource_asset_reservation_status',
      'sw_police.resource_asset_receipt',
      'sw_police.resource_asset_identity',
      'sw_police.resource_asset_receipt_discrepancy_resolution',
      'sw_police.resource_asset_receipt_queue',
      'sw_police.resource_asset_receipt_inspection',
      'sw_police.resource_asset_receipt_inspection_status',
      'sw_police.resource_stock_receipt',
      'sw_police.resource_stock_receipt_inspection',
      'sw_police.resource_stock_receipt_discrepancy_resolution',
      'sw_police.resource_stock_receipt_status',
      'sw_police.stock_request',
      'sw_police.stock_request_line',
      'sw_police.stock_request_commitment',
      'sw_police.stock_request_event',
      'sw_police.stock_request_status',
      'sw_police.stocktake_count',
      'sw_police.resource_external_loan',
      'sw_police.resource_external_loan_event',
      'sw_police.resource_external_loan_status',
      'sw_police.resource_unit_diversion',
      'sw_police.resource_unit_diversion_event',
      'sw_police.resource_unit_diversion_status',
      'sw_police.resource_external_loan_escalation',
      'sw_police.resource_external_loan_return_assessment',
      'sw_police.digital_resource_capacity_status',
      'sw_police.stock_request_substitute_approval',
      'sw_police.stock_request_substitute_history'
    ]::text[]) AS object_name
    WHERE to_regclass(object_name) IS NULL;

    IF cardinality(missing_objects) > 0 THEN
      RAISE EXCEPTION 'BP09 lifecycle schema objects missing: %', missing_objects;
    END IF;

    SELECT array_agg(function_name ORDER BY function_name)
      INTO missing_functions
    FROM unnest(ARRAY[
      'move_resource_asset',
      'issue_resource_asset',
      'return_resource_asset',
      'record_resource_asset_inspection',
      'report_resource_asset_defect',
      'open_resource_work_order',
      'start_resource_work_order',
      'complete_resource_work_order',
      'resolve_resource_asset_defect',
      'accept_resource_work_order',
      'record_resource_asset_calibration',
      'record_vehicle_operation',
      'record_stock_movement',
      'record_facility_use',
      'record_resource_exception',
      'apply_resource_recall',
      'close_resource_recall',
      'change_digital_entitlement',
      'publish_resource_model_policy',
      'expand_resource_recall_scope',
      'reserve_resource_asset',
      'change_resource_asset_reservation',
      'record_resource_asset_receipt',
      'resolve_resource_asset_receipt_discrepancy',
      'accept_resource_asset_receipt',
      'reject_resource_asset_receipt',
      'record_resource_asset_receipt_inspection',
      'record_resource_stock_receipt',
      'record_resource_stock_receipt_inspection',
      'resolve_resource_stock_receipt_discrepancy',
      'accept_resource_stock_receipt',
      'reject_resource_stock_receipt',
      'record_stock_request',
      'reserve_stock_request',
      'issue_stock_request',
      'release_stock_request_commitment',
      'decide_stock_request',
      'record_stocktake_count',
      'reconcile_stocktake_variance',
      'open_resource_external_loan',
      'return_resource_external_loan',
      'divert_resource_asset_to_unit',
      'return_diverted_resource_asset',
      'record_external_loan_escalation',
      'assess_returned_external_loan_asset',
      'digital_entitlement_allows',
      'approve_stock_request_substitute',
      'record_resource_data_sanitisation',
      'cancel_resource_work_order'
    ]::text[]) AS function_name
    WHERE NOT EXISTS (
      SELECT 1
      FROM pg_proc p
      JOIN pg_namespace n ON n.oid=p.pronamespace
      WHERE n.nspname='sw_police' AND p.proname=function_name
    );

    IF cardinality(missing_functions) > 0 THEN
      RAISE EXCEPTION 'BP09 lifecycle functions missing: %', missing_functions;
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema='sw_core' AND table_name='simulation_event'
        AND column_name='subject_ref'
    ) THEN
      RAISE EXCEPTION 'typed text event subject reference is missing';
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM pg_indexes
      WHERE schemaname='sw_core' AND indexname='simulation_event_subject_ref_idx'
    ) THEN
      RAISE EXCEPTION 'typed text event subject index is missing';
    END IF;

    IF (SELECT count(*) FROM sw_police.resource_category WHERE active) < 20 THEN
      RAISE EXCEPTION 'BP09 resource category catalogue is incomplete';
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM pg_constraint
      WHERE conrelid='sw_police.resource_model'::regclass
        AND conname='resource_model_category_code_fk'
        AND contype='f'
    ) THEN
      RAISE EXCEPTION 'BP09 resource models are not governed by the extensible category catalogue';
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema='sw_police'
        AND table_name='vehicle_dispatch_readiness'
        AND column_name='resource_readiness'
    ) THEN
      RAISE EXCEPTION 'BP09 canonical vehicle readiness projection is missing its resource_readiness result';
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM pg_trigger
      WHERE tgname='resource_exception_data_disposal_gate'
        AND NOT tgisinternal
    ) THEN
      RAISE EXCEPTION 'BP09 data-bearing asset disposal gate is missing';
    END IF;

    RAISE NOTICE 'BP09 consolidated lifecycle schema acceptance passed';
END
$bp09_schema_acceptance$;
