-- BP09 fresh-schema lifecycle acceptance. Disposable PostgreSQL only.
INSERT INTO sw_police.organisation_component(component_id) VALUES ('TEST-OWNER-COMPONENT');
INSERT INTO sw_police.unit_profile(unit_id) VALUES ('TEST-UNIT'),('TEST-VEHICLE-UNIT');
INSERT INTO sw_police.personnel(personnel_id,person_id,service_number) VALUES ('00000000-0000-4000-8000-000000000003',1001,'1001');
INSERT INTO sw_police.personnel_service_current(personnel_id,person_id,service_number,service_state)
VALUES ('00000000-0000-4000-8000-000000000003',1001,'1001','active');
INSERT INTO sw_police.unit_membership(personnel_id,unit_id,membership_type,effective_from_tick)
VALUES ('00000000-0000-4000-8000-000000000003','TEST-UNIT','primary',0);

DO $preflight$
BEGIN
  IF (SELECT relkind FROM pg_class WHERE oid='sw_police.unit_resource_readiness'::regclass)<>'r' THEN
    RAISE EXCEPTION 'BP08 unit_resource_readiness attestation table was replaced';
  END IF;
  IF (SELECT relkind FROM pg_class WHERE oid='sw_police.unit_resource_readiness_projection'::regclass)<>'v' THEN
    RAISE EXCEPTION 'BP09 readiness projection is missing';
  END IF;
  IF to_regnamespace('sw_resource') IS NOT NULL THEN
    RAISE EXCEPTION 'BP09 created a second resource namespace';
  END IF;
  IF (SELECT count(*) FROM sw_police.resource_category)<>0
     OR (SELECT count(*) FROM sw_police.resource_model)<>0
     OR (SELECT count(*) FROM sw_police.resource_asset)<>0
     OR (SELECT count(*) FROM sw_police.resource_allocation)<>0 THEN
    RAISE EXCEPTION 'BP09 schema migration unexpectedly seeded gameplay resource records';
  END IF;
END
$preflight$;

SET ROLE sw_game_command;
DO $lifecycle$
DECLARE
  session_id uuid:='00000000-0000-4000-8000-000000000001';
  principal_id uuid:='00000000-0000-4000-8000-000000000002';
  event_id bigint;
  replay_id bigint;
  asset_register_event_id bigint;
  major_defect_id text;
  work_order_id text;
  post_repair_inspection_id text;
  ready record;
  inventory record;
BEGIN
  PERFORM sw_police.bp09_register_category(session_id,principal_id,'TEST-BP30',0,
    'EQUIPMENT','Equipment','Disposable BP09 lifecycle fixture category','BP09-TEST-CATEGORY');
  PERFORM sw_police.bp09_register_category(session_id,principal_id,'TEST-BP30',0,
    'EQUIPMENT','Equipment','Disposable BP09 lifecycle fixture category','BP09-TEST-CATEGORY');
  PERFORM sw_police.bp09_register_model(session_id,principal_id,'TEST-BP30',0,
    'TEST-RADIO','TEST_RADIO','EQUIPMENT','Test radio','Disposable acceptance fixture model',
    'device',true,true,false,'BP09-TEST-MODEL');
  PERFORM sw_police.bp09_set_model_data_policy(session_id,principal_id,'TEST-BP30',0,
    'TEST-RADIO',true,true,'TEST-SANITIZATION-STANDARD-V1',0,
    'BP09-TEST-DATA-POLICY','BP09:TEST:DATA:POLICY');
  PERFORM sw_police.bp09_register_category(session_id,principal_id,'TEST-BP30',0,
    'VEHICLE','Vehicles','Vehicle fleet asset category','BP09-TEST-VEHICLE-CATEGORY');
  PERFORM sw_police.bp09_register_model(session_id,principal_id,'TEST-BP30',0,
    'TEST-VEHICLE-MODEL','TEST_VEHICLE','VEHICLE','Test patrol sedan','Disposable fleet acceptance model',
    'vehicle',true,true,false,'BP09-TEST-VEHICLE-MODEL');
  PERFORM sw_police.bp09_set_unit_requirement(session_id,principal_id,'TEST-BP30',0,
    'TEST-VEHICLE-UNIT','TEST-VEHICLE-MODEL',1,true,'BP09-TEST-VEHICLE-REQUIREMENT');
  PERFORM sw_police.bp09_set_calibration_requirement(session_id,principal_id,'TEST-BP30',0,
    'TEST-RADIO','TEST-CALIBRATION-STANDARD-V1','TEST-PROCEDURE-V1',100,0.5,'dB',
    'BP09-TEST-CALIBRATION-REQUIREMENT','BP09:TEST:CALIBRATION:REQUIREMENT');
  PERFORM sw_police.bp09_set_calibration_requirement(session_id,principal_id,'TEST-BP30',0,
    'TEST-RADIO','TEST-CALIBRATION-STANDARD-V1','TEST-PROCEDURE-V1',100,0.5,'dB',
    'BP09-TEST-CALIBRATION-REQUIREMENT','BP09:TEST:CALIBRATION:REQUIREMENT');
  PERFORM sw_police.bp09_set_unit_requirement(session_id,principal_id,'TEST-BP30',0,
    'TEST-UNIT','TEST-RADIO',1,true,'BP09-TEST-REQUIREMENT');

  event_id:=sw_police.bp09_register_asset(session_id,principal_id,'TEST-BP30',0,
    'TEST-ASSET-01','TEST-RADIO','TEST-ASSET-TAG-01','TEST-OWNER-COMPONENT',
    'SWPS-UNIT-POOL:TEST-UNIT','good','BP09-TEST-ASSET','BP09:TEST:ASSET:REGISTER');
  replay_id:=sw_police.bp09_register_asset(session_id,principal_id,'TEST-BP30',0,
    'TEST-ASSET-01','TEST-RADIO','TEST-ASSET-TAG-01','TEST-OWNER-COMPONENT',
    'SWPS-UNIT-POOL:TEST-UNIT','good','BP09-TEST-ASSET','BP09:TEST:ASSET:REGISTER');
  IF event_id<>replay_id THEN RAISE EXCEPTION 'asset registration replay was not idempotent'; END IF;
  asset_register_event_id:=event_id;

  event_id:=sw_police.bp09_change_asset_state(session_id,principal_id,'TEST-BP30',0,
    'TEST-ASSET-01','registered','serviceable','Passed initial inspection',
    'BP09-TEST-ASSET-SERVICEABLE','BP09:TEST:ASSET:SERVICEABLE');
  event_id:=sw_police.bp09_allocate_asset(session_id,principal_id,'TEST-BP30',0,
    'TEST-ALLOCATION-01','TEST-ASSET-01','TEST-UNIT','unit_pool',
    'BP09-TEST-ALLOCATION','BP09:TEST:ALLOCATION:CREATE');
  replay_id:=sw_police.bp09_allocate_asset(session_id,principal_id,'TEST-BP30',0,
    'TEST-ALLOCATION-01','TEST-ASSET-01','TEST-UNIT','unit_pool',
    'BP09-TEST-ALLOCATION','BP09:TEST:ALLOCATION:CREATE');
  IF event_id<>replay_id THEN RAISE EXCEPTION 'allocation replay was not idempotent'; END IF;

  event_id:=sw_police.bp09_issue_asset(session_id,principal_id,'TEST-BP30',0,
    'TEST-ASSET-01','00000000-0000-4000-8000-000000000003',
    'Issued to the assigned unit officer','BP09-TEST-ISSUE','BP09:TEST:ASSET:ISSUE');
  replay_id:=sw_police.bp09_issue_asset(session_id,principal_id,'TEST-BP30',0,
    'TEST-ASSET-01','00000000-0000-4000-8000-000000000003',
    'Issued to the assigned unit officer','BP09-TEST-ISSUE','BP09:TEST:ASSET:ISSUE');
  IF event_id<>replay_id THEN RAISE EXCEPTION 'asset issue replay was not idempotent'; END IF;

  event_id:=sw_police.bp09_return_asset(session_id,principal_id,'TEST-BP30',0,
    'SWPS-CUSTODY-'||md5('BP09:TEST:ASSET:ISSUE'),
    'Returned to the owning unit pool','BP09-TEST-RETURN','BP09:TEST:ASSET:RETURN');
  replay_id:=sw_police.bp09_return_asset(session_id,principal_id,'TEST-BP30',0,
    'SWPS-CUSTODY-'||md5('BP09:TEST:ASSET:ISSUE'),
    'Returned to the owning unit pool','BP09-TEST-RETURN','BP09:TEST:ASSET:RETURN');
  IF event_id<>replay_id THEN RAISE EXCEPTION 'asset return replay was not idempotent'; END IF;

  event_id:=sw_police.bp09_move_asset(session_id,principal_id,'TEST-BP30',0,
    'TEST-ASSET-01','BP02:TEST-LOCATION','Moved to the recorded service location',
    'BP09-TEST-MOVE','BP09:TEST:ASSET:MOVE');
  replay_id:=sw_police.bp09_move_asset(session_id,principal_id,'TEST-BP30',0,
    'TEST-ASSET-01','BP02:TEST-LOCATION','Moved to the recorded service location',
    'BP09-TEST-MOVE','BP09:TEST:ASSET:MOVE');
  IF event_id<>replay_id THEN RAISE EXCEPTION 'asset movement replay was not idempotent'; END IF;
  replay_id:=sw_police.bp09_register_asset(session_id,principal_id,'TEST-BP30',0,
    'TEST-ASSET-01','TEST-RADIO','TEST-ASSET-TAG-01','TEST-OWNER-COMPONENT',
    'SWPS-UNIT-POOL:TEST-UNIT','good','BP09-TEST-ASSET','BP09:TEST:ASSET:REGISTER');
  IF replay_id<>asset_register_event_id THEN RAISE EXCEPTION 'asset registration replay after movement did not return the original event'; END IF;

  PERFORM sw_police.bp09_record_asset_inspection(session_id,principal_id,'TEST-BP30',0,
    'TEST-ASSET-01','routine','passed','BP09-CHECKLIST-V1',
    'All operational checks passed',10,'Routine inspection passed',
    'BP09-TEST-INSPECTION','BP09:TEST:ASSET:INSPECT');
  PERFORM sw_police.bp09_record_asset_inspection(session_id,principal_id,'TEST-BP30',0,
    'TEST-ASSET-01','routine','passed','BP09-CHECKLIST-V1',
    'All operational checks passed',10,'Routine inspection passed',
    'BP09-TEST-INSPECTION','BP09:TEST:ASSET:INSPECT');
  major_defect_id:=sw_police.bp09_report_asset_defect(session_id,principal_id,'TEST-BP30',0,
    'TEST-ASSET-01','major','Damaged electrical connector requires repair',
    'Major defect requires removal from service','BP09-TEST-DEFECT','BP09:TEST:ASSET:DEFECT');
  IF major_defect_id<>sw_police.bp09_report_asset_defect(session_id,principal_id,'TEST-BP30',0,
    'TEST-ASSET-01','major','Damaged electrical connector requires repair',
    'Major defect requires removal from service','BP09-TEST-DEFECT','BP09:TEST:ASSET:DEFECT') THEN
    RAISE EXCEPTION 'defect report replay was not idempotent';
  END IF;

  work_order_id:=sw_police.bp09_open_work_order(session_id,principal_id,'TEST-BP30',0,
    'TEST-ASSET-01',major_defect_id,'repair','urgent',
    'Repair the damaged electrical connector','BP09-TEST-WO-OPEN','BP09:TEST:WO:OPEN');
  IF work_order_id<>sw_police.bp09_open_work_order(session_id,principal_id,'TEST-BP30',0,
    'TEST-ASSET-01',major_defect_id,'repair','urgent',
    'Repair the damaged electrical connector','BP09-TEST-WO-OPEN','BP09:TEST:WO:OPEN') THEN
    RAISE EXCEPTION 'work-order open replay was not idempotent';
  END IF;
  PERFORM sw_police.bp09_start_work_order(session_id,principal_id,'TEST-BP30',0,
    work_order_id,'Technician accepted the work order','BP09-TEST-WO-START','BP09:TEST:WO:START');
  PERFORM sw_police.bp09_start_work_order(session_id,principal_id,'TEST-BP30',0,
    work_order_id,'Technician accepted the work order','BP09-TEST-WO-START','BP09:TEST:WO:START');
  PERFORM sw_police.bp09_complete_work_order(session_id,principal_id,'TEST-BP30',0,
    work_order_id,'Replaced the damaged connector and completed electrical safety checks',
    'Repair work completed pending independent acceptance','BP09-TEST-WO-COMPLETE','BP09:TEST:WO:COMPLETE');
  PERFORM sw_police.bp09_complete_work_order(session_id,principal_id,'TEST-BP30',0,
    work_order_id,'Replaced the damaged connector and completed electrical safety checks',
    'Repair work completed pending independent acceptance','BP09-TEST-WO-COMPLETE','BP09:TEST:WO:COMPLETE');

  post_repair_inspection_id:=sw_police.bp09_record_asset_inspection(session_id,principal_id,'TEST-BP30',0,
    'TEST-ASSET-01','post_repair','passed','BP09-POST-REPAIR-V1',
    'Independent post-repair safety checks passed',10,'Post-repair inspection passed',
    'BP09-TEST-POST-REPAIR','BP09:TEST:ASSET:POST-REPAIR');
  BEGIN
    PERFORM sw_police.bp09_accept_work_order(session_id,principal_id,'TEST-BP30',0,
      work_order_id,post_repair_inspection_id,'Independent repair acceptance approved',
      'BP09-TEST-WO-ACCEPT','BP09:TEST:WO:ACCEPT');
    RAISE EXCEPTION 'expected missing calibration acceptance gate';
  EXCEPTION WHEN raise_exception THEN
    IF position('required calibration is missing' IN SQLERRM)=0 THEN RAISE; END IF;
  END;
  PERFORM sw_police.bp09_record_asset_calibration(session_id,principal_id,'TEST-BP30',0,
    'TEST-CALIBRATION-01','TEST-ASSET-01',NULL,
    'TEST-CALIBRATION-STANDARD-V1','TEST-PROCEDURE-V1','TEST-LAB','officer:1001',
    'passed',1.0,1.1,0.5,'TEST-CERTIFICATE-01',100,
    'Calibration certificate verified within tolerance',
    'BP09-TEST-CALIBRATION','BP09:TEST:CALIBRATION:RECORD');
  PERFORM sw_police.bp09_record_asset_calibration(session_id,principal_id,'TEST-BP30',0,
    'TEST-CALIBRATION-01','TEST-ASSET-01',NULL,
    'TEST-CALIBRATION-STANDARD-V1','TEST-PROCEDURE-V1','TEST-LAB','officer:1001',
    'passed',1.0,1.1,0.5,'TEST-CERTIFICATE-01',100,
    'Calibration certificate verified within tolerance',
    'BP09-TEST-CALIBRATION','BP09:TEST:CALIBRATION:RECORD');
  PERFORM sw_police.bp09_accept_work_order(session_id,principal_id,'TEST-BP30',0,
    work_order_id,post_repair_inspection_id,'Independent repair acceptance approved',
    'BP09-TEST-WO-ACCEPT','BP09:TEST:WO:ACCEPT');
  PERFORM sw_police.bp09_accept_work_order(session_id,principal_id,'TEST-BP30',0,
    work_order_id,post_repair_inspection_id,'Independent repair acceptance approved',
    'BP09-TEST-WO-ACCEPT','BP09:TEST:WO:ACCEPT');

  SELECT * INTO STRICT ready FROM sw_police.unit_resource_readiness_projection WHERE unit_id='TEST-UNIT';
  IF NOT ready.resources_ready OR ready.requirement_count<>1 OR ready.satisfied_requirements<>1 THEN
    RAISE EXCEPTION 'BP09 readiness did not recognise the serviceable allocated asset';
  END IF;
  SELECT * INTO STRICT inventory FROM sw_police.unit_resource_inventory
    WHERE unit_id='TEST-UNIT' AND resource_model_id='TEST-RADIO';
  IF inventory.allocated_quantity<>1 OR inventory.serviceable_quantity<>1 THEN
    RAISE EXCEPTION 'BP09 unit inventory counts are incorrect';
  END IF;

  event_id:=sw_police.bp09_release_allocation(session_id,principal_id,'TEST-BP30',0,
    'TEST-ALLOCATION-01','Return to central stores','BP09-TEST-RELEASE',
    'BP09:TEST:ALLOCATION:RELEASE');
  replay_id:=sw_police.bp09_release_allocation(session_id,principal_id,'TEST-BP30',0,
    'TEST-ALLOCATION-01','Return to central stores','BP09-TEST-RELEASE',
    'BP09:TEST:ALLOCATION:RELEASE');
  IF event_id<>replay_id THEN RAISE EXCEPTION 'allocation release replay was not idempotent'; END IF;

  PERFORM sw_police.bp09_register_asset(session_id,principal_id,'TEST-BP30',0,
    'TEST-VEHICLE-01','TEST-VEHICLE-MODEL','TEST-VEHICLE-TAG-01','TEST-OWNER-COMPONENT',
    'SWPS-UNIT-POOL:TEST-VEHICLE-UNIT','good','BP09-TEST-VEHICLE','BP09:TEST:VEHICLE:REGISTER');
  PERFORM sw_police.bp09_change_asset_state(session_id,principal_id,'TEST-BP30',0,
    'TEST-VEHICLE-01','registered','serviceable','Vehicle asset passed initial inspection',
    'BP09-TEST-VEHICLE-SERVICEABLE','BP09:TEST:VEHICLE:SERVICEABLE');
  PERFORM sw_police.bp09_allocate_asset(session_id,principal_id,'TEST-BP30',0,
    'TEST-VEHICLE-ALLOCATION','TEST-VEHICLE-01','TEST-VEHICLE-UNIT','unit_pool',
    'BP09-TEST-VEHICLE-ALLOCATION','BP09:TEST:VEHICLE:ALLOCATION');
  event_id:=sw_police.bp09_register_vehicle_profile(session_id,principal_id,'TEST-BP30',0,
    'TEST-VEHICLE-01','FLEET-01','TEST-REG-01','patrol','Test patrol sedan',
    'owned','City Fleet','Central Garage','TEST-VEHICLE-UNIT','petrol',60,10,'km',
    'BP09-TEST-VEHICLE-PROFILE','BP09:TEST:VEHICLE:PROFILE');
  replay_id:=sw_police.bp09_register_vehicle_profile(session_id,principal_id,'TEST-BP30',0,
    'TEST-VEHICLE-01','FLEET-01','TEST-REG-01','patrol','Test patrol sedan',
    'owned','City Fleet','Central Garage','TEST-VEHICLE-UNIT','petrol',60,10,'km',
    'BP09-TEST-VEHICLE-PROFILE','BP09:TEST:VEHICLE:PROFILE');
  IF event_id<>replay_id THEN RAISE EXCEPTION 'vehicle profile replay was not idempotent'; END IF;
  event_id:=sw_police.bp09_record_vehicle_operation(session_id,principal_id,'TEST-BP30',0,
    'TEST-VEHICLE-01','refuel',40,NULL,NULL,'Test Fuel Depot',NULL,NULL,
    'Refuel recorded against approved fleet asset','BP09-TEST-VEHICLE-REFUEL','BP09:TEST:VEHICLE:REFUEL');
  replay_id:=sw_police.bp09_record_vehicle_operation(session_id,principal_id,'TEST-BP30',0,
    'TEST-VEHICLE-01','refuel',40,NULL,NULL,'Test Fuel Depot',NULL,NULL,
    'Refuel recorded against approved fleet asset','BP09-TEST-VEHICLE-REFUEL','BP09:TEST:VEHICLE:REFUEL');
  IF event_id<>replay_id THEN RAISE EXCEPTION 'vehicle refuel replay was not idempotent'; END IF;
  PERFORM sw_police.bp09_record_vehicle_operation(session_id,principal_id,'TEST-BP30',0,
    'TEST-VEHICLE-01','usage',-10,100,NULL,NULL,NULL,NULL,
    'Vehicle usage and odometer reading recorded','BP09-TEST-VEHICLE-USAGE','BP09:TEST:VEHICLE:USAGE');
  PERFORM sw_police.bp09_record_vehicle_operation(session_id,principal_id,'TEST-BP30',0,
    'TEST-VEHICLE-01','roadworthiness',NULL,NULL,'roadworthy',NULL,'TEST-ROADWORTHY-CERT',100,
    'Roadworthiness certificate checked and recorded','BP09-TEST-VEHICLE-ROADWORTHINESS','BP09:TEST:VEHICLE:ROADWORTHINESS');
  PERFORM sw_police.bp09_record_vehicle_operation(session_id,principal_id,'TEST-BP30',0,
    'TEST-VEHICLE-01','insurance',NULL,NULL,NULL,'Test Insurer','TEST-INSURANCE-POLICY',100,
    'Fleet insurance policy verified','BP09-TEST-VEHICLE-INSURANCE','BP09:TEST:VEHICLE:INSURANCE');
  PERFORM sw_police.bp09_record_vehicle_operation(session_id,principal_id,'TEST-BP30',0,
    'TEST-VEHICLE-01','permit',NULL,NULL,NULL,'Transport Authority','TEST-OPERATING-PERMIT',100,
    'Operating permit verified','BP09-TEST-VEHICLE-PERMIT','BP09:TEST:VEHICLE:PERMIT');
  IF NOT (SELECT vehicle_resource_ready FROM sw_police.resource_vehicle_readiness WHERE asset_id='TEST-VEHICLE-01') THEN
    RAISE EXCEPTION 'vehicle resource readiness did not pass after fleet, energy and certificate checks';
  END IF;

  event_id:=sw_police.bp09_register_stock_item(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-ITEM','TEST-CONSUMABLE','Test consumable','unit',true,true,5,false,
    'BP09-TEST-STOCK-ITEM','BP09:TEST:STOCK:ITEM');
  replay_id:=sw_police.bp09_register_stock_item(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-ITEM','TEST-CONSUMABLE','Test consumable','unit',true,true,5,false,
    'BP09-TEST-STOCK-ITEM','BP09:TEST:STOCK:ITEM');
  IF event_id<>replay_id THEN RAISE EXCEPTION 'stock item registration replay was not idempotent'; END IF;
  PERFORM sw_police.bp09_stage_stock_receipt(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-RECEIPT-01','TEST-STOCK-ITEM','LOT-003','Central Store',5,90,
    'Test Consumables Supplier','TEST-STOCK-PO-03',
    'Three-way stock receipt staged for quantity and expiry inspection',
    'BP09-TEST-STOCK-RECEIPT-STAGE','BP09:TEST:STOCK:RECEIPT:STAGE');
  PERFORM sw_police.bp09_record_stock_receipt_inspection(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-RECEIPT-INSPECTION-01','TEST-STOCK-RECEIPT-01','passed',5,
    'BP09:TEST:EVIDENCE:STOCK-RECEIPT','inspector:1001',
    'Quantity, lot identity and expiry verified against delivery documents',
    'BP09-TEST-STOCK-RECEIPT-INSPECTION','BP09:TEST:STOCK:RECEIPT:INSPECTION');
  event_id:=sw_police.bp09_accept_stock_receipt(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-RECEIPT-01','TEST-STOCK-RECEIPT-INSPECTION-01',
    'Accepted verified consumable stock into the central store',
    'BP09-TEST-STOCK-RECEIPT-ACCEPT','BP09:TEST:STOCK:RECEIPT:ACCEPT');
  replay_id:=sw_police.bp09_accept_stock_receipt(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-RECEIPT-01','TEST-STOCK-RECEIPT-INSPECTION-01',
    'Accepted verified consumable stock into the central store',
    'BP09-TEST-STOCK-RECEIPT-ACCEPT','BP09:TEST:STOCK:RECEIPT:ACCEPT');
  IF event_id<>replay_id OR
     (SELECT quantity_on_hand FROM sw_police.resource_stock_lot
       WHERE stock_item_id='TEST-STOCK-ITEM' AND lot_reference='LOT-003')<>5 THEN
    RAISE EXCEPTION 'BP09 staged stock receipt did not create the verified stock lot exactly once';
  END IF;
  PERFORM sw_police.bp09_record_stock_movement(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-ITEM','LOT-001','receive',20,'Central Store',100,'Test Supplier',
    'Initial stock receipt','BP09-TEST-STOCK-RECEIPT-1','BP09:TEST:STOCK:RECEIPT:1');
  PERFORM sw_police.bp09_record_stock_movement(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-ITEM','LOT-002','receive',10,'Central Store',80,'Test Supplier',
    'Second stock receipt with earlier expiry','BP09-TEST-STOCK-RECEIPT-2','BP09:TEST:STOCK:RECEIPT:2');
  BEGIN
    PERFORM sw_police.bp09_record_stock_movement(session_id,principal_id,'TEST-BP30',0,
      'TEST-STOCK-ITEM','LOT-001','issue',4,'Central Store',NULL,NULL,
      'Blocked because an earlier-expiring lot remains','BP09-TEST-STOCK-FEFO-BLOCK','BP09:TEST:STOCK:FEFO:BLOCK');
    RAISE EXCEPTION 'expected FEFO lot order rejection';
  EXCEPTION WHEN raise_exception THEN
    IF position('first-expiring-first-out' IN SQLERRM)=0 THEN RAISE; END IF;
  END;
  event_id:=sw_police.bp09_record_stock_movement(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-ITEM','LOT-002','issue',4,'Central Store',NULL,NULL,
    'Issue stock from the earliest-expiring lot','BP09-TEST-STOCK-ISSUE','BP09:TEST:STOCK:ISSUE');
  replay_id:=sw_police.bp09_record_stock_movement(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-ITEM','LOT-002','issue',4,'Central Store',NULL,NULL,
    'Issue stock from the earliest-expiring lot','BP09-TEST-STOCK-ISSUE','BP09:TEST:STOCK:ISSUE');
  IF event_id<>replay_id THEN RAISE EXCEPTION 'stock issue replay was not idempotent'; END IF;
  PERFORM sw_police.bp09_record_stock_movement(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-ITEM','LOT-002','adjust_out',2,'Central Store',NULL,NULL,
    'Approved stock discrepancy adjustment','BP09-TEST-STOCK-ADJUST','BP09:TEST:STOCK:ADJUST');
  BEGIN
    PERFORM sw_police.bp09_record_stock_movement(session_id,principal_id,'TEST-BP30',0,
      'TEST-STOCK-ITEM','LOT-002','issue',5,'Central Store',NULL,NULL,
      'Blocked issue must not create negative stock','BP09-TEST-STOCK-NEGATIVE','BP09:TEST:STOCK:NEGATIVE');
    RAISE EXCEPTION 'expected negative stock rejection';
  EXCEPTION WHEN raise_exception THEN
    IF position('negative balance' IN SQLERRM)=0 THEN RAISE; END IF;
  END;
  IF (SELECT available_quantity FROM sw_police.resource_stock_balance
      WHERE stock_item_id='TEST-STOCK-ITEM' AND location_ref='Central Store')<>29 THEN
    RAISE EXCEPTION 'stock balance did not reconcile to 29 units after staged receipt and adjustments';
  END IF;

  event_id:=sw_police.bp09_open_recall(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-RECALL','stock_item','TEST-STOCK-ITEM','major',
    'Supplier quality alert requires consumable stock quarantine',
    'BP09-TEST-STOCK-RECALL-OPEN','BP09:TEST:STOCK:RECALL:OPEN');
  replay_id:=sw_police.bp09_open_recall(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-RECALL','stock_item','TEST-STOCK-ITEM','major',
    'Supplier quality alert requires consumable stock quarantine',
    'BP09-TEST-STOCK-RECALL-OPEN','BP09:TEST:STOCK:RECALL:OPEN');
  IF event_id<>replay_id THEN RAISE EXCEPTION 'stock recall opening replay was not idempotent'; END IF;
  IF (SELECT available_quantity FROM sw_police.resource_stock_balance
      WHERE stock_item_id='TEST-STOCK-ITEM' AND location_ref='Central Store')<>0 THEN
    RAISE EXCEPTION 'stock recall did not quarantine available lots';
  END IF;
  BEGIN
    PERFORM sw_police.bp09_set_stock_lot_state(session_id,principal_id,'TEST-BP30',0,
      (SELECT stock_lot_id FROM sw_police.resource_stock_lot WHERE stock_item_id='TEST-STOCK-ITEM' AND lot_reference='LOT-001'),
      'available','Attempted release during active recall','BP09-TEST-RECALL-BLOCK','BP09:TEST:RECALL:BLOCK');
    RAISE EXCEPTION 'expected active recall to block stock release';
  EXCEPTION WHEN raise_exception THEN
    IF position('active recall' IN SQLERRM)=0 THEN RAISE; END IF;
  END;
  PERFORM sw_police.bp09_close_recall(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-RECALL','Supplier investigation closed; lot-by-lot release authorised',
    'BP09-TEST-STOCK-RECALL-CLOSE','BP09:TEST:STOCK:RECALL:CLOSE');
  PERFORM sw_police.bp09_set_stock_lot_state(session_id,principal_id,'TEST-BP30',0,
    (SELECT stock_lot_id FROM sw_police.resource_stock_lot WHERE stock_item_id='TEST-STOCK-ITEM' AND lot_reference='LOT-001'),
    'available','Lot inspected and manually released after recall closure',
    'BP09-TEST-STOCK-RELEASE-1','BP09:TEST:STOCK:RELEASE:1');
  PERFORM sw_police.bp09_set_stock_lot_state(session_id,principal_id,'TEST-BP30',0,
    (SELECT stock_lot_id FROM sw_police.resource_stock_lot WHERE stock_item_id='TEST-STOCK-ITEM' AND lot_reference='LOT-002'),
    'available','Lot inspected and manually released after recall closure',
    'BP09-TEST-STOCK-RELEASE-2','BP09:TEST:STOCK:RELEASE:2');
  PERFORM sw_police.bp09_set_stock_lot_state(session_id,principal_id,'TEST-BP30',0,
    (SELECT stock_lot_id FROM sw_police.resource_stock_lot WHERE stock_item_id='TEST-STOCK-ITEM' AND lot_reference='LOT-003'),
    'available','Newly accepted lot inspected and manually released after recall closure',
    'BP09-TEST-STOCK-RELEASE-3','BP09:TEST:STOCK:RELEASE:3');
  IF (SELECT available_quantity FROM sw_police.resource_stock_balance
      WHERE stock_item_id='TEST-STOCK-ITEM' AND location_ref='Central Store')<>29 THEN
    RAISE EXCEPTION 'stock lots were not manually restored after recall closure';
  END IF;

  PERFORM sw_police.bp09_record_stock_request(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-REQUEST-01','TEST-STOCK-REQUEST-LINE-01','TEST-STOCK-ITEM',
    '00000000-0000-4000-8000-000000000003','TEST-UNIT','TASK-TEST-01',NULL,'high',
    4,0,'Central Store','Four consumable units required for an approved patrol task',
    'BP09-TEST-STOCK-REQUEST-1','BP09:TEST:STOCK:REQUEST:1');
  PERFORM sw_police.bp09_approve_stock_request(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-REQUEST-LINE-01',4,'Approved against the unit patrol task',
    'BP09-TEST-STOCK-APPROVE-1','BP09:TEST:STOCK:APPROVE:1');
  IF sw_police.bp09_reserve_stock_request_line(session_id,principal_id,'TEST-BP30',0,
      'TEST-STOCK-REQUEST-LINE-01','Reserve earliest-expiring stock for the approved request',
      'BP09-TEST-STOCK-RESERVE-1','BP09:TEST:STOCK:RESERVE:1')<>4 THEN
    RAISE EXCEPTION 'BP09 FEFO stock request did not reserve the approved quantity';
  END IF;
  event_id:=sw_police.bp09_issue_stock_request_line(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-REQUEST-LINE-01',2,'Issue first part of the approved stock request',
    'BP09-TEST-STOCK-ISSUE-1','BP09:TEST:STOCK:REQUEST:ISSUE:1');
  replay_id:=sw_police.bp09_issue_stock_request_line(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-REQUEST-LINE-01',2,'Issue first part of the approved stock request',
    'BP09-TEST-STOCK-ISSUE-1','BP09:TEST:STOCK:REQUEST:ISSUE:1');
  IF event_id<>replay_id THEN RAISE EXCEPTION 'partial stock issue replay was not idempotent'; END IF;
  PERFORM sw_police.bp09_issue_stock_request_line(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-REQUEST-LINE-01',2,'Issue remaining reserved stock for the patrol task',
    'BP09-TEST-STOCK-ISSUE-2','BP09:TEST:STOCK:REQUEST:ISSUE:2');
  IF (SELECT request_state FROM sw_police.resource_stock_request_status
      WHERE request_id='TEST-STOCK-REQUEST-01')<>'fulfilled'
     OR (SELECT quantity_issued FROM sw_police.resource_stock_request_status
      WHERE request_id='TEST-STOCK-REQUEST-01')<>4 THEN
    RAISE EXCEPTION 'BP09 partial stock issues did not fulfil the approved request';
  END IF;

  PERFORM sw_police.bp09_record_stock_request(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-REQUEST-02','TEST-STOCK-REQUEST-LINE-02','TEST-STOCK-ITEM',
    '00000000-0000-4000-8000-000000000003','TEST-UNIT',NULL,NULL,'normal',
    3,0,'Central Store','Three reserve consumables requested for a later unit task',
    'BP09-TEST-STOCK-REQUEST-2','BP09:TEST:STOCK:REQUEST:2');
  PERFORM sw_police.bp09_approve_stock_request(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-REQUEST-LINE-02',3,'Approved for later scheduled unit use',
    'BP09-TEST-STOCK-APPROVE-2','BP09:TEST:STOCK:APPROVE:2');
  IF sw_police.bp09_reserve_stock_request_line(session_id,principal_id,'TEST-BP30',0,
      'TEST-STOCK-REQUEST-LINE-02','Reserve stock pending the later task',
      'BP09-TEST-STOCK-RESERVE-2','BP09:TEST:STOCK:RESERVE:2')<>3 THEN
    RAISE EXCEPTION 'BP09 second stock request did not reserve the approved quantity';
  END IF;
  IF (SELECT available_quantity FROM sw_police.resource_stock_balance
      WHERE stock_item_id='TEST-STOCK-ITEM' AND location_ref='Central Store')<>22 THEN
    RAISE EXCEPTION 'BP09 stock reservation did not reduce free-to-issue balance';
  END IF;
  PERFORM sw_police.bp09_decide_stock_request(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-REQUEST-02','cancelled','Later task cancelled; release its stock commitment',
    'BP09-TEST-STOCK-CANCEL-2','BP09:TEST:STOCK:CANCEL:2');
  IF (SELECT available_quantity FROM sw_police.resource_stock_balance
      WHERE stock_item_id='TEST-STOCK-ITEM' AND location_ref='Central Store')<>25 THEN
    RAISE EXCEPTION 'BP09 cancelled stock request did not release its reserved balance';
  END IF;

  PERFORM sw_police.bp09_open_stocktake(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCKTAKE-01',
    (SELECT stock_lot_id FROM sw_police.resource_stock_lot WHERE stock_item_id='TEST-STOCK-ITEM' AND lot_reference='LOT-001'),
    'Routine independent central-store stocktake','BP09-TEST-STOCKTAKE-OPEN','BP09:TEST:STOCKTAKE:OPEN');
  PERFORM sw_police.bp09_record_stocktake_count(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCKTAKE-01',19,'BP09:TEST:EVIDENCE:STOCKTAKE-01',
    'Independent physical count verified one unit variance',
    'BP09-TEST-STOCKTAKE-COUNT','BP09:TEST:STOCKTAKE:COUNT');
  PERFORM sw_police.bp09_reconcile_stocktake(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCKTAKE-01','Approved one-unit stocktake variance reconciliation',
    'BP09-TEST-STOCKTAKE-RECONCILE','BP09:TEST:STOCKTAKE:RECONCILE');
  IF (SELECT stocktake_state FROM sw_police.resource_stocktake WHERE stocktake_id='TEST-STOCKTAKE-01')<>'reconciled'
     OR (SELECT variance_quantity FROM sw_police.resource_stocktake WHERE stocktake_id='TEST-STOCKTAKE-01')<>-1
     OR (SELECT quantity_on_hand FROM sw_police.resource_stock_lot
       WHERE stock_item_id='TEST-STOCK-ITEM' AND lot_reference='LOT-001')<>19
     OR (SELECT available_quantity FROM sw_police.resource_stock_balance
       WHERE stock_item_id='TEST-STOCK-ITEM' AND location_ref='Central Store')<>24 THEN
    RAISE EXCEPTION 'BP09 stocktake variance did not reconcile to the stock ledger';
  END IF;

  PERFORM sw_police.bp09_register_stock_item(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-SUBSTITUTE','TEST-CONSUMABLE-SUB','Test substitute consumable','unit',true,true,5,false,
    'BP09-TEST-STOCK-SUBSTITUTE','BP09:TEST:STOCK:SUBSTITUTE');
  PERFORM sw_police.bp09_record_stock_request(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-REQUEST-03','TEST-STOCK-REQUEST-LINE-03','TEST-STOCK-ITEM',
    '00000000-0000-4000-8000-000000000003','TEST-UNIT','TEST-STATION-STORES',NULL,
    'normal',2,0,'Central Store',
    'Request two consumable units for the station stores replenishment',
    'BP09-TEST-STOCK-REQUEST-3','BP09:TEST:STOCK:REQUEST:3');
  IF sw_police.bp09_approve_stock_request_substitute(session_id,principal_id,'TEST-BP30',0,
    'TEST-STOCK-REQUEST-LINE-03','TEST-STOCK-SUBSTITUTE',
    'Approved same-unit substitute because the requested item is temporarily unavailable',
    'BP09-TEST-STOCK-SUBSTITUTE-APPROVE','BP09:TEST:STOCK:SUBSTITUTE:APPROVE')<>'TEST-STOCK-SUBSTITUTE' THEN
    RAISE EXCEPTION 'BP09 stock substitute approval returned the wrong substitute item';
  END IF;
  IF (SELECT stock_item_id FROM sw_police.resource_stock_request_line
       WHERE request_line_id='TEST-STOCK-REQUEST-LINE-03')<>'TEST-STOCK-SUBSTITUTE'
     OR NOT (SELECT substitute_approved FROM sw_police.resource_stock_request_line
       WHERE request_line_id='TEST-STOCK-REQUEST-LINE-03')
     OR (SELECT count(*) FROM sw_police.resource_stock_request_substitute_approval)<>1 THEN
    RAISE EXCEPTION 'BP09 substitute approval did not preserve original request provenance';
  END IF;

  PERFORM sw_police.bp09_open_recall(session_id,principal_id,'TEST-BP30',0,
    'TEST-VEHICLE-RECALL','asset','TEST-VEHICLE-01','safety_critical',
    'Safety inspection bulletin requires vehicle withdrawal',
    'BP09-TEST-VEHICLE-RECALL-OPEN','BP09:TEST:VEHICLE:RECALL:OPEN');
  IF (SELECT count(*) FROM sw_police.resource_asset_recall_status WHERE asset_id='TEST-VEHICLE-01')<>1
     OR (SELECT resources_ready FROM sw_police.unit_resource_readiness_projection WHERE unit_id='TEST-VEHICLE-UNIT') THEN
    RAISE EXCEPTION 'vehicle recall did not block unit resource readiness';
  END IF;
  PERFORM sw_police.bp09_close_recall(session_id,principal_id,'TEST-BP30',0,
    'TEST-VEHICLE-RECALL','Safety bulletin closed after independent review',
    'BP09-TEST-VEHICLE-RECALL-CLOSE','BP09:TEST:VEHICLE:RECALL:CLOSE');
  IF (SELECT count(*) FROM sw_police.resource_asset_recall_status WHERE asset_id='TEST-VEHICLE-01')<>0
     OR NOT (SELECT resources_ready FROM sw_police.unit_resource_readiness_projection WHERE unit_id='TEST-VEHICLE-UNIT') THEN
    RAISE EXCEPTION 'vehicle resource readiness did not recover after recall closure';
  END IF;

  event_id:=sw_police.bp09_reserve_asset(session_id,principal_id,'TEST-BP30',0,
    'TEST-RESERVATION-01','TEST-VEHICLE-01','TEST-VEHICLE-UNIT',NULL,0,10,
    'Scheduled unit patrol deployment','Reserve vehicle for an approved patrol window',
    'BP09-TEST-RESERVATION-OPEN','BP09:TEST:RESERVATION:OPEN');
  replay_id:=sw_police.bp09_reserve_asset(session_id,principal_id,'TEST-BP30',0,
    'TEST-RESERVATION-01','TEST-VEHICLE-01','TEST-VEHICLE-UNIT',NULL,0,10,
    'Scheduled unit patrol deployment','Reserve vehicle for an approved patrol window',
    'BP09-TEST-RESERVATION-OPEN','BP09:TEST:RESERVATION:OPEN');
  IF event_id<>replay_id THEN RAISE EXCEPTION 'asset reservation replay was not idempotent'; END IF;
  BEGIN
    PERFORM sw_police.bp09_reserve_asset(session_id,principal_id,'TEST-BP30',0,
      'TEST-RESERVATION-OVERLAP','TEST-VEHICLE-01','TEST-VEHICLE-UNIT',NULL,5,8,
      'Overlapping unit deployment','Attempt to double-book the same vehicle',
      'BP09-TEST-RESERVATION-OVERLAP','BP09:TEST:RESERVATION:OVERLAP');
    RAISE EXCEPTION 'expected overlapping reservation rejection';
  EXCEPTION WHEN raise_exception THEN
    IF position('overlapping active reservation' IN SQLERRM)=0 THEN RAISE; END IF;
  END;
  event_id:=sw_police.bp09_complete_asset_reservation(session_id,principal_id,'TEST-BP30',0,
    'TEST-RESERVATION-01','fulfilled','Vehicle reservation fulfilled after approved deployment',
    'BP09-TEST-RESERVATION-FULFIL','BP09:TEST:RESERVATION:FULFIL');
  replay_id:=sw_police.bp09_complete_asset_reservation(session_id,principal_id,'TEST-BP30',0,
    'TEST-RESERVATION-01','fulfilled','Vehicle reservation fulfilled after approved deployment',
    'BP09-TEST-RESERVATION-FULFIL','BP09:TEST:RESERVATION:FULFIL');
  IF event_id<>replay_id THEN RAISE EXCEPTION 'reservation fulfilment replay was not idempotent'; END IF;

  event_id:=sw_police.bp09_issue_external_loan(session_id,principal_id,'TEST-BP30',0,
    'TEST-LOAN-01','TEST-VEHICLE-01','Partner Police Service','partner-ops-contact',10,
    'Temporary inter-agency vehicle loan approved','BP09-TEST-LOAN-ISSUE','BP09:TEST:LOAN:ISSUE');
  replay_id:=sw_police.bp09_issue_external_loan(session_id,principal_id,'TEST-BP30',0,
    'TEST-LOAN-01','TEST-VEHICLE-01','Partner Police Service','partner-ops-contact',10,
    'Temporary inter-agency vehicle loan approved','BP09-TEST-LOAN-ISSUE','BP09:TEST:LOAN:ISSUE');
  IF event_id<>replay_id THEN RAISE EXCEPTION 'external loan issue replay was not idempotent'; END IF;
  IF (SELECT overdue FROM sw_police.resource_asset_external_loan_status WHERE loan_id='TEST-LOAN-01')
     OR (SELECT vehicle_resource_ready FROM sw_police.resource_vehicle_readiness WHERE asset_id='TEST-VEHICLE-01') THEN
    RAISE EXCEPTION 'external loan did not remove vehicle from ready fleet';
  END IF;
  PERFORM sw_police.bp09_escalate_external_loan(session_id,principal_id,'TEST-BP30',0,
    'TEST-LOAN-ESCALATION-01','TEST-LOAN-01','reminder',
    'Pre-due reminder sent to the partner agency for the temporary vehicle loan',
    'BP09:TEST:EVIDENCE:LOAN-REMINDER','BP09-TEST-LOAN-REMINDER','BP09:TEST:LOAN:REMINDER');
  BEGIN
    PERFORM sw_police.bp09_escalate_external_loan(session_id,principal_id,'TEST-BP30',0,
      'TEST-LOAN-ESCALATION-02','TEST-LOAN-01','overdue_notice',
      'Attempted overdue notice before the contractual due tick',
      'BP09:TEST:EVIDENCE:LOAN-OVERDUE','BP09-TEST-LOAN-OVERDUE-BLOCK','BP09:TEST:LOAN:OVERDUE:BLOCK');
    RAISE EXCEPTION 'expected premature external-loan overdue escalation rejection';
  EXCEPTION WHEN raise_exception THEN
    IF position('cannot occur before the contractual due tick' IN SQLERRM)=0 THEN RAISE; END IF;
  END;
  IF (SELECT latest_escalation_level FROM sw_police.resource_asset_external_loan_escalation_status
      WHERE loan_id='TEST-LOAN-01')<>'reminder' THEN
    RAISE EXCEPTION 'external-loan reminder escalation did not appear in status';
  END IF;
  post_repair_inspection_id:=sw_police.bp09_record_asset_inspection(session_id,principal_id,'TEST-BP30',0,
    'TEST-VEHICLE-01','post_incident','passed','BP09-POST-LOAN-V1',
    'Vehicle returned without damage; post-loan inspection passed',20,
    'Post-loan vehicle inspection passed','BP09-TEST-POST-LOAN','BP09:TEST:ASSET:POST-LOAN');
  event_id:=sw_police.bp09_return_external_loan(session_id,principal_id,'TEST-BP30',0,
    'TEST-LOAN-01',post_repair_inspection_id,'External loan returned and independently inspected',
    'BP09-TEST-LOAN-RETURN','BP09:TEST:LOAN:RETURN');
  replay_id:=sw_police.bp09_return_external_loan(session_id,principal_id,'TEST-BP30',0,
    'TEST-LOAN-01',post_repair_inspection_id,'External loan returned and independently inspected',
    'BP09-TEST-LOAN-RETURN','BP09:TEST:LOAN:RETURN');
  IF event_id<>replay_id THEN RAISE EXCEPTION 'external loan return replay was not idempotent'; END IF;
  IF (SELECT loan_state FROM sw_police.resource_asset_external_loan WHERE loan_id='TEST-LOAN-01')<>'returned'
     OR NOT (SELECT vehicle_resource_ready FROM sw_police.resource_vehicle_readiness WHERE asset_id='TEST-VEHICLE-01') THEN
    RAISE EXCEPTION 'vehicle was not safely returned to the fleet after post-loan inspection';
  END IF;

  PERFORM sw_police.bp09_divert_asset(session_id,principal_id,'TEST-BP30',0,
    'TEST-DIVERSION-01','TEST-VEHICLE-01','TEST-VEHICLE-UNIT','TEST-UNIT',10,
    'Emergency patrol coverage diversion approved between units',
    'BP09:TEST:EVIDENCE:DIVERSION','BP09-TEST-DIVERSION','BP09:TEST:DIVERSION');
  IF (SELECT effective_unit_id FROM sw_police.resource_asset_effective_assignment
       WHERE asset_id='TEST-VEHICLE-01')<>'TEST-UNIT'
     OR (SELECT owning_unit_id FROM sw_police.resource_asset_effective_assignment
       WHERE asset_id='TEST-VEHICLE-01')<>'TEST-VEHICLE-UNIT' THEN
    RAISE EXCEPTION 'BP09 temporary diversion changed ownership or failed to change effective assignment';
  END IF;
  PERFORM sw_police.bp09_return_diverted_asset(session_id,principal_id,'TEST-BP30',0,
    'TEST-DIVERSION-01','Emergency coverage completed and vehicle returned to owning unit',
    'BP09:TEST:EVIDENCE:DIVERSION-RETURN','BP09-TEST-DIVERSION-RETURN','BP09:TEST:DIVERSION:RETURN');
  IF (SELECT effective_unit_id FROM sw_police.resource_asset_effective_assignment
       WHERE asset_id='TEST-VEHICLE-01')<>'TEST-VEHICLE-UNIT'
     OR (SELECT diversion_state FROM sw_police.resource_asset_diversion
       WHERE diversion_id='TEST-DIVERSION-01')<>'returned' THEN
    RAISE EXCEPTION 'BP09 diversion return did not restore the owning unit assignment';
  END IF;

  PERFORM sw_police.bp09_register_facility(session_id,principal_id,'TEST-BP30',0,
    'TEST-FACILITY-01','TEST-GARAGE-01','Central Test Garage','vehicle_garage',
    'Central Garage','TEST-OWNER-COMPONENT',1,
    'BP09-TEST-FACILITY-REGISTER','BP09:TEST:FACILITY:REGISTER');
  event_id:=sw_police.bp09_record_facility_operation(session_id,principal_id,'TEST-BP30',0,
    'TEST-FACILITY-01','enter','TEST-FACILITY-USE-01',
    '00000000-0000-4000-8000-000000000003','TEST-UNIT','Approved equipment inspection',
    'Officer entered the authorised garage workspace',
    'BP09-TEST-FACILITY-ENTER','BP09:TEST:FACILITY:ENTER');
  replay_id:=sw_police.bp09_record_facility_operation(session_id,principal_id,'TEST-BP30',0,
    'TEST-FACILITY-01','enter','TEST-FACILITY-USE-01',
    '00000000-0000-4000-8000-000000000003','TEST-UNIT','Approved equipment inspection',
    'Officer entered the authorised garage workspace',
    'BP09-TEST-FACILITY-ENTER','BP09:TEST:FACILITY:ENTER');
  IF event_id<>replay_id THEN RAISE EXCEPTION 'facility entry replay was not idempotent'; END IF;
  IF (SELECT capacity_remaining FROM sw_police.resource_facility_readiness WHERE facility_id='TEST-FACILITY-01')<>0
     OR (SELECT facility_ready FROM sw_police.resource_facility_readiness WHERE facility_id='TEST-FACILITY-01') THEN
    RAISE EXCEPTION 'facility capacity did not reflect active use';
  END IF;
  BEGIN
    PERFORM sw_police.bp09_record_facility_operation(session_id,principal_id,'TEST-BP30',0,
      'TEST-FACILITY-01','enter','TEST-FACILITY-USE-02',
      '00000000-0000-4000-8000-000000000003','TEST-UNIT','Second garage task',
      'Attempted use beyond approved facility capacity',
      'BP09-TEST-FACILITY-OVER-CAPACITY','BP09:TEST:FACILITY:OVER-CAPACITY');
    RAISE EXCEPTION 'expected facility capacity rejection';
  EXCEPTION WHEN raise_exception THEN
    IF position('facility is at its approved capacity' IN SQLERRM)=0 THEN RAISE; END IF;
  END;
  PERFORM sw_police.bp09_record_facility_operation(session_id,principal_id,'TEST-BP30',0,
    'TEST-FACILITY-01','exit','TEST-FACILITY-USE-01',NULL,NULL,NULL,
    'Officer completed authorised garage work and exited',
    'BP09-TEST-FACILITY-EXIT','BP09:TEST:FACILITY:EXIT');
  PERFORM sw_police.bp09_record_facility_operation(session_id,principal_id,'TEST-BP30',0,
    'TEST-FACILITY-01','maintenance',NULL,NULL,NULL,NULL,
    'Garage closed for scheduled maintenance',
    'BP09-TEST-FACILITY-MAINTENANCE','BP09:TEST:FACILITY:MAINTENANCE');
  IF (SELECT facility_ready FROM sw_police.resource_facility_readiness WHERE facility_id='TEST-FACILITY-01') THEN
    RAISE EXCEPTION 'facility in maintenance was incorrectly marked ready';
  END IF;
  PERFORM sw_police.bp09_record_facility_operation(session_id,principal_id,'TEST-BP30',0,
    'TEST-FACILITY-01','restore',NULL,NULL,NULL,NULL,
    'Garage maintenance completed and facility restored',
    'BP09-TEST-FACILITY-RESTORE','BP09:TEST:FACILITY:RESTORE');
  IF NOT (SELECT facility_ready FROM sw_police.resource_facility_readiness WHERE facility_id='TEST-FACILITY-01') THEN
    RAISE EXCEPTION 'facility readiness did not recover after maintenance';
  END IF;

  PERFORM sw_police.bp09_record_resource_exception(session_id,principal_id,'TEST-BP30',0,
    'TEST-EXCEPTION-01','TEST-ASSET-01','loss',
    'Asset reported missing after a controlled stores reconciliation',
    'EVIDENCE-LOSS-01','BP09-TEST-EXCEPTION-LOSS','BP09:TEST:EXCEPTION:LOSS');
  PERFORM sw_police.bp09_record_resource_exception(session_id,principal_id,'TEST-BP30',0,
    'TEST-EXCEPTION-01','TEST-ASSET-01','recovery',
    'Asset recovered and secured for engineering assessment',
    'EVIDENCE-RECOVERY-01','BP09-TEST-EXCEPTION-RECOVERY','BP09:TEST:EXCEPTION:RECOVERY');
  PERFORM sw_police.bp09_record_resource_exception(session_id,principal_id,'TEST-BP30',0,
    'TEST-EXCEPTION-01','TEST-ASSET-01','write_off',
    'Engineering assessment confirms asset is beyond economical repair',
    'EVIDENCE-WRITEOFF-01','BP09-TEST-EXCEPTION-WRITEOFF','BP09:TEST:EXCEPTION:WRITEOFF');
  BEGIN
    PERFORM sw_police.bp09_record_resource_exception(session_id,principal_id,'TEST-BP30',0,
      'TEST-EXCEPTION-01','TEST-ASSET-01','disposal',
      'Written-off asset disposed under the approved disposal certificate',
      'EVIDENCE-DISPOSAL-BLOCKED','BP09-TEST-EXCEPTION-DISPOSAL-BLOCKED','BP09:TEST:EXCEPTION:DISPOSAL:BLOCKED');
    RAISE EXCEPTION 'expected data sanitisation disposal gate';
  EXCEPTION WHEN raise_exception THEN
    IF position('requires passed sanitisation after write-off' IN SQLERRM)=0 THEN RAISE; END IF;
  END;
  PERFORM sw_police.bp09_record_data_sanitization(session_id,principal_id,'TEST-BP30',0,
    'TEST-SANITIZATION-01','TEST-ASSET-01','TEST-SANITIZATION-STANDARD-V1',
    'secure-erase-procedure-v1','passed','EVIDENCE-SANITIZATION-01',
    'Approved sanitisation completed and independently evidenced',
    'BP09-TEST-SANITIZATION','BP09:TEST:SANITIZATION');
  PERFORM sw_police.bp09_record_resource_exception(session_id,principal_id,'TEST-BP30',0,
    'TEST-EXCEPTION-01','TEST-ASSET-01','disposal',
    'Written-off asset disposed under the approved disposal certificate',
    'EVIDENCE-DISPOSAL-01','BP09-TEST-EXCEPTION-DISPOSAL','BP09:TEST:EXCEPTION:DISPOSAL');
  IF (SELECT lifecycle_state FROM sw_police.resource_asset WHERE asset_id='TEST-ASSET-01')<>'disposed'
     OR (SELECT count(*) FROM sw_police.resource_disposition WHERE asset_id='TEST-ASSET-01')<>2 THEN
    RAISE EXCEPTION 'BP09 asset write-off and disposal lifecycle did not reconcile';
  END IF;

  event_id:=sw_police.bp09_grant_digital_entitlement(session_id,principal_id,'TEST-BP30',0,
    'TEST-ENTITLEMENT-01','secure_system_access',
    '00000000-0000-4000-8000-000000000003',100,2,
    'Temporary secure system access approved for the assigned officer',
    'BP09-TEST-ENTITLEMENT-GRANT','BP09:TEST:ENTITLEMENT:GRANT');
  replay_id:=sw_police.bp09_grant_digital_entitlement(session_id,principal_id,'TEST-BP30',0,
    'TEST-ENTITLEMENT-01','secure_system_access',
    '00000000-0000-4000-8000-000000000003',100,2,
    'Temporary secure system access approved for the assigned officer',
    'BP09-TEST-ENTITLEMENT-GRANT','BP09:TEST:ENTITLEMENT:GRANT');
  IF event_id<>replay_id THEN RAISE EXCEPTION 'digital entitlement grant replay was not idempotent'; END IF;
  event_id:=sw_police.bp09_consume_digital_entitlement(session_id,principal_id,'TEST-BP30',0,
    'TEST-ENTITLEMENT-01','Officer used the approved secure system access',
    'BP09-TEST-ENTITLEMENT-CONSUME-1','BP09:TEST:ENTITLEMENT:CONSUME:1');
  replay_id:=sw_police.bp09_consume_digital_entitlement(session_id,principal_id,'TEST-BP30',0,
    'TEST-ENTITLEMENT-01','Officer used the approved secure system access',
    'BP09-TEST-ENTITLEMENT-CONSUME-1','BP09:TEST:ENTITLEMENT:CONSUME:1');
  IF event_id<>replay_id THEN RAISE EXCEPTION 'digital entitlement consumption replay was not idempotent'; END IF;
  PERFORM sw_police.bp09_consume_digital_entitlement(session_id,principal_id,'TEST-BP30',0,
    'TEST-ENTITLEMENT-01','Officer used the second approved secure system access',
    'BP09-TEST-ENTITLEMENT-CONSUME-2','BP09:TEST:ENTITLEMENT:CONSUME:2');
  BEGIN
    PERFORM sw_police.bp09_consume_digital_entitlement(session_id,principal_id,'TEST-BP30',0,
      'TEST-ENTITLEMENT-01','Attempt to exceed the approved entitlement use limit',
      'BP09-TEST-ENTITLEMENT-CONSUME-3','BP09:TEST:ENTITLEMENT:CONSUME:3');
    RAISE EXCEPTION 'expected digital entitlement exhaustion rejection';
  EXCEPTION WHEN raise_exception THEN
    IF position('expired, revoked or exhausted' IN SQLERRM)=0 THEN RAISE; END IF;
  END;
  IF (SELECT entitlement_state FROM sw_police.resource_digital_entitlement WHERE entitlement_id='TEST-ENTITLEMENT-01')<>'exhausted'
     OR (SELECT uses_remaining FROM sw_police.resource_digital_entitlement WHERE entitlement_id='TEST-ENTITLEMENT-01')<>0
     OR (SELECT entitlement_usable FROM sw_police.resource_digital_entitlement_status WHERE entitlement_id='TEST-ENTITLEMENT-01') THEN
    RAISE EXCEPTION 'digital entitlement finite-use state did not reconcile';
  END IF;

  PERFORM sw_police.bp09_register_digital_resource(session_id,principal_id,'TEST-BP30',0,
    'TEST-DIGITAL-01','TEST-LICENSE','Test Police Software Seat','software_license',
    'Test Software Provider','seat',1,true,'restricted','manual',
    'BP09-TEST-DIGITAL-REGISTER','BP09:TEST:DIGITAL:REGISTER');
  PERFORM sw_police.bp09_change_digital_entitlement(session_id,principal_id,'TEST-BP30',0,
    'TEST-ENTITLEMENT-01','TEST-DIGITAL-01','TEST-LICENSE-SEAT-01',
    'officer','officer:1001','police-command-console','grant',0,100,
    'Approved software seat for test officer','BP09-TEST-DIGITAL-GRANT','BP09:TEST:DIGITAL:GRANT');
  IF NOT sw_police.digital_entitlement_allows('TEST-LICENSE','officer','officer:1001',
      'police-command-console',0)
     OR (SELECT remaining_capacity FROM sw_police.digital_resource_capacity_status
         WHERE digital_resource_id='TEST-DIGITAL-01')<>0 THEN
    RAISE EXCEPTION 'BP09 digital entitlement grant did not reserve capacity or pass exact-scope check';
  END IF;
  PERFORM sw_police.bp09_change_digital_entitlement(session_id,principal_id,'TEST-BP30',0,
    'TEST-ENTITLEMENT-01','TEST-DIGITAL-01','TEST-LICENSE-SEAT-01',
    'officer','officer:1001','police-command-console','suspend',0,100,
    'Temporarily suspend the assigned software seat','BP09-TEST-DIGITAL-SUSPEND','BP09:TEST:DIGITAL:SUSPEND');
  IF sw_police.digital_entitlement_allows('TEST-LICENSE','officer','officer:1001',
      'police-command-console',0) THEN
    RAISE EXCEPTION 'BP09 suspended entitlement was incorrectly authorised';
  END IF;
  PERFORM sw_police.bp09_change_digital_entitlement(session_id,principal_id,'TEST-BP30',0,
    'TEST-ENTITLEMENT-01','TEST-DIGITAL-01','TEST-LICENSE-SEAT-01',
    'officer','officer:1001','police-command-console','reinstate',0,100,
    'Reinstate the approved software seat','BP09-TEST-DIGITAL-REINSTATE','BP09:TEST:DIGITAL:REINSTATE');
  PERFORM sw_police.bp09_change_digital_entitlement(session_id,principal_id,'TEST-BP30',0,
    'TEST-ENTITLEMENT-01','TEST-DIGITAL-01','TEST-LICENSE-SEAT-01',
    'officer','officer:1001','police-command-console','revoke',0,100,
    'Revoke the software seat after assignment ends','BP09-TEST-DIGITAL-REVOKE','BP09:TEST:DIGITAL:REVOKE');
  IF sw_police.digital_entitlement_allows('TEST-LICENSE','officer','officer:1001',
      'police-command-console',0)
     OR (SELECT entitlement_state FROM sw_police.digital_entitlement WHERE entitlement_id='TEST-ENTITLEMENT-01')<>'revoked' THEN
    RAISE EXCEPTION 'BP09 revoked entitlement remained authorised';
  END IF;

  PERFORM sw_police.bp09_stage_asset_receipt(session_id,principal_id,'TEST-BP30',0,
    'TEST-RECEIPT-01','TEST-RECEIPT-ASSET','TEST-RADIO','TEST-RECEIPT-TAG',
    'TEST-OWNER-COMPONENT','SWPS-CENTRAL-STORE','good','Test Radio Supplier','TEST-PO-01',
    'Physical radio receipt staged pending inspection','BP09-TEST-RECEIPT-STAGE','BP09:TEST:RECEIPT:STAGE');
  PERFORM sw_police.bp09_record_asset_receipt_inspection(session_id,principal_id,'TEST-BP30',0,
    'TEST-RECEIPT-INSPECTION-01','TEST-RECEIPT-01','passed','BP09:TEST:EVIDENCE:RECEIPT-PASS',
    'inspector:1001','Serial, condition and model identity checked and passed',
    'BP09-TEST-RECEIPT-INSPECTION','BP09:TEST:RECEIPT:INSPECTION');
  event_id:=sw_police.bp09_accept_asset_receipt(session_id,principal_id,'TEST-BP30',0,
    'TEST-RECEIPT-01','TEST-RECEIPT-INSPECTION-01',
    'Accepted after evidence-backed inspection','BP09-TEST-RECEIPT-ACCEPT','BP09:TEST:RECEIPT:ACCEPT');
  replay_id:=sw_police.bp09_accept_asset_receipt(session_id,principal_id,'TEST-BP30',0,
    'TEST-RECEIPT-01','TEST-RECEIPT-INSPECTION-01',
    'Accepted after evidence-backed inspection','BP09-TEST-RECEIPT-ACCEPT','BP09:TEST:RECEIPT:ACCEPT');
  IF event_id<>replay_id OR NOT EXISTS(SELECT 1 FROM sw_police.resource_asset
      WHERE asset_id='TEST-RECEIPT-ASSET' AND lifecycle_state='registered') THEN
    RAISE EXCEPTION 'BP09 accepted receipt did not register the serialized asset idempotently';
  END IF;
  PERFORM sw_police.bp09_stage_asset_receipt(session_id,principal_id,'TEST-BP30',0,
    'TEST-RECEIPT-02','TEST-REJECTED-ASSET','TEST-RADIO','TEST-REJECTED-TAG',
    'TEST-OWNER-COMPONENT','SWPS-CENTRAL-STORE','poor','Test Radio Supplier','TEST-PO-02',
    'Second radio receipt staged with a condition discrepancy','BP09-TEST-RECEIPT-STAGE-2','BP09:TEST:RECEIPT:STAGE:2');
  PERFORM sw_police.bp09_record_asset_receipt_inspection(session_id,principal_id,'TEST-BP30',0,
    'TEST-RECEIPT-INSPECTION-02','TEST-RECEIPT-02','failed','BP09:TEST:EVIDENCE:RECEIPT-FAIL',
    'inspector:1001','Serial identity and physical condition failed inspection',
    'BP09-TEST-RECEIPT-INSPECTION-2','BP09:TEST:RECEIPT:INSPECTION:2');
  event_id:=sw_police.bp09_reject_asset_receipt(session_id,principal_id,'TEST-BP30',0,
    'TEST-RECEIPT-02','TEST-RECEIPT-INSPECTION-02',
    'Rejected after failed inspection','BP09-TEST-RECEIPT-REJECT','BP09:TEST:RECEIPT:REJECT');
  replay_id:=sw_police.bp09_reject_asset_receipt(session_id,principal_id,'TEST-BP30',0,
    'TEST-RECEIPT-02','TEST-RECEIPT-INSPECTION-02',
    'Rejected after failed inspection','BP09-TEST-RECEIPT-REJECT','BP09:TEST:RECEIPT:REJECT');
  IF event_id<>replay_id OR EXISTS(SELECT 1 FROM sw_police.resource_asset WHERE asset_id='TEST-REJECTED-ASSET')
     OR (SELECT receipt_state FROM sw_police.resource_asset_receipt WHERE receipt_id='TEST-RECEIPT-02')<>'rejected' THEN
    RAISE EXCEPTION 'BP09 rejected receipt incorrectly entered the asset register';
  END IF;

  SELECT * INTO STRICT ready FROM sw_police.unit_resource_readiness_projection WHERE unit_id='TEST-UNIT';
  IF ready.resources_ready OR ready.satisfied_requirements<>0 THEN
    RAISE EXCEPTION 'BP09 readiness did not degrade after resource release';
  END IF;
  SELECT * INTO STRICT inventory FROM sw_police.unit_resource_inventory
    WHERE unit_id='TEST-UNIT' AND resource_model_id='TEST-RADIO';
  IF inventory.allocated_quantity<>0 OR inventory.serviceable_quantity<>0 THEN
    RAISE EXCEPTION 'BP09 inventory did not clear released allocation';
  END IF;

  BEGIN
    PERFORM sw_police.bp09_register_category(NULL,principal_id,'TEST-BP30',0,
      'DENIED','Denied','Must not be inserted','BP09-TEST-DENIED');
    RAISE EXCEPTION 'expected BP42 missing-session rejection';
  EXCEPTION WHEN raise_exception THEN
    IF position('active verified officer session' IN SQLERRM)=0 THEN RAISE; END IF;
  END;
END
$lifecycle$;
RESET ROLE;

DO $verification$
BEGIN
  IF (SELECT count(*) FROM sw_police.resource_category)<>2
     OR (SELECT count(*) FROM sw_police.resource_model)<>2
     OR (SELECT count(*) FROM sw_police.unit_resource_requirement)<>2
     OR (SELECT count(*) FROM sw_police.resource_asset)<>3
     OR (SELECT count(*) FROM sw_police.resource_allocation WHERE status='released')<>1 THEN
    RAISE EXCEPTION 'BP09 lifecycle writer row counts do not reconcile: categories %, models %, requirements %, assets %, released allocations %',
      (SELECT count(*) FROM sw_police.resource_category),
      (SELECT count(*) FROM sw_police.resource_model),
      (SELECT count(*) FROM sw_police.unit_resource_requirement),
      (SELECT count(*) FROM sw_police.resource_asset),
      (SELECT count(*) FROM sw_police.resource_allocation WHERE status='released');
  END IF;
  IF (SELECT count(*) FROM sw_core.simulation_event WHERE source_ref LIKE 'BP09-TEST-%')<>89 THEN
    RAISE EXCEPTION 'BP09 canonical event count mismatch: expected 89, actual %', (SELECT count(*) FROM sw_core.simulation_event WHERE source_ref LIKE 'BP09-TEST-%');
  END IF;
  RAISE NOTICE 'BP09 diagnostic counts: asset_events %, allocation_events %, custody_events %, inspections %, defects %, defect_events %, work_orders %, work_order_events %, calibration_requirements %, calibrations %, vehicle_profiles %, vehicle_events %, stock_lots %, stock_events %, recalls %, recall_events %, stock_lot_events %, reservations %, reservation_events %, external_loans %, external_loan_events %, facility_profiles %, facility_uses %, facility_events %, exception_cases %, exception_events %, dispositions %, digital_catalogues %, digital_entitlements %, digital_entitlement_events %, finite_entitlements %, finite_entitlement_events %',
    (SELECT count(*) FROM sw_police.resource_asset_event),
    (SELECT count(*) FROM sw_police.resource_allocation_event),
    (SELECT count(*) FROM sw_police.resource_asset_custody_event),
    (SELECT count(*) FROM sw_police.resource_asset_inspection),
    (SELECT count(*) FROM sw_police.resource_asset_defect),
    (SELECT count(*) FROM sw_police.resource_asset_defect_event),
    (SELECT count(*) FROM sw_police.resource_work_order),
    (SELECT count(*) FROM sw_police.resource_work_order_event),
    (SELECT count(*) FROM sw_police.resource_calibration_requirement),
    (SELECT count(*) FROM sw_police.resource_asset_calibration),
    (SELECT count(*) FROM sw_police.resource_vehicle_profile),
    (SELECT count(*) FROM sw_police.resource_vehicle_operation_event),
    (SELECT count(*) FROM sw_police.resource_stock_lot),
    (SELECT count(*) FROM sw_police.resource_stock_event),
    (SELECT count(*) FROM sw_police.resource_recall),
    (SELECT count(*) FROM sw_police.resource_recall_event),
    (SELECT count(*) FROM sw_police.resource_stock_lot_event),
    (SELECT count(*) FROM sw_police.resource_asset_reservation),
    (SELECT count(*) FROM sw_police.resource_asset_reservation_event),
    (SELECT count(*) FROM sw_police.resource_asset_external_loan),
    (SELECT count(*) FROM sw_police.resource_asset_external_loan_event),
    (SELECT count(*) FROM sw_police.resource_facility_profile),
    (SELECT count(*) FROM sw_police.resource_facility_use),
    (SELECT count(*) FROM sw_police.resource_facility_event),
    (SELECT count(*) FROM sw_police.resource_exception_case),
    (SELECT count(*) FROM sw_police.resource_exception_event),
    (SELECT count(*) FROM sw_police.resource_disposition),
    (SELECT count(*) FROM sw_police.digital_resource_catalog),
    (SELECT count(*) FROM sw_police.digital_entitlement),
    (SELECT count(*) FROM sw_police.digital_entitlement_event),
    (SELECT count(*) FROM sw_police.resource_digital_entitlement),
    (SELECT count(*) FROM sw_police.resource_digital_entitlement_event);
  IF (SELECT count(*) FROM sw_police.resource_asset_event)<>24
     OR (SELECT count(*) FROM sw_police.resource_allocation_event)<>3
     OR (SELECT count(*) FROM sw_police.resource_asset_custody_event)<>2
     OR (SELECT count(*) FROM sw_police.resource_asset_inspection)<>3
     OR (SELECT count(*) FROM sw_police.resource_asset_defect)<>1
     OR (SELECT count(*) FROM sw_police.resource_asset_defect_event)<>3
     OR (SELECT count(*) FROM sw_police.resource_work_order)<>1
     OR (SELECT count(*) FROM sw_police.resource_work_order_event)<>4
     OR (SELECT count(*) FROM sw_police.resource_asset_defect_status WHERE defect_state='resolved')<>1
     OR (SELECT count(*) FROM sw_police.resource_calibration_requirement)<>1
     OR (SELECT count(*) FROM sw_police.resource_asset_calibration)<>1
     OR NOT (SELECT calibration_current FROM sw_police.resource_asset_calibration_status WHERE asset_id='TEST-ASSET-01')
     OR (SELECT count(*) FROM sw_police.resource_vehicle_profile)<>1
     OR (SELECT count(*) FROM sw_police.resource_vehicle_operation_event)<>6
     OR (SELECT count(*) FROM sw_police.resource_stock_item)<>2
     OR (SELECT count(*) FROM sw_police.resource_stock_lot)<>3
     OR (SELECT count(*) FROM sw_police.resource_stock_event)<>8
     OR (SELECT count(*) FROM sw_police.resource_recall)<>2
     OR (SELECT count(*) FROM sw_police.resource_recall_event)<>4
     OR (SELECT count(*) FROM sw_police.resource_stock_lot_event)<>6
     OR (SELECT count(*) FROM sw_police.resource_asset_reservation)<>1
     OR (SELECT count(*) FROM sw_police.resource_asset_reservation_event)<>2
     OR (SELECT count(*) FROM sw_police.resource_asset_external_loan)<>1
     OR (SELECT count(*) FROM sw_police.resource_asset_external_loan_event)<>2
     OR (SELECT count(*) FROM sw_police.resource_asset_inspection)<>3
     OR (SELECT count(*) FROM sw_police.resource_facility_profile)<>1
     OR (SELECT count(*) FROM sw_police.resource_facility_use)<>1
     OR (SELECT count(*) FROM sw_police.resource_facility_event)<>5
     OR (SELECT count(*) FROM sw_police.resource_exception_case)<>1
     OR (SELECT count(*) FROM sw_police.resource_exception_event)<>4
     OR (SELECT count(*) FROM sw_police.resource_disposition)<>2
     OR (SELECT count(*) FROM sw_police.digital_resource_catalog)<>1
     OR (SELECT count(*) FROM sw_police.digital_entitlement)<>1
     OR (SELECT count(*) FROM sw_police.digital_entitlement_event)<>4
     OR (SELECT count(*) FROM sw_police.resource_digital_entitlement)<>1
     OR (SELECT count(*) FROM sw_police.resource_digital_entitlement_event)<>3
     OR (SELECT count(*) FROM sw_police.resource_asset_receipt)<>2
     OR (SELECT count(*) FROM sw_police.resource_asset_receipt_inspection)<>2
     OR (SELECT count(*) FROM sw_police.resource_asset_receipt_event)<>6
     OR (SELECT count(*) FROM sw_police.resource_stock_receipt)<>1
     OR (SELECT count(*) FROM sw_police.resource_stock_receipt_inspection)<>1
     OR (SELECT count(*) FROM sw_police.resource_stock_receipt_event)<>3
     OR (SELECT count(*) FROM sw_police.resource_stock_receipt WHERE receipt_state='accepted')<>1
     OR (SELECT count(*) FROM sw_police.resource_stock_request)<>3
     OR (SELECT count(*) FROM sw_police.resource_stock_request_line)<>3
     OR (SELECT count(*) FROM sw_police.resource_stock_request_commitment)<>2
     OR (SELECT count(*) FROM sw_police.resource_stock_request_event)<>11
     OR (SELECT count(*) FROM sw_police.resource_stock_request_status WHERE request_state='fulfilled')<>1
     OR (SELECT count(*) FROM sw_police.resource_stock_request_status WHERE request_state='cancelled')<>1
     OR (SELECT count(*) FROM sw_police.resource_stock_request_status WHERE request_state='open')<>1
     OR (SELECT count(*) FROM sw_police.resource_stock_request_substitute_approval)<>1
     OR (SELECT count(*) FROM sw_police.resource_stock_item)<>2
     OR (SELECT count(*) FROM sw_police.resource_stocktake)<>1
     OR (SELECT count(*) FROM sw_police.resource_stocktake_event)<>3
     OR (SELECT count(*) FROM sw_police.resource_asset_diversion)<>1
     OR (SELECT count(*) FROM sw_police.resource_asset_diversion_event)<>2
     OR (SELECT count(*) FROM sw_police.resource_asset_external_loan_escalation)<>1
     OR (SELECT count(*) FROM sw_police.resource_asset_receipt WHERE receipt_state='accepted')<>1
     OR (SELECT count(*) FROM sw_police.resource_asset_receipt WHERE receipt_state='rejected')<>1 THEN
    RAISE EXCEPTION 'BP09 lifecycle history mismatch: asset_receipts %, asset_receipt_inspections %, asset_receipt_events %, stock_receipts %, stock_receipt_inspections %, stock_receipt_events %, stock_requests %, request_lines %, commitments %, request_events %, stock_items %, stocktakes %, stocktake_events %, diversions %, diversion_events %, loan_escalations %',
      (SELECT count(*) FROM sw_police.resource_asset_receipt),
      (SELECT count(*) FROM sw_police.resource_asset_receipt_inspection),
      (SELECT count(*) FROM sw_police.resource_asset_receipt_event),
      (SELECT count(*) FROM sw_police.resource_stock_receipt),
      (SELECT count(*) FROM sw_police.resource_stock_receipt_inspection),
      (SELECT count(*) FROM sw_police.resource_stock_receipt_event),
      (SELECT count(*) FROM sw_police.resource_stock_request),
      (SELECT count(*) FROM sw_police.resource_stock_request_line),
      (SELECT count(*) FROM sw_police.resource_stock_request_commitment),
      (SELECT count(*) FROM sw_police.resource_stock_request_event),
      (SELECT count(*) FROM sw_police.resource_stock_item),
      (SELECT count(*) FROM sw_police.resource_stocktake),
      (SELECT count(*) FROM sw_police.resource_stocktake_event),
      (SELECT count(*) FROM sw_police.resource_asset_diversion),
      (SELECT count(*) FROM sw_police.resource_asset_diversion_event),
      (SELECT count(*) FROM sw_police.resource_asset_external_loan_escalation);
  END IF;
  IF (SELECT count(*) FROM sw_police.resource_asset_custody WHERE returned_tick IS NOT NULL)<>1 THEN
    RAISE EXCEPTION 'BP09 officer custody did not close after return';
  END IF;
  IF (SELECT count(*) FROM sw_police.unit_resource_readiness)<>0 THEN
    RAISE EXCEPTION 'BP09 mutated the BP08-owned attestation table';
  END IF;
  IF NOT has_table_privilege('sw_game_command','sw_police.resource_asset_reservation','SELECT')
     OR has_table_privilege('sw_game_command','sw_police.resource_asset_reservation','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.resource_asset_reservation','UPDATE')
     OR has_table_privilege('sw_game_command','sw_police.resource_asset_reservation','DELETE')
     OR has_table_privilege('sw_game_command','sw_police.resource_asset_inspection','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.resource_asset_inspection','UPDATE')
     OR has_table_privilege('sw_game_command','sw_police.resource_asset_defect','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.resource_asset_defect','UPDATE')
     OR has_table_privilege('sw_game_command','sw_police.resource_asset','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.resource_asset','UPDATE')
     OR has_table_privilege('sw_game_command','sw_police.resource_allocation','UPDATE')
     OR has_table_privilege('sw_game_command','sw_police.resource_asset_custody','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.resource_asset_custody','UPDATE')
     OR has_function_privilege('sw_game_command','sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)','EXECUTE') THEN
    RAISE EXCEPTION 'BP09 game-role least-privilege boundary is incorrect';
  END IF;
  IF NOT has_function_privilege('sw_game_command',
    'sw_police.bp09_read_asset_reservations(text[])','EXECUTE')
     OR has_function_privilege('sw_game_readonly',
    'sw_police.bp09_read_asset_reservations(text[])','EXECUTE') THEN
    RAISE EXCEPTION 'BP09 reservation read-lock function grant is incorrect';
  END IF;
  IF NOT has_function_privilege('sw_game_command',
    'sw_police.bp09_register_asset(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
    'sw_police.bp09_release_allocation(uuid,uuid,text,bigint,text,text,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'BP09 public writer functions are not executable by game command';
  END IF;
  BEGIN
    UPDATE sw_police.resource_asset_event SET reason='tampered' WHERE source_ref='BP09-TEST-ASSET';
    RAISE EXCEPTION 'expected asset-event update rejection';
  EXCEPTION WHEN raise_exception THEN
    IF position('append-only' IN SQLERRM)=0 THEN RAISE; END IF;
  END;
  BEGIN
    DELETE FROM sw_police.resource_allocation_event WHERE source_ref='BP09-TEST-RELEASE';
    RAISE EXCEPTION 'expected allocation-event delete rejection';
  EXCEPTION WHEN raise_exception THEN
    IF position('append-only' IN SQLERRM)=0 THEN RAISE; END IF;
  END;
  BEGIN
    UPDATE sw_police.resource_stock_event SET reason='tampered'
      WHERE source_ref='BP09-TEST-STOCK-ISSUE';
    RAISE EXCEPTION 'expected stock event update rejection';
  EXCEPTION WHEN raise_exception THEN
    IF position('append-only' IN SQLERRM)=0 THEN RAISE; END IF;
  END;
  BEGIN
    UPDATE sw_police.resource_asset_inspection SET findings='tampered'
      WHERE source_ref='BP09-TEST-INSPECTION';
    RAISE EXCEPTION 'expected inspection update rejection';
  EXCEPTION WHEN raise_exception THEN
    IF position('append-only' IN SQLERRM)=0 THEN RAISE; END IF;
  END;
  BEGIN
    UPDATE sw_police.resource_asset_defect_event SET reason='tampered'
      WHERE source_ref='BP09-TEST-DEFECT';
    RAISE EXCEPTION 'expected defect-event update rejection';
  EXCEPTION WHEN raise_exception THEN
    IF position('append-only' IN SQLERRM)=0 THEN RAISE; END IF;
  END;
  BEGIN
    UPDATE sw_police.resource_asset_custody_event SET reason='tampered'
      WHERE source_ref='BP09-TEST-ISSUE';
    RAISE EXCEPTION 'expected custody-event update rejection';
  EXCEPTION WHEN raise_exception THEN
    IF position('append-only' IN SQLERRM)=0 THEN RAISE; END IF;
  END;
  BEGIN
    EXECUTE 'TRUNCATE TABLE sw_police.resource_asset_event';
    RAISE EXCEPTION 'expected asset-event truncate rejection';
  EXCEPTION WHEN raise_exception THEN
    IF position('append-only' IN SQLERRM)=0 THEN RAISE; END IF;
  END;
END
$verification$;

DO $done$
BEGIN
  RAISE NOTICE 'BP09 authorized lifecycle writer acceptance passed';
END
$done$;
