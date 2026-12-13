-- BP33 civilian weekly shift register acceptance.
-- Runs after proposals 0285-0289 in disposable PostgreSQL only.
DO $bp33_weekly_shift_acceptance$
DECLARE
  v_oid oid;
  v_person_id integer;
  v_result_id text;
  v_replayed boolean;
  v_count integer;
  v_failed boolean;
BEGIN
  v_oid:=to_regprocedure('sw_hr.record_civilian_weekly_shift(text,text,smallint,smallint,smallint,bigint,bigint,bigint,text,text,text,text)');
  IF v_oid IS NULL THEN RAISE EXCEPTION 'BP33 weekly shift writer is missing'; END IF;
  IF NOT has_function_privilege('sw_game_command',v_oid,'EXECUTE')
     OR has_function_privilege(0::oid,v_oid,'EXECUTE')
     OR has_function_privilege('sw_game_readonly',v_oid,'EXECUTE') THEN
    RAISE EXCEPTION 'BP33 weekly shift writer grants are not least-privilege';
  END IF;
  IF has_table_privilege('sw_game_command','sw_hr.employment_weekly_shift','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_hr.employment_weekly_shift','INSERT') THEN
    RAISE EXCEPTION 'game roles must not write weekly shift tables directly';
  END IF;

  SELECT person_id INTO STRICT v_person_id
  FROM sw_hr.employment WHERE employment_id='BP33-FIXTURE-EMPLOYMENT';

  SELECT x.shift_id,x.replayed INTO v_result_id,v_replayed
  FROM sw_hr.record_civilian_weekly_shift(
    'BP33-FIXTURE-SHIFT-MON','BP33-FIXTURE-EMPLOYMENT',1,540,1020,
    10,NULL,10,'npc-director:main','bp33:fixture:shift:mon',
    'generated_fictional_canon','bp33:fixture:shift:mon'
  ) x;
  IF v_result_id<>'BP33-FIXTURE-SHIFT-MON' OR v_replayed THEN
    RAISE EXCEPTION 'BP33 first weekly shift was not recorded';
  END IF;

  SELECT x.shift_id,x.replayed INTO v_result_id,v_replayed
  FROM sw_hr.record_civilian_weekly_shift(
    'BP33-FIXTURE-SHIFT-MON','BP33-FIXTURE-EMPLOYMENT',1,540,1020,
    10,NULL,10,'npc-director:main','bp33:fixture:shift:mon',
    'generated_fictional_canon','bp33:fixture:shift:mon'
  ) x;
  IF NOT v_replayed THEN RAISE EXCEPTION 'BP33 identical shift replay was not identified'; END IF;

  -- Adjacent shifts are valid; intervals are start-inclusive/end-exclusive.
  PERFORM * FROM sw_hr.record_civilian_weekly_shift(
    'BP33-FIXTURE-SHIFT-MON-LATE','BP33-FIXTURE-EMPLOYMENT',1,1020,1080,
    10,NULL,10,'npc-director:main','bp33:fixture:shift:mon-late',
    'generated_fictional_canon','bp33:fixture:shift:mon-late'
  );

  v_failed:=false;
  BEGIN
    PERFORM * FROM sw_hr.record_civilian_weekly_shift(
      'BP33-FIXTURE-SHIFT-OVERLAP','BP33-FIXTURE-EMPLOYMENT',1,960,1080,
      10,NULL,10,'npc-director:main','bp33:fixture:shift:overlap',
      'generated_fictional_canon','bp33:fixture:shift:overlap'
    );
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE '%overlapping weekly shift%' THEN v_failed:=true; ELSE RAISE; END IF;
  END;
  IF NOT v_failed THEN RAISE EXCEPTION 'BP33 writer accepted an overlapping employee shift'; END IF;

  PERFORM * FROM sw_hr.record_civilian_weekly_shift(
    'BP33-FIXTURE-SHIFT-TUE','BP33-FIXTURE-EMPLOYMENT',2,540,1020,
    10,NULL,10,'npc-director:main','bp33:fixture:shift:tue',
    'generated_fictional_canon','bp33:fixture:shift:tue'
  );
  PERFORM * FROM sw_hr.record_civilian_weekly_shift(
    'BP33-FIXTURE-SHIFT-WED','BP33-FIXTURE-EMPLOYMENT',3,540,1020,
    10,NULL,10,'npc-director:main','bp33:fixture:shift:wed',
    'generated_fictional_canon','bp33:fixture:shift:wed'
  );
  PERFORM * FROM sw_hr.record_civilian_weekly_shift(
    'BP33-FIXTURE-SHIFT-THU','BP33-FIXTURE-EMPLOYMENT',4,540,1020,
    10,NULL,10,'npc-director:main','bp33:fixture:shift:thu',
    'generated_fictional_canon','bp33:fixture:shift:thu'
  );

  v_failed:=false;
  BEGIN
    PERFORM * FROM sw_hr.record_civilian_weekly_shift(
      'BP33-FIXTURE-SHIFT-FRI','BP33-FIXTURE-EMPLOYMENT',5,540,1020,
      10,NULL,10,'npc-director:main','bp33:fixture:shift:fri',
      'generated_fictional_canon','bp33:fixture:shift:fri'
    );
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE '%exceed contracted employment hours%' THEN v_failed:=true; ELSE RAISE; END IF;
  END;
  IF NOT v_failed THEN RAISE EXCEPTION 'BP33 writer accepted weekly hours above the contract'; END IF;

  SELECT count(*) INTO v_count FROM sw_hr.employment_weekly_shift
  WHERE employment_id='BP33-FIXTURE-EMPLOYMENT';
  IF v_count<>5 THEN RAISE EXCEPTION 'BP33 expected five valid shifts, found %',v_count; END IF;
  SELECT count(*) INTO v_count FROM sw_hr.employment_weekly_shift_event
  WHERE shift_id='BP33-FIXTURE-SHIFT-MON';
  IF v_count<>1 THEN RAISE EXCEPTION 'BP33 idempotent replay duplicated shift event history'; END IF;

  v_failed:=false;
  BEGIN
    UPDATE sw_hr.employment_weekly_shift SET end_minute=1019
    WHERE shift_id='BP33-FIXTURE-SHIFT-MON';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE '%append-only%' THEN v_failed:=true; ELSE RAISE; END IF;
  END;
  IF NOT v_failed THEN RAISE EXCEPTION 'BP33 weekly shift history was mutable'; END IF;
END
$bp33_weekly_shift_acceptance$;

SELECT 'PASS: BP33 weekly shifts persist idempotently, allow adjacent slots, reject overlaps and excess hours, and enforce append-only least-privilege writes' AS result;
