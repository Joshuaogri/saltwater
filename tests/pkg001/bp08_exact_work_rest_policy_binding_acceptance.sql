\set ON_ERROR_STOP on
DO $bp08_policy_binding$
DECLARE v_trigger_count integer; v_constraint_count integer; v_def text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
    WHERE table_schema='sw_police' AND table_name='duty_roster_plan'
      AND column_name='work_rest_policy_ref')
     OR NOT EXISTS (SELECT 1 FROM information_schema.columns
    WHERE table_schema='sw_police' AND table_name='duty_roster_plan'
      AND column_name='work_rest_policy_version') THEN
    RAISE EXCEPTION 'roster plan exact BP33 policy binding columns missing';
  END IF;
  SELECT count(*) INTO v_constraint_count FROM pg_constraint
  WHERE conrelid='sw_police.duty_roster_plan'::regclass
    AND conname='duty_roster_plan_work_rest_policy_fk' AND contype='f';
  IF v_constraint_count<>1 THEN RAISE EXCEPTION 'roster plan BP33 policy FK missing'; END IF;
  SELECT count(*) INTO v_trigger_count FROM pg_trigger
  WHERE tgrelid='sw_police.duty_roster_plan'::regclass
    AND tgname='duty_roster_plan_work_rest_policy_guard' AND NOT tgisinternal;
  IF v_trigger_count<>1 THEN RAISE EXCEPTION 'authorised roster plan policy guard missing'; END IF;
  SELECT pg_get_functiondef('sw_police.roster_slot_work_rest_readiness_at_tick(bigint)'::regprocedure)
    INTO v_def;
  IF position('work_rest_policy_ref' in v_def)=0
     OR position('work_rest_policy_version' in v_def)=0
     OR position('policy_ambiguous' in v_def)>0 THEN
    RAISE EXCEPTION 'work/rest evaluator is not using exact plan policy binding';
  END IF;
END
$bp08_policy_binding$;
SELECT 'BP08 exact BP33 work/rest policy binding acceptance passed' AS result;
