-- Disposable acceptance for BP33 civilian requisition proposal 0287.
BEGIN;

INSERT INTO sw_property.business(
  business_id,display_name,sector,primary_activity,status,source_dataset
) VALUES (
  'BP33-REQ-BUS-1','BP33 requisition fixture','RET','retail','active','bp33:disposable-test'
) ON CONFLICT (business_id) DO NOTHING;

DO $bp33$
DECLARE
  v_id text;
  v_status text;
  v_replayed boolean;
  v_count integer;
BEGIN
  SELECT requisition_id,requisition_status,replayed
  INTO v_id,v_status,v_replayed
  FROM sw_hr.open_civilian_requisition(
    'REQ-BP33-TEST-1','BP33-REQ-BUS-1',NULL,NULL,
    'Retail assistant','OCC-RET-001','customer service','entry',
    ARRAY['communication','customer_service','teamwork','food_safety'],
    ARRAY[]::text[],'standard_day',40,10,10,
    'npc-director:main','BP33:disposable-test',
    'generated_fictional_canon','bp33:req:test:1'
  );
  IF v_id<>'REQ-BP33-TEST-1' OR v_status<>'open' OR v_replayed THEN
    RAISE EXCEPTION 'BP33 requisition create did not return a new open requisition';
  END IF;

  SELECT requisition_id,requisition_status,replayed
  INTO v_id,v_status,v_replayed
  FROM sw_hr.open_civilian_requisition(
    'REQ-BP33-TEST-1','BP33-REQ-BUS-1',NULL,NULL,
    'Retail assistant','OCC-RET-001','customer service','entry',
    ARRAY['communication','customer_service','teamwork','food_safety'],
    ARRAY[]::text[],'standard_day',40,10,10,
    'npc-director:main','BP33:disposable-test',
    'generated_fictional_canon','bp33:req:test:1'
  );
  IF v_id<>'REQ-BP33-TEST-1' OR v_status<>'open' OR NOT v_replayed THEN
    RAISE EXCEPTION 'BP33 requisition replay was not idempotent';
  END IF;

  SELECT count(*) INTO v_count FROM sw_hr.civilian_requisition
  WHERE requisition_id='REQ-BP33-TEST-1';
  IF v_count<>1 THEN RAISE EXCEPTION 'BP33 requisition replay created duplicate rows'; END IF;

  IF NOT has_table_privilege('sw_game_command','sw_hr.civilian_requisition','INSERT')
     AND has_table_privilege('sw_game_command','sw_hr.civilian_requisition','SELECT')
     AND has_function_privilege(
       'sw_game_command',
       'sw_hr.open_civilian_requisition(text,text,text,text,text,text,text,text,text[],text[],text,numeric,bigint,bigint,text,text,text,text)',
       'EXECUTE'
     )
     AND NOT has_function_privilege(
       'public',
       'sw_hr.open_civilian_requisition(text,text,text,text,text,text,text,text,text[],text[],text,numeric,bigint,bigint,text,text,text,text)',
       'EXECUTE'
     )
  THEN
    NULL;
  ELSE
    RAISE EXCEPTION 'BP33 requisition permissions are not restricted to the controlled writer';
  END IF;

  BEGIN
    PERFORM * FROM sw_hr.open_civilian_requisition(
      'REQ-BP33-BAD-ACTOR','BP33-REQ-BUS-1',NULL,NULL,
      'Retail assistant','OCC-RET-001','customer service','entry',
      ARRAY['communication','customer_service','teamwork','food_safety'],
      ARRAY[]::text[],'standard_day',40,10,10,
      'player:primary','BP33:disposable-test',
      'generated_fictional_canon','bp33:req:bad-actor'
    );
    RAISE EXCEPTION 'BP33 requisition writer accepted non-Director actor';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='BP33 requisition writer accepted non-Director actor' THEN RAISE; END IF;
  END;
END
$bp33$;

ROLLBACK;
