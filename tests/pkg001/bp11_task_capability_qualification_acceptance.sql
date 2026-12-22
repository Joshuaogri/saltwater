-- BP11 task-specific capability and selected-crew qualification gate.
BEGIN;
DO $test$
DECLARE v_def text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='sw_police' AND table_name='unit_deployment' AND column_name='task_capability_code') THEN
    RAISE EXCEPTION 'deployment capability audit column missing';
  END IF;
  IF to_regprocedure('sw_police.create_authorised_unit_deployment(text,text,integer,uuid[],text,smallint,text,text,text,text,bigint)') IS NULL THEN
    RAISE EXCEPTION 'capability-aware deployment writer missing';
  END IF;
  IF to_regprocedure('sw_police.create_authorised_unit_deployment(text,integer,uuid[],text,smallint,text,text,text,text,bigint)') IS NOT NULL THEN
    RAISE EXCEPTION 'legacy deployment writer remains as a qualification bypass';
  END IF;
  SELECT pg_get_functiondef(to_regprocedure('sw_police.create_authorised_unit_deployment(text,text,integer,uuid[],text,smallint,text,text,text,text,bigint)')) INTO v_def;
  IF position('selected crew lacks current verified task capability qualification' in v_def)=0
     OR position('requested task capability is not declared by the selected unit' in v_def)=0
     OR position('task capability qualification policy is unknown at deployment tick' in v_def)=0
     OR position('task_capability_code IS DISTINCT FROM p_capability_code' in v_def)=0 THEN
    RAISE EXCEPTION 'task capability writer does not enforce all qualification and idempotency guards';
  END IF;
END
$test$;
ROLLBACK;
