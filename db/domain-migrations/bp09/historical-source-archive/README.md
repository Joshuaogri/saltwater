# BP09 historical implementation source archive

Recovery date: 2026-12-25  
Source commit: 05be3c26d0a2edfd14a63d7fc82123aca48ab023  
Source tree: 21400a772d1dbc5fc50b7d9503561e96dbea1fe8  
Historical completion record: 2414c0800bd0bcec2c6fbbd66c5a2b476f60c13e  
Historical disposable run: https://github.com/Joshuaogri/saltwater/actions/runs/47589673737 — 69 steps passed, 0 failed.  
Historical fast-feedback run: https://github.com/Joshuaogri/saltwater/actions/runs/47589673755 — six jobs passed.  
Pinned historical replay: https://github.com/Joshuaogri/saltwater/actions/runs/51838221751 — 70 steps succeeded, 0 failed, one unrelated BP04 acceptance step skipped.

This directory preserves exact historical Git blob objects from the completed BP09 package. It is a source-recovery archive, not an executable migration chain.

## Contents

- proposals/: historical BP09 resource lifecycle SQL.
- cross-blueprint-migrations/: BP38 event-subject extension required by the older package.
- acceptance-tests/: historical BP09 and cross-blueprint acceptance sources.
- runtime/: historical BP09 resource and occurrence adapters.
- docs/: historical implementation reconciliation.
- workflows/: original full disposable workflow and fast-feedback workflow.

Archived files: 49

## Exact source inventory

The SHA values below are original Git blob object IDs from the source commit, preserved unchanged in this archive.

- `db/domain-migrations/bp09/historical-source-archive/workflows/pkg001-disposable-postgres.yml` — `5c22e56dcae7f836a06fc75c3e79db361e48abaf` (source: `.github/workflows/pkg001-disposable-postgres.yml`)
- `db/domain-migrations/bp09/historical-source-archive/workflows/saltwater-fast-feedback.yml` — `b5a668d9a0cfdb0c0042bd7cace0635f0705dbee` (source: `.github/workflows/saltwater-fast-feedback.yml`)
- `db/domain-migrations/bp09/historical-source-archive/cross-blueprint-migrations/0098_bp38_simulation_event_subject_reference.sql` — `520508a45cc1324edacc1db0e6590a93c5e9c0f9` (source: `db/migrations/0098_bp38_simulation_event_subject_reference.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0027_bp09_police_resource_readiness.sql` — `1ea7e2f124cdefb269cf4248987bf88cca4ea094` (source: `db/proposals/0027_bp09_police_resource_readiness.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0099_bp09_occurrence_storage_boundary.sql` — `a5eb12d9e6eaacc708908155fbd5a1fee4d5c205` (source: `db/proposals/0099_bp09_occurrence_storage_boundary.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0100_bp09_atomic_occurrence_writer.sql` — `8b0a67670f609439bc908c5fc8f069de6e66cbfb` (source: `db/proposals/0100_bp09_atomic_occurrence_writer.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0155_bp09_controlled_asset_movement.sql` — `d7a39710cbc48651ff55c9b032e32831005e72c4` (source: `db/proposals/0155_bp09_controlled_asset_movement.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0156_bp09_controlled_asset_issue_return.sql` — `aee3817432876ae829d750a344b29e93d16777aa` (source: `db/proposals/0156_bp09_controlled_asset_issue_return.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0157_bp09_inspection_and_defect_reporting.sql` — `2f229abbfe2d469d08ce0537f1485f5caa1592bd` (source: `db/proposals/0157_bp09_inspection_and_defect_reporting.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0158_bp09_repair_work_orders_return_to_service.sql` — `c65fc4f219db158c6149b5affeac183000e4f892` (source: `db/proposals/0158_bp09_repair_work_orders_return_to_service.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0159_bp09_calibration_controls.sql` — `53e09858d56d979d09138e78d51cc579ba0339b0` (source: `db/proposals/0159_bp09_calibration_controls.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0160_bp09_vehicle_fleet_operations.sql` — `4f392bb2927b3ef2530cc11015811a38dfb1b1ba` (source: `db/proposals/0160_bp09_vehicle_fleet_operations.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0161_bp09_stock_and_consumables_control.sql` — `00832852ab1676a5bfc000728dbda9ba3ad63a24` (source: `db/proposals/0161_bp09_stock_and_consumables_control.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0162_bp09_facility_use_and_readiness.sql` — `480b5c54ecedb932cc21402ff8b1927c296cf8df` (source: `db/proposals/0162_bp09_facility_use_and_readiness.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0163_bp09_loss_recovery_writeoff_disposal.sql` — `9d770743df87212cfbda96d965861cb8aaad3828` (source: `db/proposals/0163_bp09_loss_recovery_writeoff_disposal.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0164_bp09_resource_recall_controls.sql` — `d495d1995686ec023e2f5037eba68f0e7f7cc6ce` (source: `db/proposals/0164_bp09_resource_recall_controls.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0165_bp09_recall_closure_and_disposition.sql` — `e9514e9554bd748f1b391568e9b42d7ce23b9f9c` (source: `db/proposals/0165_bp09_recall_closure_and_disposition.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0166_bp09_digital_entitlements.sql` — `004a8c873b1a50bcadd8bc841f7ecd887ef218df` (source: `db/proposals/0166_bp09_digital_entitlements.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0167_bp09_versioned_model_policy_catalogue.sql` — `acc0d589eb297ace8204a00c07f7ac6bd8df6256` (source: `db/proposals/0167_bp09_versioned_model_policy_catalogue.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0168_bp09_complete_recall_scope_expansion.sql` — `9997bbd1c74fb48619f321d53ec0b416b074bd7a` (source: `db/proposals/0168_bp09_complete_recall_scope_expansion.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0169_bp09_asset_reservation_lifecycle.sql` — `ffe41e52cd80dd83698fca56440508e915b4ead9` (source: `db/proposals/0169_bp09_asset_reservation_lifecycle.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0170_bp09_staged_asset_receipt_acceptance.sql` — `45aec4a32c074100acdf4914b16b83eb56ed4f1d` (source: `db/proposals/0170_bp09_staged_asset_receipt_acceptance.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0171_bp09_receipt_inspection_evidence_gate.sql` — `636d46acedfaca81d8c10d9b53ee5f92bf3482ab` (source: `db/proposals/0171_bp09_receipt_inspection_evidence_gate.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0172_bp09_staged_stock_receipt_acceptance.sql` — `4079ac80fcd209b46fdad6fdc7e7801c1b8af9cb` (source: `db/proposals/0172_bp09_staged_stock_receipt_acceptance.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0173_bp09_stock_request_reservation_partial_fulfilment.sql` — `93325d1b7e7ec49ccf79a2a81e55882132f103e6` (source: `db/proposals/0173_bp09_stock_request_reservation_partial_fulfilment.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0174_bp09_stock_request_denial_cancellation.sql` — `68fac8ba11b1699f4225608a986160816deeeb86` (source: `db/proposals/0174_bp09_stock_request_denial_cancellation.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0179_bp09_stocktake_variance_reconciliation.sql` — `672ed418f5bdaf206230d566aede35ed091f88e8` (source: `db/proposals/0179_bp09_stocktake_variance_reconciliation.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0180_bp09_external_asset_loan_lifecycle.sql` — `7c2f477ba48ae3687e9a953ece9dae0a9f4b402f` (source: `db/proposals/0180_bp09_external_asset_loan_lifecycle.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0181_bp09_emergency_unit_resource_diversion.sql` — `28cdc6e7a735f7bfb99eba3bd4a55a51ea4b2a60` (source: `db/proposals/0181_bp09_emergency_unit_resource_diversion.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0182_bp09_external_loan_escalation_return_disposition.sql` — `6bf88c2eb32e4bb2bb0fb5a8f9b94cbf1c153820` (source: `db/proposals/0182_bp09_external_loan_escalation_return_disposition.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0183_bp09_digital_entitlement_consumption_integration.sql` — `3bc792cfc8cf751db4330e6720fb36ddd08c40d3` (source: `db/proposals/0183_bp09_digital_entitlement_consumption_integration.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0184_bp09_stock_request_substitute_approval.sql` — `ddfa91e81dd8419a0816d67952f856e0511854b3` (source: `db/proposals/0184_bp09_stock_request_substitute_approval.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0185_bp11_bp09_vehicle_dispatch_readiness_gate.sql` — `bf63882bcb805bcdbd4ee768e0bc23c33d330536` (source: `db/proposals/0185_bp11_bp09_vehicle_dispatch_readiness_gate.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0186_bp10_mobile_patrol_vehicle_readiness.sql` — `3020c380d8498885c6b827b955f29671b7ee7bbc` (source: `db/proposals/0186_bp10_mobile_patrol_vehicle_readiness.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0187_bp11_dispatch_time_vehicle_readiness.sql` — `bfb12eda6191bc1baea934914e6e84d6c21393f8` (source: `db/proposals/0187_bp11_dispatch_time_vehicle_readiness.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0188_bp09_extensible_resource_category_catalogue.sql` — `86b530857463cdf3cbe54096a6c59b44b7727d8a` (source: `db/proposals/0188_bp09_extensible_resource_category_catalogue.sql`)
- `db/domain-migrations/bp09/historical-source-archive/proposals/0189_bp09_work_order_cancellation_and_data_sanitisation.sql` — `1d6ab20fe41260f676468e35bcb7196d488290f9` (source: `db/proposals/0189_bp09_work_order_cancellation_and_data_sanitisation.sql`)
- `db/domain-migrations/bp09/historical-source-archive/docs/BP09-consolidated-reconciliation-2026-12-01.md` — `6ffde6ee99a035efcc3179d6c4333da272d6c7ae` (source: `docs/implementation/BP09-consolidated-reconciliation-2026-12-01.md`)
- `db/domain-migrations/bp09/historical-source-archive/runtime/bp09_crime_occurrence_service.py` — `fafd8b8249f5cbae497b51a6833cbe5f6a781cb5` (source: `runtime/bp09_crime_occurrence_service.py`)
- `db/domain-migrations/bp09/historical-source-archive/runtime/bp09_resource_service.py` — `c846197e58817434aee6d82fa43e9a356d182269` (source: `runtime/bp09_resource_service.py`)
- `db/domain-migrations/bp09/historical-source-archive/acceptance-tests/bp09_occurrence_storage_acceptance.sql` — `24bc556426dfe52983c70af701315b7206559c19` (source: `tests/pkg001/bp09_occurrence_storage_acceptance.sql`)
- `db/domain-migrations/bp09/historical-source-archive/acceptance-tests/bp09_occurrence_writer_acceptance.sql` — `b5f400fc8965b909501a33dc80fabf54e8a2e30f` (source: `tests/pkg001/bp09_occurrence_writer_acceptance.sql`)
- `db/domain-migrations/bp09/historical-source-archive/acceptance-tests/bp09_resource_lifecycle_acceptance.sql` — `823f90841f5f672eecf47c30a30df8a05f4aba18` (source: `tests/pkg001/bp09_resource_lifecycle_acceptance.sql`)
- `db/domain-migrations/bp09/historical-source-archive/acceptance-tests/bp11_deployment_vehicle_reservation_acceptance.sql` — `179d611231b6efbf0f9244636286f5b6965e3016` (source: `tests/pkg001/bp11_deployment_vehicle_reservation_acceptance.sql`)
- `db/domain-migrations/bp09/historical-source-archive/acceptance-tests/resource_readiness_acceptance.sql` — `c2208ad47593ad1192bc181429205951e30a8ce3` (source: `tests/pkg001/resource_readiness_acceptance.sql`)
- `db/domain-migrations/bp09/historical-source-archive/acceptance-tests/test_bp09_crime_occurrence_service.py` — `ecab1c6c636c4e8e47248871481937388a3759a0` (source: `tests/pkg001/test_bp09_crime_occurrence_service.py`)
- `db/domain-migrations/bp09/historical-source-archive/acceptance-tests/test_bp09_lifecycle_chain_contract.py` — `ddc8781316d6667457182a522f0dfde09854f5bd` (source: `tests/pkg001/test_bp09_lifecycle_chain_contract.py`)
- `db/domain-migrations/bp09/historical-source-archive/acceptance-tests/test_bp09_resource_service.py` — `404bf491d2f143da856c6b433dc5b5d904f41f6d` (source: `tests/pkg001/test_bp09_resource_service.py`)
- `db/domain-migrations/bp09/historical-source-archive/acceptance-tests/test_bp09_stock_substitute_sql_contract.py` — `63b48d6f25592d6e63f274d2558deb65ab663721` (source: `tests/pkg001/test_bp09_stock_substitute_sql_contract.py`)

## Execution boundary

The archive is retained for provenance and semantic comparison. Do not apply these historical proposal files to the current fresh-schema baseline or treat their old proposal numbers as current migrations. Fresh BP09 migrations are authored under db/domain-migrations/bp09/0001_... and must consume current BP05/BP06/BP08/BP30/BP35/BP37/BP38/BP42 owner interfaces.

No SQL in this archive has been applied to Neon by this recovery operation. No production resource data has been seeded.
