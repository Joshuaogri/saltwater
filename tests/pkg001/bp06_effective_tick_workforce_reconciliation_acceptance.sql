\set ON_ERROR_STOP on
BEGIN;

DO $c05_runtime$
DECLARE v_state smallint; v_present boolean; v_bootstrap boolean;
BEGIN
  SELECT state,player_present,bootstrap_open
    INTO v_state,v_present,v_bootstrap
    FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_state=0 THEN
    UPDATE sw_runtime.state SET state=1 WHERE singleton=1;
    v_state:=1;
  END IF;
  IF v_bootstrap THEN
    IF v_state<>1 OR (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<>0 THEN
      RAISE EXCEPTION 'C05 disposable setup cannot close bootstrap outside ready tick zero';
    END IF;
    UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1;
  END IF;
  IF v_state IN (1,3) THEN
    UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
  ELSIF v_state=2 AND v_present THEN
    NULL;
  ELSE
    RAISE EXCEPTION 'C05 acceptance requires ready, paused or running disposable runtime';
  END IF;
END
$c05_runtime$;

DO $c05$
DECLARE
  v_tick bigint;
  v_event_type smallint;
  v_event bigint;
  v_person_a integer;
  v_person_b integer;
  v_person_c integer;
  v_personnel_a uuid;
  v_personnel_b uuid;
  v_appointment_a uuid;
  v_appointment_b uuid;
  v_conflict_count integer;
  v_completeness_count integer;
  v_vacant_posts integer;
  v_person_rows integer;
  v_unit_members_before integer;
  v_unit_members_after integer;
  v_career_a uuid:=gen_random_uuid();
  v_rank_assignment uuid:=gen_random_uuid();
  v_post_appointment uuid:=gen_random_uuid();
  v_post_id text;
  v_position_id text;
  v_rank_code text;
  v_rank_order smallint;
  v_employment_a text:='C05-EMPLOYMENT-A';
  v_employment_c text:='C05-EMPLOYMENT-C';
  v_org text:='C05-TEST-EMPLOYER';
  v_summary record;
  v_baseline4 record;
  v_baseline5 record;
  v_baseline6 record;
  v_rejected boolean;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present;

  -- Preserve opening-world NPCs and already-scheduled membership endings.
  -- Capture each future comparison tick before adding C05's own source records.
  SELECT * INTO STRICT v_baseline4
  FROM sw_police.workforce_reconciliation_at_tick(v_tick+4);
  SELECT * INTO STRICT v_baseline5
  FROM sw_police.workforce_reconciliation_at_tick(v_tick+5);
  SELECT * INTO STRICT v_baseline6
  FROM sw_police.workforce_reconciliation_at_tick(v_tick+6);

  INSERT INTO sw_property.organisation(
    organisation_id,display_name,organisation_type,registered_city,status,source_dataset,source_record
  ) VALUES(v_org,'C05 NPC Employer','public_institution','Saltwater','active',
    'c05-disposable-acceptance','{"fixture":true}'::jsonb);

  SELECT event_type_id INTO STRICT v_event_type
    FROM sw_core.event_type WHERE event_code='PERSON_CREATED';

  -- Three canonical NPCs: A overlaps all three sources; B is police-only;
  -- C is BP33-employed only. One canonical person is never counted more than once.
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES(v_event_type,clock_timestamp(),v_tick,'person','C05:PERSON:A',
    '{"fixture":true,"role":"overlap-police-unit-employment"}','C05:PERSON:A')
  RETURNING event_id INTO v_event;
  INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES('NPC','C05 Overlap A',v_tick,'C05:PERSON:A',v_event) RETURNING person_id INTO v_person_a;
  INSERT INTO sw_people.population_state(
    person_id,life_status,scope_status,effective_tick,last_event_id,
    usual_resident,physically_present,active_police_service
  ) VALUES(v_person_a,1,1,v_tick,v_event,true,false,false);

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES(v_event_type,clock_timestamp(),v_tick,'person','C05:PERSON:B',
    '{"fixture":true,"role":"police-only"}','C05:PERSON:B')
  RETURNING event_id INTO v_event;
  INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES('NPC','C05 Police B',v_tick,'C05:PERSON:B',v_event) RETURNING person_id INTO v_person_b;
  INSERT INTO sw_people.population_state(
    person_id,life_status,scope_status,effective_tick,last_event_id,
    usual_resident,physically_present,active_police_service
  ) VALUES(v_person_b,1,1,v_tick,v_event,true,false,false);

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES(v_event_type,clock_timestamp(),v_tick,'person','C05:PERSON:C',
    '{"fixture":true,"role":"civilian-employment-only"}','C05:PERSON:C')
  RETURNING event_id INTO v_event;
  INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES('NPC','C05 Civilian C',v_tick,'C05:PERSON:C',v_event) RETURNING person_id INTO v_person_c;
  INSERT INTO sw_people.population_state(
    person_id,life_status,scope_status,effective_tick,last_event_id,
    usual_resident,physically_present,active_police_service
  ) VALUES(v_person_c,1,1,v_tick,v_event,true,false,false);

  INSERT INTO sw_core.event_type(event_code,description)
  VALUES('C05_FIXTURE_UNUSED','C05 fixture event placeholder') ON CONFLICT(event_code) DO NOTHING;

  INSERT INTO sw_hr.employment(
    employment_id,person_id,employer_organisation_id,role_title,employment_status,
    effective_from_tick,effective_to_tick,recorded_tick,source_ref,actor_ref,
    evidence_class,idempotency_key
  ) VALUES
    (v_employment_a,v_person_a,v_org,'NPC police administrative employment','active',
      v_tick,NULL,v_tick,'C05:EMPLOYMENT:A','npc:person:'||v_person_a::text,
      'generated_fictional_canon','C05:EMPLOYMENT:IDEMPOTENCY:A'),
    (v_employment_c,v_person_c,v_org,'NPC civilian administrative employment','active',
      v_tick,NULL,v_tick,'C05:EMPLOYMENT:C','npc:person:'||v_person_c::text,
      'generated_fictional_canon','C05:EMPLOYMENT:IDEMPOTENCY:C');

  SELECT event_type_id INTO STRICT v_event_type
    FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED';

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES(v_event_type,clock_timestamp(),v_tick,'person',v_person_a,'C05:PERSONNEL:A',
    '{"fixture":true,"authorised_by_principal_id":"00000000-0000-4000-8000-000000000001"}','C05:PERSONNEL:A') RETURNING event_id INTO v_event;
  v_personnel_a:=gen_random_uuid();
  INSERT INTO sw_police.personnel(
    personnel_id,person_id,service_number,service_standing,service_status,
    supervisor_person_id,appointment_tick,appointment_source,appointment_event_id
  ) VALUES(v_personnel_a,v_person_a,'C05-SERVICE-A','established','active',
    v_person_c,v_tick,'C05:disposable-fixture',v_event);

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES(v_event_type,clock_timestamp(),v_tick,'person',v_person_b,'C05:PERSONNEL:B',
    '{"fixture":true,"authorised_by_principal_id":"00000000-0000-4000-8000-000000000001"}','C05:PERSONNEL:B') RETURNING event_id INTO v_event;
  v_personnel_b:=gen_random_uuid();
  INSERT INTO sw_police.personnel(
    personnel_id,person_id,service_number,service_standing,service_status,
    supervisor_person_id,appointment_tick,appointment_source,appointment_event_id
  ) VALUES(v_personnel_b,v_person_b,'C05-SERVICE-B','established','active',
    v_person_c,v_tick,'C05:disposable-fixture',v_event);

  SELECT appointment_id INTO STRICT v_appointment_b
  FROM sw_police.personnel_service_engagement
  WHERE personnel_id=v_personnel_b AND is_primary;

  -- Give A one valid Patrol post. The BP07 trigger creates the BP08 membership
  -- with the same effective interval; the reader must count the membership once.
  SELECT ap.post_id,ap.position_id,rd.rank_code,rd.rank_order
    INTO STRICT v_post_id,v_position_id,v_rank_code,v_rank_order
  FROM sw_police.authorised_post ap
  JOIN sw_police.position_definition pd ON pd.position_id=ap.position_id
  JOIN sw_police.rank_definition rd
    ON rd.rank_order BETWEEN pd.minimum_rank_order AND pd.maximum_rank_order
  WHERE ap.component_id='SWPS-UNIT-PATROL'
    AND ap.position_id='SWPS-POS-PATROL'
    AND ap.post_status='vacant'
    AND pd.position_type='sworn'
  ORDER BY ap.post_id,rd.rank_order
  LIMIT 1;

  SELECT event_type_id INTO STRICT v_event_type
    FROM sw_core.event_type WHERE event_code='CAREER_EPISODE_OPENED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES(v_event_type,clock_timestamp(),v_tick,'career_episode','C05:CAREER:A',
    jsonb_build_object('fixture',true,'person_id',v_person_a),'C05:CAREER:A')
  RETURNING event_id INTO v_event;
  INSERT INTO sw_police.career_episode(
    career_id,player_id,personnel_id,episode_no,career_stage,career_status,started_tick,start_event_id
  ) VALUES(v_career_a,NULL,v_personnel_a,1,'established','active',v_tick,v_event);

  SELECT event_type_id INTO STRICT v_event_type
    FROM sw_core.event_type WHERE event_code='CAREER_RANK_ASSIGNED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES(v_event_type,clock_timestamp(),v_tick,'career_episode','C05:RANK:A',
    jsonb_build_object('fixture',true,'rank_code',v_rank_code),'C05:RANK:A')
  RETURNING event_id INTO v_event;
  INSERT INTO sw_police.career_rank_assignment(
    rank_assignment_id,career_id,personnel_id,rank_code,assignment_type,
    effective_from_tick,effective_to_tick,source_event_id,decision_ref,authorised_by_principal_id,idempotency_key
  ) VALUES(v_rank_assignment,v_career_a,v_personnel_a,v_rank_code,'substantive',
    v_tick,NULL,v_event,'C05:rank-fixture-authority',NULL,'C05:RANK:IDEMPOTENCY');

  SELECT event_type_id INTO STRICT v_event_type
    FROM sw_core.event_type WHERE event_code='CAREER_POST_APPOINTED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES(v_event_type,clock_timestamp(),v_tick,'career_episode','C05:POST:A',
    jsonb_build_object('fixture',true,'post_id',v_post_id),'C05:POST:A')
  RETURNING event_id INTO v_event;
  INSERT INTO sw_police.career_post_appointment(
    position_appointment_id,career_id,personnel_id,post_id,position_id,appointment_type,
    effective_from_tick,effective_to_tick,source_event_id,authority_ref,idempotency_key
  ) VALUES(v_post_appointment,v_career_a,v_personnel_a,v_post_id,v_position_id,'substantive',
    v_tick,v_tick+5,v_event,'C05:post-fixture-authority','C05:POST:IDEMPOTENCY');

  IF (SELECT count(*) FROM sw_police.unit_membership
      WHERE position_appointment_id=v_post_appointment)<>1 THEN
    RAISE EXCEPTION 'C05 fixture did not create exactly one BP08 membership';
  END IF;

  -- Move the disposable clock to the shared transition boundary. Both BP06 and
  -- BP33 source owners record their own terminal events at tick + 5.
  FOR i IN 1..5 LOOP
    UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1;
  END LOOP;

  PERFORM sw_police.transition_personnel_service_engagement(
    v_appointment_b,'separated','C05:SERVICE:B:END','npc:person:'||v_person_c::text,
    'NPC service episode ends at the effective boundary for historical reader acceptance.'
  );
  PERFORM * FROM sw_hr.end_employment(
    v_employment_c,v_tick+5,v_tick+5,'npc:person:'||v_person_c::text,
    'C05:EMPLOYMENT:C:END','C05:EMPLOYMENT:C:END:IDEMPOTENCY'
  );

  SELECT appointment_id INTO STRICT v_appointment_a
  FROM sw_police.personnel_service_engagement
  WHERE personnel_id=v_personnel_a AND is_primary;

  -- PERS-029: rescind A's appointment while its BP07 post/BP08 membership
  -- is still effective. BP03 qualification and BP08 operational readiness
  -- must stop treating the appointment as active at this same tick.
  SELECT active_members INTO STRICT v_unit_members_before
  FROM sw_police.unit_readiness WHERE unit_id='SWPS-UNIT-PATROL';
  PERFORM sw_police.transition_personnel_service_engagement(
    v_appointment_a,'rescinded','C05:SERVICE:A:RESCINDED',
    'npc:person:'||v_person_a::text,
    'Fictional appointment rescinded after downstream unit membership was established.'
  );
  SELECT active_members INTO STRICT v_unit_members_after
  FROM sw_police.unit_readiness WHERE unit_id='SWPS-UNIT-PATROL';
  IF v_unit_members_after<>v_unit_members_before-1
     OR EXISTS (SELECT 1 FROM sw_police.personnel_service_current
                WHERE personnel_id=v_personnel_a)
     OR (SELECT active_police_service FROM sw_people.population_state WHERE person_id=v_person_a) THEN
    RAISE EXCEPTION 'PERS-029 rescission did not invalidate BP06 current service, BP03 police qualification and BP08 active-member readiness';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.unit_post_staffing_at_tick(v_tick+5)
    WHERE post_id=v_post_id
      AND staffing_reconciliation_state='occupied_without_verified_active_npc_holder'
  ) THEN
    RAISE EXCEPTION 'PERS-029 BP08 post staffing projection did not flag the rescinded holder for reconciliation';
  END IF;

  UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1;

  -- Historical tick +4 must still show B serving and C employed even though
  -- the current source rows now reflect their later terminal transitions.
  SELECT * INTO STRICT v_summary
  FROM sw_police.workforce_reconciliation_at_tick(v_tick+4);
  IF (v_summary.serving_police_people,v_summary.assigned_unit_members,
      v_summary.bp33_employed_people,v_summary.non_police_bp33_employed_people,
      v_summary.police_and_unit_overlap,v_summary.police_and_employment_overlap,
      v_summary.unit_and_employment_overlap,v_summary.all_three_overlap,
      v_summary.unique_people_union)
     IS DISTINCT FROM (
       v_baseline4.serving_police_people+2,
       v_baseline4.assigned_unit_members+1,
       v_baseline4.bp33_employed_people+2,
       v_baseline4.non_police_bp33_employed_people+1,
       v_baseline4.police_and_unit_overlap+1,
       v_baseline4.police_and_employment_overlap+1,
       v_baseline4.unit_and_employment_overlap+1,
       v_baseline4.all_three_overlap+1,
       v_baseline4.unique_people_union+3
     ) THEN
    RAISE EXCEPTION 'C05 historical tick +4 reconciliation is incorrect: actual %, baseline %',row_to_json(v_summary),row_to_json(v_baseline);
  END IF;

  IF NOT EXISTS(
    SELECT 1 FROM sw_police.workforce_person_sources_at_tick(v_tick+4)
    WHERE person_id=v_person_a AND is_serving_police AND is_assigned_unit_member AND is_bp33_employed
      AND active_unit_membership_count=1 AND active_bp33_employment_episode_count=1
  ) OR NOT EXISTS(
    SELECT 1 FROM sw_police.workforce_person_sources_at_tick(v_tick+4)
    WHERE person_id=v_person_b AND is_serving_police AND NOT is_assigned_unit_member AND NOT is_bp33_employed
      AND service_state='active'
  ) OR NOT EXISTS(
    SELECT 1 FROM sw_police.workforce_person_sources_at_tick(v_tick+4)
    WHERE person_id=v_person_c AND NOT is_serving_police AND NOT is_assigned_unit_member AND is_bp33_employed
  ) THEN
    RAISE EXCEPTION 'C05 per-person source flags or overlap de-duplication are incorrect';
  END IF;

  SELECT * INTO STRICT v_summary
  FROM sw_police.workforce_reconciliation_at_tick(v_tick+5);
  IF (v_summary.serving_police_people,v_summary.assigned_unit_members,
      v_summary.bp33_employed_people,v_summary.non_police_bp33_employed_people,
      v_summary.all_three_overlap,v_summary.unique_people_union)
     IS DISTINCT FROM (
       v_baseline5.serving_police_people,
       v_baseline5.assigned_unit_members+1,
       v_baseline5.bp33_employed_people+1,
       v_baseline5.non_police_bp33_employed_people+1,
       v_baseline5.all_three_overlap,
       v_baseline5.unique_people_union+1
     ) THEN
    RAISE EXCEPTION 'C05 tick +5 terminal-event/rescission boundary is incorrect: %',row_to_json(v_summary);
  END IF;

  SELECT * INTO STRICT v_summary
  FROM sw_police.workforce_reconciliation_at_tick(v_tick+6);
  IF (v_summary.serving_police_people,v_summary.assigned_unit_members,
      v_summary.bp33_employed_people,v_summary.police_and_unit_overlap,
      v_summary.police_and_employment_overlap,v_summary.all_three_overlap,
      v_summary.unique_people_union)
     IS DISTINCT FROM (
       v_baseline6.serving_police_people,
       v_baseline6.assigned_unit_members,
       v_baseline6.bp33_employed_people+1,
       v_baseline6.police_and_unit_overlap,
       v_baseline6.police_and_employment_overlap,
       v_baseline6.all_three_overlap,
       v_baseline6.unique_people_union+1
     ) THEN
    RAISE EXCEPTION 'C05 BP08 planned membership end after rescission boundary is incorrect: %',row_to_json(v_summary);
  END IF;

  -- PERS-028: an authorised vacant post is capacity, never a living person.
  SELECT count(*) INTO v_vacant_posts
  FROM sw_police.authorised_post ap
  WHERE sw_police.authorised_post_occupancy_at_tick(ap.post_id,v_tick+6,NULL)='vacant';
  SELECT count(*) INTO v_person_rows
  FROM sw_police.workforce_person_sources_at_tick(v_tick+6) r
  JOIN sw_people.person p ON p.person_id=r.person_id;
  IF v_vacant_posts=0 THEN
    RAISE EXCEPTION 'PERS-028 fixture must contain at least one vacant authorised post';
  END IF;
  IF v_person_rows<>v_summary.unique_people_union THEN
    RAISE EXCEPTION 'PERS-028 vacancy/person separation failed: canonical person rows %, unique people %, vacant posts %',
      v_person_rows,v_summary.unique_people_union,v_vacant_posts;
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_police.workforce_person_sources_at_tick(v_tick+6) r
    LEFT JOIN sw_people.person p ON p.person_id=r.person_id
    WHERE p.person_id IS NULL
  ) THEN
    RAISE EXCEPTION 'PERS-028 workforce reconciliation contains a non-person record such as a vacant post';
  END IF;

  IF EXISTS(
    SELECT 1 FROM pg_proc p
    WHERE p.oid IN (
      'sw_police.workforce_person_sources_at_tick(bigint)'::regprocedure,
      'sw_police.workforce_reconciliation_at_tick(bigint)'::regprocedure
    )
    AND (p.prosrc ILIKE '%field_activity_attendance%'
      OR p.prosrc ILIKE '%personnel_service_current%')
  ) THEN
    RAISE EXCEPTION 'C05 reader must not use BP10 roll-call or mutable current-state projections';
  END IF;

  v_rejected:=false;
  BEGIN
    PERFORM * FROM sw_police.workforce_person_sources_at_tick(NULL);
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'C05 person reader accepted a null tick'; END IF;

  v_rejected:=false;
  BEGIN
    PERFORM * FROM sw_police.workforce_reconciliation_at_tick(-1);
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'C05 summary reader accepted a negative tick'; END IF;

  IF NOT has_function_privilege('sw_game_readonly',
      'sw_police.workforce_person_sources_at_tick(bigint)','EXECUTE')
     OR NOT has_function_privilege('sw_game_readonly',
      'sw_police.workforce_reconciliation_at_tick(bigint)','EXECUTE')
     OR has_table_privilege('sw_game_command','sw_police.personnel_service_event','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.unit_membership','UPDATE') THEN
    RAISE EXCEPTION 'C05 read-only reconciliation privilege boundary is incorrect';
  END IF;

  -- PERS-027: consistent source ledgers and legitimate single-source people are not conflicts.
  IF EXISTS (
    SELECT 1 FROM sw_police.personnel_upstream_status_conflicts()
    WHERE person_id IN (v_person_a,v_person_b,v_person_c)
  ) THEN
    RAISE EXCEPTION 'PERS-027 falsely flags consistent sources or legitimate separate source scope';
  END IF;

  -- Deliberately corrupt only B's disposable snapshot. The reader must expose
  -- both BP06 event disagreement and BP03 qualification disagreement without repair.
  UPDATE sw_police.personnel_service_engagement
  SET service_state='active',effective_to_tick=NULL
  WHERE appointment_id=v_appointment_b;

  SELECT count(*) INTO v_conflict_count
  FROM sw_police.personnel_upstream_status_conflicts()
  WHERE conflict_code='BP06_SNAPSHOT_EVENT_DISAGREEMENT'
    AND person_id=v_person_b AND snapshot_status='active' AND event_status='separated';
  IF v_conflict_count<>1 THEN
    RAISE EXCEPTION 'PERS-027 did not surface BP06 snapshot/event disagreement';
  END IF;

  SELECT count(*) INTO v_conflict_count
  FROM sw_police.personnel_upstream_status_conflicts()
  WHERE conflict_code='BP03_BP06_POLICE_QUALIFICATION_DISAGREEMENT'
    AND person_id=v_person_b;
  IF v_conflict_count<>1 THEN
    RAISE EXCEPTION 'PERS-027 did not surface BP03/BP06 qualification disagreement';
  END IF;

  IF (SELECT active_police_service FROM sw_people.population_state WHERE person_id=v_person_b)
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.personnel_service_event
       WHERE appointment_id=v_appointment_b AND new_state='separated'
     ) THEN
    RAISE EXCEPTION 'PERS-027 reader silently changed an authoritative source ledger';
  END IF;
  IF NOT has_function_privilege('sw_game_readonly',
      'sw_police.personnel_upstream_status_conflicts()','EXECUTE') THEN
    RAISE EXCEPTION 'PERS-027 report is not available to the NPC Director read-only role';
  END IF;

  -- PERS-005: BP03 changes the canonical name; BP06 keeps the same person,
  -- personnel dossier, service number and appointment history.
  INSERT INTO sw_core.event_type(event_code,description)
  VALUES('PERSON_PROFILE_CHANGED','Canonical person profile changed')
  ON CONFLICT(event_code) DO NOTHING;
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='PERSON_PROFILE_CHANGED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES(
    v_event_type,clock_timestamp(),v_tick+6,'person',v_person_a,'C05:PERSON:A:NAME-CHANGE',
    jsonb_build_object('fixture',true,'actor_ref','npc:director','reason','PERS-005 canonical name change acceptance'),
    'C05:PERSON:A:NAME-CHANGE'
  ) RETURNING event_id INTO v_event;
  PERFORM set_config('sw_names.actor_ref','npc:director',true);
  PERFORM set_config('sw_names.source_ref','C05:PERSON:A:NAME-CHANGE',true);
  PERFORM set_config('sw_names.reason','PERS-005 canonical name change acceptance',true);
  UPDATE sw_people.person
  SET given_name='NPC',family_name='C05 Renamed A',last_event_id=v_event
  WHERE person_id=v_person_a;
  IF (SELECT count(*) FROM sw_people.profile_history
      WHERE event_id=v_event AND person_id=v_person_a
        AND old_family_name='C05 Overlap A' AND new_family_name='C05 Renamed A')<>1
     OR (SELECT count(*) FROM sw_people.person WHERE source_ref='C05:PERSON:A')<>1
     OR (SELECT count(*) FROM sw_police.personnel WHERE person_id=v_person_a)<>1
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.personnel p
       JOIN sw_people.person canonical ON canonical.person_id=p.person_id
       WHERE p.personnel_id=v_personnel_a
         AND canonical.given_name='NPC' AND canonical.family_name='C05 Renamed A'
     )
     OR NOT EXISTS (
       SELECT 1 FROM sw_names.search_name('NPC C05 Renamed A')
       WHERE entity_type='PERSON' AND entity_id=v_person_a AND status='active'
     )
     OR EXISTS (
       SELECT 1 FROM sw_names.search_name('NPC C05 Overlap A')
       WHERE entity_type='PERSON' AND entity_id=v_person_a AND status='active'
     ) THEN
    RAISE EXCEPTION 'PERS-005 canonical name change did not preserve one BP03 identity and one BP06 dossier with correct name history';
  END IF;

  -- PERS-030: clean dossiers pass; deliberately damaged disposable references
  -- must be reported, never silently completed or repaired.
  IF EXISTS (
    SELECT 1 FROM sw_police.personnel_completeness_at_tick(v_tick+6)
    WHERE personnel_id IN (v_personnel_a,v_personnel_b)
  ) THEN
    RAISE EXCEPTION 'PERS-030 reported issues against clean NPC personnel fixtures';
  END IF;
  IF NOT has_function_privilege('sw_game_readonly',
      'sw_police.personnel_completeness_at_tick(bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'PERS-030 completeness report is not available to the NPC Director read-only role';
  END IF;

  UPDATE sw_police.personnel_service_engagement
  SET appointment_source='   ',
      source_ref='   ',
      effective_from_tick=effective_from_tick+1,
      appointment_event_id=(
        SELECT event_id FROM sw_core.simulation_event WHERE source_ref='C05:POST:A'
      )
  WHERE appointment_id=v_appointment_a;

  SELECT count(*) INTO v_completeness_count
  FROM sw_police.personnel_completeness_at_tick(v_tick+6)
  WHERE personnel_id=v_personnel_a
    AND issue_code='BP06_ENGAGEMENT_PROVENANCE_MISSING';
  IF v_completeness_count<>1 THEN
    RAISE EXCEPTION 'PERS-030 did not report missing engagement provenance';
  END IF;
  SELECT count(*) INTO v_completeness_count
  FROM sw_police.personnel_completeness_at_tick(v_tick+6)
  WHERE personnel_id=v_personnel_a
    AND issue_code='BP06_ENGAGEMENT_EFFECTIVE_DATE_MISMATCH';
  IF v_completeness_count<>1 THEN
    RAISE EXCEPTION 'PERS-030 did not report appointment effective-date mismatch';
  END IF;
  SELECT count(*) INTO v_completeness_count
  FROM sw_police.personnel_completeness_at_tick(v_tick+6)
  WHERE personnel_id=v_personnel_a
    AND issue_code='BP06_ENGAGEMENT_APPOINTMENT_EVENT_INVALID';
  IF v_completeness_count<>1 THEN
    RAISE EXCEPTION 'PERS-030 did not report invalid appointment event reference';
  END IF;
END
$c05$;

ROLLBACK;
SELECT 'AC-C05 effective-tick workforce reconciliation, source separation, overlap and deduplication acceptance passed' AS result;
