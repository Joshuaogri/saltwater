-- Disposable acceptance for BP33 civilian requisition proposal 0287.
BEGIN;

UPDATE sw_runtime.state SET state=1,player_present=false WHERE singleton=1;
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
  v_person_id integer;
BEGIN
  v_person_id := sw_people.create_person(
    'BP33','Requisition','bp33:requisition:person','test:bp33','disposable requisition acceptance fixture'
  );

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

  SELECT * INTO v_id,v_status,v_replayed
  FROM sw_hr.start_civilian_employment(
    'BP33-REQ-EMP-1',v_person_id,'BP33-REQ-BUS-1',NULL,NULL,
    'Retail assistant','active',10,10,'BP33:disposable-test',
    'npc-director:main','generated_fictional_canon','bp33:req:employment:1',
    'OCC-RET-001','customer service','entry',
    ARRAY['communication','customer_service','teamwork','food_safety'],
    ARRAY[]::text[],'standard_day',40
  );
  IF v_id<>'BP33-REQ-EMP-1' OR v_status<>'active' OR v_replayed THEN
    RAISE EXCEPTION 'BP33 requisition matching employment fixture failed';
  END IF;

  SELECT requisition_id,requisition_status,replayed
  INTO v_id,v_status,v_replayed
  FROM sw_hr.fill_civilian_requisition(
    'REQ-BP33-TEST-1','BP33-REQ-EMP-1',12,12,
    'npc-director:main','BP33:disposable-test',
    'generated_fictional_canon','bp33:req:fill:1'
  );
  IF v_id<>'REQ-BP33-TEST-1' OR v_status<>'filled' OR v_replayed THEN
    RAISE EXCEPTION 'BP33 requisition fill transition failed';
  END IF;

  SELECT requisition_id,requisition_status,replayed
  INTO v_id,v_status,v_replayed
  FROM sw_hr.fill_civilian_requisition(
    'REQ-BP33-TEST-1','BP33-REQ-EMP-1',12,12,
    'npc-director:main','BP33:disposable-test',
    'generated_fictional_canon','bp33:req:fill:1'
  );
  IF v_status<>'filled' OR NOT v_replayed THEN
    RAISE EXCEPTION 'BP33 requisition fill replay failed';
  END IF;

  INSERT INTO sw_hr.civilian_requisition(
    requisition_id,employer_business_id,role_title,occupation_id,specialisation,
    career_level,skill_ids,qualification_refs,schedule_template_id,weekly_hours,
    opened_tick,recorded_tick,actor_ref,source_ref,evidence_class,idempotency_key
  ) VALUES (
    'REQ-BP33-WITHDRAW-1','BP33-REQ-BUS-1','Store supervisor','OCC-RET-002',
    'store operations','junior',ARRAY['communication'],ARRAY[]::text[],
    'standard_day',40,10,10,'npc-director:main','BP33:disposable-test',
    'generated_fictional_canon','bp33:req:withdraw:open'
  );

  SELECT requisition_id,requisition_status,replayed
  INTO v_id,v_status,v_replayed
  FROM sw_hr.withdraw_civilian_requisition(
    'REQ-BP33-WITHDRAW-1',13,13,'npc-director:main',
    'BP33:disposable-test','generated_fictional_canon','bp33:req:withdraw:close'
  );
  IF v_status<>'withdrawn' OR v_replayed THEN
    RAISE EXCEPTION 'BP33 requisition withdrawal failed';
  END IF;

  SELECT requisition_id,requisition_status,replayed
  INTO v_id,v_status,v_replayed
  FROM sw_hr.withdraw_civilian_requisition(
    'REQ-BP33-WITHDRAW-1',13,13,'npc-director:main',
    'BP33:disposable-test','generated_fictional_canon','bp33:req:withdraw:close'
  );
  IF v_status<>'withdrawn' OR NOT v_replayed THEN
    RAISE EXCEPTION 'BP33 requisition withdrawal replay failed';
  END IF;

  SELECT count(*) INTO v_count FROM sw_hr.civilian_requisition
  WHERE requisition_id IN ('REQ-BP33-TEST-1','REQ-BP33-WITHDRAW-1');
  IF v_count<>2 THEN RAISE EXCEPTION 'BP33 requisition lifecycle created duplicate rows'; END IF;

  IF has_table_privilege('sw_game_command','sw_hr.civilian_requisition','INSERT')
     OR NOT has_table_privilege('sw_game_command','sw_hr.civilian_requisition','SELECT')
     OR NOT has_function_privilege('sw_game_command',
       'sw_hr.fill_civilian_requisition(text,text,bigint,bigint,text,text,text,text)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_hr.withdraw_civilian_requisition(text,bigint,bigint,text,text,text,text)','EXECUTE')
     OR has_function_privilege('public',
       'sw_hr.fill_civilian_requisition(text,text,bigint,bigint,text,text,text,text)','EXECUTE')
     OR has_function_privilege('public',
       'sw_hr.withdraw_civilian_requisition(text,bigint,bigint,text,text,text,text)','EXECUTE')
  THEN RAISE EXCEPTION 'BP33 requisition lifecycle privileges are not restricted'; END IF;
END
$bp33$;

ROLLBACK;
