-- BP06 personnel readers must resolve structural supervision through BP05 and BP07 history.
DO $bp06$
DECLARE
  v_tick bigint;
  v_actual bigint;
  v_expected bigint;
  v_definition text;
  v_supervision_definition text;
  v_reporting_view text;
  v_supervision_view text;
  v_proc record;
BEGIN
  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state WHERE singleton=1;

  SELECT pg_get_functiondef('sw_police.personnel_reporting_at_tick(bigint)'::regprocedure)
    INTO v_definition;
  SELECT pg_get_functiondef('sw_police.personnel_supervision_links_at_tick(bigint)'::regprocedure)
    INTO v_supervision_definition;
  SELECT pg_get_viewdef('sw_police.personnel_reporting_current'::regclass,true)
    INTO v_reporting_view;
  SELECT pg_get_viewdef('sw_police.personnel_supervision_current'::regclass,true)
    INTO v_supervision_view;

  IF position('position_reporting_at_tick' IN v_definition)=0
     OR position('career_post_appointment' IN v_definition)=0
     OR position('personnel_service_engagement' IN v_definition)=0
     OR position('effective_from_tick' IN v_definition)=0
     OR position('personnel_supervision_link' IN v_supervision_definition)=0
     OR position('personnel_reporting_at_tick' IN v_reporting_view)=0
     OR position('personnel_supervision_links_at_tick' IN v_supervision_view)=0 THEN
    RAISE EXCEPTION 'BP06 personnel readers do not consume the temporal BP05/BP07 reporting and occupancy sources';
  END IF;

  SELECT count(*) INTO v_actual
  FROM sw_police.personnel_supervision_links_at_tick(v_tick);
  SELECT count(*) INTO v_expected
  FROM sw_police.personnel_supervision_link l
  WHERE l.effective_from_tick<=v_tick
    AND (l.effective_to_tick IS NULL OR l.effective_to_tick>=v_tick);
  IF v_actual<>v_expected THEN
    RAISE EXCEPTION 'BP06 direct supervision reader returned %, expected % effective links',v_actual,v_expected;
  END IF;

  SELECT count(*) INTO v_actual
  FROM sw_police.personnel_reporting_at_tick(v_tick);
  SELECT count(*) INTO v_expected
  FROM sw_police.position_reporting_at_tick(v_tick) r
  JOIN sw_police.career_post_appointment subordinate
    ON subordinate.post_id=r.subordinate_post_id
   AND subordinate.effective_from_tick<=v_tick
   AND (subordinate.effective_to_tick IS NULL OR subordinate.effective_to_tick>=v_tick)
  JOIN sw_police.personnel_service_engagement subordinate_service
    ON subordinate_service.personnel_id=subordinate.personnel_id
   AND subordinate_service.is_primary
   AND subordinate_service.effective_from_tick<=v_tick
   AND (subordinate_service.effective_to_tick IS NULL OR subordinate_service.effective_to_tick>=v_tick)
  LEFT JOIN sw_police.career_post_appointment supervisor
    ON supervisor.post_id=r.supervisor_post_id
   AND supervisor.effective_from_tick<=v_tick
   AND (supervisor.effective_to_tick IS NULL OR supervisor.effective_to_tick>=v_tick)
  LEFT JOIN sw_police.personnel_service_engagement supervisor_service
    ON supervisor_service.personnel_id=supervisor.personnel_id
   AND supervisor_service.is_primary
   AND supervisor_service.effective_from_tick<=v_tick
   AND (supervisor_service.effective_to_tick IS NULL OR supervisor_service.effective_to_tick>=v_tick)
  WHERE supervisor.position_appointment_id IS NULL OR supervisor_service.appointment_id IS NOT NULL;
  IF v_actual<>v_expected THEN
    RAISE EXCEPTION 'BP06 person-to-post reporting reader returned %, expected % occupied subordinate reporting links',v_actual,v_expected;
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.personnel_reporting_at_tick(v_tick)
    GROUP BY relationship_id,supervisee_appointment_id
    HAVING count(*)>1
  ) THEN
    RAISE EXCEPTION 'BP06 reporting reader returned duplicate personnel occupancy rows for one structural relationship';
  END IF;

  IF (SELECT count(*) FROM sw_police.personnel_reporting_current)<>v_actual
     OR (SELECT count(*) FROM sw_police.personnel_supervision_current)<>
        (SELECT count(*) FROM sw_police.personnel_supervision_links_at_tick(v_tick)) THEN
    RAISE EXCEPTION 'BP06 current-tick views do not match the temporal read APIs';
  END IF;

  -- Historical tick zero must remain queryable after later reporting reorganisations.
  IF EXISTS (
    SELECT relationship_id,relationship_type,relationship_scope,subordinate_post_id,
           supervisor_post_id,supervisee_personnel_id,supervisor_personnel_id,
           supervisee_appointment_id,supervisor_appointment_id,effective_from_tick,effective_to_tick
    FROM sw_police.personnel_reporting_at_tick(0)
    EXCEPT
    SELECT r.relationship_id,r.relationship_type,r.relationship_scope,r.subordinate_post_id,
           r.supervisor_post_id,subordinate.personnel_id,supervisor.personnel_id,
           subordinate.position_appointment_id,supervisor.position_appointment_id,
           r.effective_from_tick,r.effective_to_tick
    FROM sw_police.position_reporting_at_tick(0) r
    JOIN sw_police.career_post_appointment subordinate
      ON subordinate.post_id=r.subordinate_post_id
     AND subordinate.effective_from_tick<=0
     AND (subordinate.effective_to_tick IS NULL OR subordinate.effective_to_tick>=0)
    JOIN sw_police.personnel_service_engagement subordinate_service
      ON subordinate_service.personnel_id=subordinate.personnel_id
     AND subordinate_service.is_primary
     AND subordinate_service.effective_from_tick<=0
     AND (subordinate_service.effective_to_tick IS NULL OR subordinate_service.effective_to_tick>=0)
    LEFT JOIN sw_police.career_post_appointment supervisor
      ON supervisor.post_id=r.supervisor_post_id
     AND supervisor.effective_from_tick<=0
     AND (supervisor.effective_to_tick IS NULL OR supervisor.effective_to_tick>=0)
    LEFT JOIN sw_police.personnel_service_engagement supervisor_service
      ON supervisor_service.personnel_id=supervisor.personnel_id
     AND supervisor_service.is_primary
     AND supervisor_service.effective_from_tick<=0
     AND (supervisor_service.effective_to_tick IS NULL OR supervisor_service.effective_to_tick>=0)
    WHERE supervisor.position_appointment_id IS NULL OR supervisor_service.appointment_id IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'BP06 historical reporting at tick zero differs from the BP05/BP07 source ledgers';
  END IF;

  FOR v_proc IN
    SELECT p.oid::regprocedure AS signature,p.prosecdef,p.proconfig,p.proacl,p.proowner
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='sw_police'
      AND p.proname IN ('personnel_reporting_at_tick','personnel_supervision_links_at_tick')
  LOOP
    IF NOT v_proc.prosecdef
       OR NOT ('search_path=pg_catalog, sw_police'=ANY(v_proc.proconfig))
       OR NOT has_function_privilege('sw_game_readonly',v_proc.signature,'EXECUTE')
       OR NOT has_function_privilege('sw_game_command',v_proc.signature,'EXECUTE')
       OR EXISTS (
         SELECT 1 FROM aclexplode(coalesce(v_proc.proacl,acldefault('f',v_proc.proowner))) a
         WHERE a.grantee=0 AND a.privilege_type='EXECUTE'
       ) THEN
      RAISE EXCEPTION 'BP06 temporal reader security boundary is incorrect for %',v_proc.signature;
    END IF;
  END LOOP;
END
$bp06$;
