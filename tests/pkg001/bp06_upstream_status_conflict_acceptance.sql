-- PERS-027: conflicts are surfaced, source ledgers remain untouched, legitimate source separation is not a conflict.
BEGIN;
DO $pers027$
DECLARE
  v_tick bigint;
  v_person_a integer;
  v_person_b integer;
  v_person_c integer;
  v_appointment uuid;
  v_count integer;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  SELECT person_id INTO STRICT v_person_a FROM sw_people.person WHERE source_ref='C05:PERSON:A';
  SELECT person_id INTO STRICT v_person_b FROM sw_people.person WHERE source_ref='C05:PERSON:B';
  SELECT person_id INTO STRICT v_person_c FROM sw_people.person WHERE source_ref='C05:PERSON:C';
  SELECT p.personnel_id INTO STRICT v_appointment
  FROM sw_police.personnel p WHERE p.person_id=v_person_a;

  -- The existing C05 fixture includes all-three overlap, police-only and employment-only people.
  IF EXISTS (
    SELECT 1 FROM sw_police.personnel_upstream_status_conflicts()
    WHERE person_id IN (v_person_a,v_person_b,v_person_c)
  ) THEN
    RAISE EXCEPTION 'PERS-027 falsely flags a consistent baseline or legitimate separate source scope';
  END IF;

  UPDATE sw_police.personnel_service_engagement
  SET service_state='separated',effective_to_tick=v_tick+10
  WHERE personnel_id=v_appointment AND is_primary;

  SELECT count(*) INTO v_count
  FROM sw_police.personnel_upstream_status_conflicts()
  WHERE conflict_code='BP06_SNAPSHOT_EVENT_DISAGREEMENT'
    AND person_id=v_person_a AND snapshot_status='separated' AND event_status='active';
  IF v_count<>1 THEN
    RAISE EXCEPTION 'PERS-027 failed to surface a BP06 snapshot/event disagreement';
  END IF;

  SELECT count(*) INTO v_count
  FROM sw_police.personnel_upstream_status_conflicts()
  WHERE conflict_code='BP03_BP06_POLICE_QUALIFICATION_DISAGREEMENT'
    AND person_id=v_person_a;
  IF v_count<>1 THEN
    RAISE EXCEPTION 'PERS-027 failed to surface the corresponding BP03/BP06 qualification disagreement';
  END IF;

  IF NOT has_function_privilege('sw_game_readonly',
      'sw_police.personnel_upstream_status_conflicts()','EXECUTE')
     OR has_table_privilege('sw_game_command','sw_police.personnel_service_event','UPDATE')
     OR has_table_privilege('sw_game_command','sw_hr.employment_event','UPDATE') THEN
    RAISE EXCEPTION 'PERS-027 read-only access boundary is incorrect';
  END IF;
END
$pers027$;
ROLLBACK;
SELECT 'PERS-027 upstream status conflict reporting acceptance passed' AS result;
