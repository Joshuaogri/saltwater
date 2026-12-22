\set ON_ERROR_STOP on
BEGIN;

DO $bp05$
DECLARE
  v_post_id text;
  v_subordinate_post text;
  v_old_supervisor_post text;
  v_new_supervisor_post text;
  v_old_component_relationship text;
  v_old_component_parent text;
  v_academy_parent text;
  v_academy_parent_relationship text;
  v_port_parent text;
  v_port_parent_relationship text;
  v_port_resources_ready boolean;
  v_port_requirement_count integer;
  v_port_satisfied_requirements integer;
  v_port_dispatch_eligible boolean;
  v_port_readiness_reason text;
  v_manifest jsonb;
  v_cycle_manifest jsonb;
  v_event_id bigint;
  v_replay_id bigint;
  v_rejected boolean:=false;
  v_position_owner text;
  v_post_owner text;
  v_bp08_perf_count bigint;
  v_bp08_resolved_perf_count bigint;
  v_bp08_recruit_count bigint;
  v_bp08_resolved_recruit_count bigint;
  v_fixture_person_id integer;
  v_fixture_personnel_id uuid:=gen_random_uuid();
  v_fixture_career_id uuid:=gen_random_uuid();
  v_fixture_appointment_id uuid:=gen_random_uuid();
  v_fixture_event_type smallint;
  v_fixture_event_id bigint;
  v_fixture_membership_count bigint;
  v_fixture_perf_members integer;
  v_fixture_recruit_members integer;
  v_signature regprocedure:=
    'sw_police.apply_coordinated_organisation_reorganisation(text,bigint,text,text,text,jsonb,text,text)'::regprocedure;
BEGIN
  -- Reuse a running disposable runtime if earlier acceptance steps already opened it.
  IF (SELECT state FROM sw_runtime.state WHERE singleton=1)=0 THEN
    UPDATE sw_runtime.state SET state=1 WHERE singleton=1;
  END IF;
  UPDATE sw_runtime.state SET bootstrap_open=false
  WHERE singleton=1 AND bootstrap_open;
  UPDATE sw_runtime.state SET player_present=true
  WHERE singleton=1 AND NOT player_present;
  IF (SELECT state FROM sw_runtime.state WHERE singleton=1)=1 THEN
    UPDATE sw_runtime.state SET state=2 WHERE singleton=1;
  END IF;
  IF (SELECT state FROM sw_runtime.state WHERE singleton=1)<>2
     OR NOT (SELECT player_present FROM sw_runtime.state WHERE singleton=1) THEN
    RAISE EXCEPTION 'BP05 reorganisation fixture requires a running, player-present disposable runtime';
  END IF;
  IF (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)>5 THEN
    RAISE EXCEPTION 'BP05 reorganisation fixture requires world tick not to have advanced beyond tick 5';
  END IF;
  WHILE (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<5 LOOP
    UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1;
  END LOOP;

  SELECT post_id INTO v_post_id
  FROM sw_police.authorised_post
  WHERE position_id='SWPS-POS-RECRUIT'
    AND component_id='SWPS-UNIT-RECRUIT'
    AND post_status<>'abolished'
  ORDER BY slot_no,post_id LIMIT 1;
  IF v_post_id IS NULL THEN
    RAISE EXCEPTION 'acceptance fixture could not find the recruitment post';
  END IF;

  -- Create an established civilian NPC and occupy the recruitment post before
  -- the reorganisation. The appointment and membership remain historical facts
  -- when BP05 transfers the post to Performance Assurance at tick 5.
  SELECT event_type_id INTO STRICT v_fixture_event_type
  FROM sw_core.event_type WHERE event_code='PERSON_CREATED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    v_fixture_event_type,clock_timestamp(),5,'person','BP05-F04:PERSON',
    jsonb_build_object('fixture',true,'acceptance','occupied_post_reorganisation'),
    'BP05-F04:PERSON'
  ) RETURNING event_id INTO v_fixture_event_id;
  INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES ('Fixture','Reorganisation Occupant',5,'BP05-F04:PERSON',v_fixture_event_id)
  RETURNING person_id INTO v_fixture_person_id;

  SELECT event_type_id INTO STRICT v_fixture_event_type
  FROM sw_core.event_type WHERE event_code='POPULATION_STATE_CHANGED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_fixture_event_type,clock_timestamp(),5,'person',v_fixture_person_id,
    'BP05-F04:POPULATION','{"life_status":1,"scope_status":0}'::jsonb,
    'BP05-F04:POPULATION'
  ) RETURNING event_id INTO v_fixture_event_id;
  INSERT INTO sw_people.population_state(
    person_id,life_status,scope_status,effective_tick,last_event_id,active_police_service
  ) VALUES (v_fixture_person_id,1,0,5,v_fixture_event_id,false);

  SELECT event_type_id INTO STRICT v_fixture_event_type
  FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_fixture_event_type,clock_timestamp(),5,'person',v_fixture_person_id,
    'BP05-F04:PERSONNEL',
    jsonb_build_object('personnel_category','civilian_employee','service_standing','established'),
    'BP05-F04:PERSONNEL'
  ) RETURNING event_id INTO v_fixture_event_id;
  INSERT INTO sw_police.personnel(
    personnel_id,person_id,service_number,service_standing,service_status,
    personnel_category,supervisor_person_id,appointment_tick,appointment_source,appointment_event_id
  ) VALUES (
    v_fixture_personnel_id,v_fixture_person_id,'BP05-F04-001','established','active',
    'civilian_employee',NULL,5,'BP05 occupied-post reorganisation fixture',v_fixture_event_id
  );

  SELECT event_type_id INTO STRICT v_fixture_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_EPISODE_OPENED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_fixture_event_type,clock_timestamp(),5,'person',v_fixture_person_id,
    'BP05-F04:CAREER','{"fixture":true}'::jsonb,'BP05-F04:CAREER'
  ) RETURNING event_id INTO v_fixture_event_id;
  INSERT INTO sw_police.career_episode(
    career_id,player_id,personnel_id,episode_no,career_stage,career_status,started_tick,start_event_id
  ) VALUES (
    v_fixture_career_id,NULL,v_fixture_personnel_id,1,'established','active',5,v_fixture_event_id
  );

  SELECT event_type_id INTO STRICT v_fixture_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_POST_APPOINTED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_fixture_event_type,clock_timestamp(),5,'person',v_fixture_person_id,
    'BP05-F04:POST-APPOINTMENT','{"fixture":true}'::jsonb,'BP05-F04:POST-APPOINTMENT'
  ) RETURNING event_id INTO v_fixture_event_id;
  INSERT INTO sw_police.career_post_appointment(
    position_appointment_id,career_id,personnel_id,post_id,position_id,
    appointment_type,effective_from_tick,source_event_id,authority_ref,idempotency_key
  ) VALUES (
    v_fixture_appointment_id,v_fixture_career_id,v_fixture_personnel_id,v_post_id,
    'SWPS-POS-RECRUIT','substantive',5,v_fixture_event_id,
    'BP05-F04 disposable appointment authority','BP05-F04:POST-APPOINTMENT'
  );

  IF sw_police.authorised_post_occupancy_at_tick(v_post_id,5,NULL)<>'filled'
     OR sw_police.authorised_post_component_owner_at(v_post_id,4)<>'SWPS-UNIT-RECRUIT'
     OR sw_police.authorised_post_component_owner_at(v_post_id,5)<>'SWPS-UNIT-RECRUIT' THEN
    RAISE EXCEPTION 'occupied-post fixture did not establish the pre-reorganisation ownership and occupancy baseline';
  END IF;
  SELECT count(*) INTO v_fixture_membership_count
  FROM sw_police.unit_membership
  WHERE position_appointment_id=v_fixture_appointment_id
    AND post_id=v_post_id AND unit_id='SWPS-UNIT-RECRUIT';
  IF v_fixture_membership_count<>1 THEN
    RAISE EXCEPTION 'BP08 did not create exactly one membership for the occupied recruitment post before reorganisation';
  END IF;

  -- Synthetic, disposable BP30 authority: no canonical Saltwater grant is seeded.
  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES (
    'TEST-BP05-REORG-GRANT','TEST-ROOT','TEST-REORG-ACTOR','POLICE-STRUCTURE',
    'organisation_reorganisation','police_service','SWPS-DEP-001',0,
    'TEST-ROOT-DECISION','BP05:reorganisation-writer-test'
  );
  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES (
    'TEST-BP05-REORG-DECISION','organisation_reorganisation','approved',
    'TEST-PROPOSER','TEST-REORG-ACTOR','TEST-BP05-REORG-GRANT',
    'police_service','SWPS-DEP-001',5,'Disposable BP05 coordinated reorganisation authority',
    'BP05:reorganisation-writer-test','test-bp05-reorg-decision-0001'
  );

  SELECT parent_component_id INTO v_old_component_parent
  FROM sw_police.organisation_component_at_tick(5)
  WHERE component_id='SWPS-UNIT-RECRUIT';
  SELECT relationship_id INTO v_old_component_relationship
  FROM sw_police.organisation_reporting_at_tick(5)
  WHERE from_component_id='SWPS-UNIT-RECRUIT'
    AND to_component_id=v_old_component_parent
    AND relationship_type IN ('administrative','command')
  ORDER BY effective_from_tick DESC,relationship_id LIMIT 1;
  IF v_old_component_parent IS NULL OR v_old_component_relationship IS NULL THEN
    RAISE EXCEPTION 'acceptance fixture could not resolve recruitment unit parent and reporting link';
  END IF;

  SELECT parent_component_id INTO v_academy_parent
  FROM sw_police.organisation_component_at_tick(5)
  WHERE component_id='SWPS-UNIT-ACADEMY';
  SELECT relationship_id INTO v_academy_parent_relationship
  FROM sw_police.organisation_reporting_at_tick(5)
  WHERE from_component_id='SWPS-UNIT-ACADEMY'
    AND to_component_id=v_academy_parent
    AND relationship_type IN ('administrative','command')
  ORDER BY effective_from_tick DESC,relationship_id LIMIT 1;
  IF v_academy_parent IS NULL OR v_academy_parent_relationship IS NULL THEN
    RAISE EXCEPTION 'acceptance fixture could not resolve academy unit parent and reporting link';
  END IF;

  SELECT parent_component_id INTO v_port_parent
  FROM sw_police.organisation_component_at_tick(5)
  WHERE component_id='SWPS-UNIT-PORT';
  SELECT relationship_id INTO v_port_parent_relationship
  FROM sw_police.organisation_reporting_at_tick(5)
  WHERE from_component_id='SWPS-UNIT-PORT'
    AND to_component_id=v_port_parent
    AND relationship_type IN ('administrative','command')
  ORDER BY effective_from_tick DESC,relationship_id LIMIT 1;
  SELECT resources_ready,requirement_count,satisfied_requirements
    INTO v_port_resources_ready,v_port_requirement_count,v_port_satisfied_requirements
  FROM sw_police.unit_resource_readiness
  WHERE unit_id='SWPS-UNIT-PORT';
  SELECT dispatch_eligible,readiness_reason
    INTO v_port_dispatch_eligible,v_port_readiness_reason
  FROM sw_police.unit_readiness
  WHERE unit_id='SWPS-UNIT-PORT';
  IF v_port_parent IS NULL OR v_port_parent='SWPS-DIV-RES'
     OR v_port_parent_relationship IS NULL
     OR v_port_requirement_count IS NULL OR v_port_dispatch_eligible IS NULL THEN
    RAISE EXCEPTION 'acceptance fixture could not resolve Port unit parent or BP09 readiness baseline';
  END IF;

  SELECT p1.post_id,p2.post_id,p3.post_id
    INTO v_subordinate_post,v_old_supervisor_post,v_new_supervisor_post
  FROM sw_police.authorised_post p1
  JOIN sw_police.authorised_post p2 ON p2.post_id<>p1.post_id AND p2.post_status<>'abolished'
  JOIN sw_police.authorised_post p3 ON p3.post_id<>p1.post_id AND p3.post_id<>p2.post_id
    AND p3.post_status<>'abolished'
  WHERE p1.post_status<>'abolished'
    AND NOT EXISTS (
      SELECT 1 FROM sw_police.position_reporting_relationship r
      WHERE r.subordinate_post_id=p1.post_id
        AND r.relationship_type='professional_supervision'
        AND r.effective_from_tick<=5
        AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=5)
    )
  ORDER BY p1.post_id,p2.post_id,p3.post_id LIMIT 1;
  IF v_subordinate_post IS NULL THEN
    RAISE EXCEPTION 'acceptance fixture could not find three eligible posts for a post-reporting transfer';
  END IF;
  INSERT INTO sw_police.reporting_relationship(
    relationship_id,from_component_id,to_component_id,relationship_type,effective_from_tick,
    source_ref,supersedes_relationship_id,effective_to_tick,relationship_scope,authority_ref,actor_ref,reason
  ) VALUES (
    'TEST-BP05-COMP-REL-OLD','SWPS-UNIT-RECRUIT','SWPS-DIV-PEOPLE','functional_support',0,
    'BP05:reorganisation-writer-test',NULL,NULL,'COMPONENT','TEST-BP05-REORG-DECISION',
    'TEST-REORG-ACTOR','Disposable original functional-support relationship'
  );

  INSERT INTO sw_police.position_reporting_relationship(
    relationship_id,subordinate_post_id,supervisor_post_id,relationship_type,
    effective_from_tick,effective_to_tick,relationship_scope,authority_ref,
    actor_ref,reason,source_ref
  ) VALUES (
    'TEST-BP05-POST-REL-OLD',v_subordinate_post,v_old_supervisor_post,
    'professional_supervision',0,NULL,'COMPONENT','TEST-BP05-REORG-DECISION',
    'TEST-REORG-ACTOR','Disposable original professional supervision link',
    'BP05:reorganisation-writer-test'
  );

  v_manifest:=jsonb_build_object(
    'open_cases_preserved',true,
    'assignments_preserved',true,
    'resources_preserved',true,
    'historical_records_preserved',true,
    'positions',jsonb_build_array(jsonb_build_object(
      'position_id','SWPS-POS-RECRUIT',
      'from_component_id','SWPS-UNIT-RECRUIT',
      'to_component_id','SWPS-UNIT-PERF'
    )),
    'posts',jsonb_build_array(jsonb_build_object(
      'post_id',v_post_id,
      'from_component_id','SWPS-UNIT-RECRUIT',
      'to_component_id','SWPS-UNIT-PERF'
    )),
    'component_parents',jsonb_build_array(
      jsonb_build_object(
        'component_id','SWPS-UNIT-RECRUIT',
        'from_parent_component_id',v_old_component_parent,
        'to_parent_component_id','SWPS-DIV-RES'
      ),
      jsonb_build_object(
        'component_id','SWPS-UNIT-ACADEMY',
        'from_parent_component_id',v_academy_parent,
        'to_parent_component_id','SWPS-DIV-RES'
      ),
      jsonb_build_object(
        'component_id','SWPS-UNIT-PORT',
        'from_parent_component_id',v_port_parent,
        'to_parent_component_id','SWPS-DIV-RES'
      )
    ),
    'reporting_relationships',jsonb_build_array(jsonb_build_object(
      'prior_relationship_id','TEST-BP05-COMP-REL-OLD',
      'replacement_relationship_id','TEST-BP05-COMP-REL-NEW',
      'from_component_id','SWPS-UNIT-RECRUIT',
      'to_component_id','SWPS-DIV-RES',
      'relationship_type','functional_support',
      'relationship_scope','COMPONENT'
    )),
    'post_reporting_relationships',jsonb_build_array(jsonb_build_object(
      'prior_relationship_id','TEST-BP05-POST-REL-OLD',
      'replacement_relationship_id','TEST-BP05-POST-REL-NEW',
      'subordinate_post_id',v_subordinate_post,
      'supervisor_post_id',v_new_supervisor_post,
      'relationship_type','professional_supervision',
      'relationship_scope','COMPONENT'
    )),
    'functions',jsonb_build_array(jsonb_build_object(
      'prior_coverage_id','SWPS-FC-016',
      'replacement_coverage_id','SWPS-FC-016-V2',
      'accountable_owner_component_id','SWPS-DIV-PS',
      'operational_performer_component_id','SWPS-UNIT-PERF',
      'supervisor_component_id','SWPS-CMD-CORP'
    ))
  );

  -- Wrong actor must be rejected before any structural write.
  BEGIN
    PERFORM sw_police.apply_coordinated_organisation_reorganisation(
      'TEST-BP05-REORG-001',5,'WRONG-ACTOR','TEST-BP05-REORG-DECISION',
      'Acceptance wrong-actor rejection',v_manifest,'BP05:reorg-test',
      'test-bp05-reorg-wrong-actor-0001'
    );
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'coordinated reorganisation accepted an unauthorised actor';
  END IF;
  IF EXISTS (SELECT 1 FROM sw_police.organisation_reorganisation
             WHERE reorganisation_id='TEST-BP05-REORG-001') THEN
    RAISE EXCEPTION 'failed authority check left a partial reorganisation record';
  END IF;

  -- A validly authorised manifest that reparents a division beneath its own
  -- descendant must be rejected by complete before/after graph validation.
  v_cycle_manifest:=jsonb_build_object(
    'open_cases_preserved',true,'assignments_preserved',true,
    'resources_preserved',true,'historical_records_preserved',true,
    'component_parents',jsonb_build_array(jsonb_build_object(
      'component_id','SWPS-DIV-PEOPLE',
      'from_parent_component_id','SWPS-CMD-CORP',
      'to_parent_component_id','SWPS-UNIT-RECRUIT'
    ))
  );
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.apply_coordinated_organisation_reorganisation(
      'TEST-BP05-REORG-CYCLE',5,'TEST-REORG-ACTOR','TEST-BP05-REORG-DECISION',
      'Acceptance hierarchy-cycle rejection',v_cycle_manifest,'BP05:reorg-test',
      'test-bp05-reorg-cycle-0001'
    );
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected OR EXISTS (
    SELECT 1 FROM sw_police.organisation_reorganisation
    WHERE reorganisation_id='TEST-BP05-REORG-CYCLE'
  ) THEN
    RAISE EXCEPTION 'authorised component-parent cycle was accepted or left a partial batch';
  END IF;

  -- An omitted dependency: removing the existing parent reporting link from the
  -- proposed tick must make a parent move fail closed, without persisting the
  -- temporary termination or a partial reorganisation.
  v_cycle_manifest:=jsonb_build_object(
    'open_cases_preserved',true,'assignments_preserved',true,
    'resources_preserved',true,'historical_records_preserved',true,
    'component_parents',jsonb_build_array(jsonb_build_object(
      'component_id','SWPS-UNIT-RECRUIT',
      'from_parent_component_id',v_old_component_parent,
      'to_parent_component_id','SWPS-DIV-RES'
    ))
  );
  v_rejected:=false;
  BEGIN
    INSERT INTO sw_police.reporting_relationship_termination(
      relationship_id,effective_tick,actor_ref,authority_ref,reason,source_ref,idempotency_key
    ) VALUES (
      v_old_component_relationship,5,'TEST-REORG-ACTOR','TEST-BP05-REORG-DECISION',
      'Temporary missing-dependency negative fixture','BP05:reorg-missing-parent-test',
      'test-bp05-missing-parent-link-0001'
    );
    PERFORM sw_police.apply_coordinated_organisation_reorganisation(
      'TEST-BP05-REORG-MISSING-PARENT',5,'TEST-REORG-ACTOR','TEST-BP05-REORG-DECISION',
      'Reject parent move with omitted reporting dependency',v_cycle_manifest,
      'BP05:reorg-missing-parent-test','test-bp05-missing-parent-0001'
    );
    RAISE EXCEPTION 'reorganisation accepted a component parent move without its active parent reporting dependency';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%exactly one active parent reporting link%' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected
     OR EXISTS (SELECT 1 FROM sw_police.organisation_reorganisation
                WHERE reorganisation_id='TEST-BP05-REORG-MISSING-PARENT')
     OR NOT EXISTS (SELECT 1 FROM sw_police.organisation_reporting_at_tick(5)
                    WHERE relationship_id=v_old_component_relationship) THEN
    RAISE EXCEPTION 'omitted parent dependency was not rejected cleanly and rolled back';
  END IF;

  -- Duplicate component-parent entries are rejected before any ledger writes.
  v_cycle_manifest:=jsonb_build_object(
    'open_cases_preserved',true,'assignments_preserved',true,
    'resources_preserved',true,'historical_records_preserved',true,
    'component_parents',jsonb_build_array(
      jsonb_build_object(
        'component_id','SWPS-UNIT-RECRUIT',
        'from_parent_component_id',v_old_component_parent,
        'to_parent_component_id','SWPS-DIV-RES'
      ),
      jsonb_build_object(
        'component_id','SWPS-UNIT-RECRUIT',
        'from_parent_component_id',v_old_component_parent,
        'to_parent_component_id','SWPS-DIV-RES'
      )
    )
  );
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.apply_coordinated_organisation_reorganisation(
      'TEST-BP05-REORG-DUPLICATE-PARENT',5,'TEST-REORG-ACTOR','TEST-BP05-REORG-DECISION',
      'Reject duplicate component parent dependency',v_cycle_manifest,
      'BP05:reorg-duplicate-parent-test','test-bp05-duplicate-parent-0001'
    );
    RAISE EXCEPTION 'reorganisation accepted duplicate component-parent dependencies';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%component-parent changes must be unique%' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected OR EXISTS (
    SELECT 1 FROM sw_police.organisation_reorganisation
    WHERE reorganisation_id='TEST-BP05-REORG-DUPLICATE-PARENT'
  ) THEN
    RAISE EXCEPTION 'duplicate component-parent dependency was accepted or left a partial batch';
  END IF;

  -- Inject a deliberate failure at the final function-coverage supersession write.
  -- All preceding structure, ownership, reporting, coverage and support writes must roll back.
  EXECUTE $ddl$
    CREATE FUNCTION pg_temp.bp05_reorganisation_failure_injector()
    RETURNS trigger
    LANGUAGE plpgsql
    AS $fn$
    BEGIN
      RAISE EXCEPTION 'BP05 injected late-write failure for rollback acceptance';
    END
    $fn$
  $ddl$;
  EXECUTE 'CREATE TRIGGER zz_bp05_reorganisation_failure_injector
           BEFORE INSERT ON sw_police.police_function_coverage_supersession
           FOR EACH ROW EXECUTE FUNCTION pg_temp.bp05_reorganisation_failure_injector()';

  v_rejected:=false;
  BEGIN
    PERFORM sw_police.apply_coordinated_organisation_reorganisation(
      'TEST-BP05-REORG-ROLLBACK',5,'TEST-REORG-ACTOR','TEST-BP05-REORG-DECISION',
      'Injected late-write rollback acceptance',v_manifest,'BP05:reorg-rollback-test',
      'test-bp05-reorg-rollback-0001'
    );
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%BP05 injected late-write failure for rollback acceptance%' THEN
      RAISE;
    END IF;
    v_rejected:=true;
  END;

  IF NOT v_rejected THEN
    RAISE EXCEPTION 'injected late-write failure did not abort coordinated reorganisation';
  END IF;
  IF EXISTS (
       SELECT 1 FROM sw_police.structure_version
       WHERE source_ref='BP05:reorg-rollback-test'
     )
     OR EXISTS (
       SELECT 1 FROM sw_police.structure_change_event
       WHERE source_ref='BP05:reorg-rollback-test'
          OR idempotency_key='test-bp05-reorg-rollback-0001'
     )
     OR EXISTS (
       SELECT 1 FROM sw_police.organisation_reorganisation
       WHERE reorganisation_id='TEST-BP05-REORG-ROLLBACK'
     )
     OR EXISTS (
       SELECT 1 FROM sw_police.organisation_reorganisation_item
       WHERE reorganisation_id='TEST-BP05-REORG-ROLLBACK'
     )
     OR EXISTS (
       SELECT 1 FROM sw_police.reorganisation_component_parent_change
       WHERE reorganisation_id='TEST-BP05-REORG-ROLLBACK'
     )
     OR EXISTS (
       SELECT 1 FROM sw_police.reorganisation_reporting_relationship_change
       WHERE reorganisation_id='TEST-BP05-REORG-ROLLBACK'
     )
     OR EXISTS (
       SELECT 1 FROM sw_police.reorganisation_post_reporting_change
       WHERE reorganisation_id='TEST-BP05-REORG-ROLLBACK'
     )
     OR EXISTS (
       SELECT 1 FROM sw_police.position_component_transfer
       WHERE reorganisation_id='TEST-BP05-REORG-ROLLBACK'
     )
     OR EXISTS (
       SELECT 1 FROM sw_police.authorised_post_component_transfer
       WHERE reorganisation_id='TEST-BP05-REORG-ROLLBACK'
     )
     OR EXISTS (
       SELECT 1 FROM sw_police.position_reporting_relationship_termination
       WHERE relationship_id='TEST-BP05-POST-REL-OLD'
     )
     OR EXISTS (
       SELECT 1 FROM sw_police.police_function_coverage
       WHERE coverage_id='SWPS-FC-016-ROLLBACK'
     )
     OR EXISTS (
       SELECT 1 FROM sw_police.police_function_support
       WHERE coverage_id='SWPS-FC-016-ROLLBACK'
     )
     OR EXISTS (
       SELECT 1 FROM sw_police.police_function_coverage_supersession
       WHERE prior_coverage_id='SWPS-FC-016'
     ) THEN
    RAISE EXCEPTION 'late writer failure left one or more partial reorganisation ledger or projection records';
  END IF;

  EXECUTE 'DROP TRIGGER zz_bp05_reorganisation_failure_injector
           ON sw_police.police_function_coverage_supersession';
  EXECUTE 'DROP FUNCTION pg_temp.bp05_reorganisation_failure_injector()';

  v_event_id:=sw_police.apply_coordinated_organisation_reorganisation(
    'TEST-BP05-REORG-001',5,'TEST-REORG-ACTOR','TEST-BP05-REORG-DECISION',
    'Acceptance multi-dimensional reorganisation',v_manifest,'BP05:reorg-test',
    'test-bp05-reorg-accept-0001'
  );

  -- Replay must be idempotent and return the original canonical event.
  v_replay_id:=sw_police.apply_coordinated_organisation_reorganisation(
    'TEST-BP05-REORG-001',5,'TEST-REORG-ACTOR','TEST-BP05-REORG-DECISION',
    'Acceptance multi-dimensional reorganisation',v_manifest,'BP05:reorg-test',
    'test-bp05-reorg-accept-0001'
  );
  IF v_replay_id<>v_event_id THEN
    RAISE EXCEPTION 'identical coordinated reorganisation replay did not return original event';
  END IF;

  -- Conflicting replay under the same idempotency key must fail closed.
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.apply_coordinated_organisation_reorganisation(
      'TEST-BP05-REORG-001',5,'TEST-REORG-ACTOR','TEST-BP05-REORG-DECISION',
      'Conflicting reason',v_manifest,'BP05:reorg-test',
      'test-bp05-reorg-accept-0001'
    );
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'conflicting reorganisation replay was accepted';
  END IF;

  SELECT sw_police.position_component_owner_at('SWPS-POS-RECRUIT',4)
    INTO v_position_owner;
  IF v_position_owner<>'SWPS-UNIT-RECRUIT'
     OR sw_police.position_component_owner_at('SWPS-POS-RECRUIT',5)<>'SWPS-UNIT-PERF' THEN
    RAISE EXCEPTION 'position ownership history did not resolve before and at the reorganisation tick';
  END IF;

  SELECT sw_police.authorised_post_component_owner_at(v_post_id,4)
    INTO v_post_owner;
  IF v_post_owner<>'SWPS-UNIT-RECRUIT'
     OR sw_police.authorised_post_component_owner_at(v_post_id,5)<>'SWPS-UNIT-PERF' THEN
    RAISE EXCEPTION 'post ownership history did not resolve before and at the reorganisation tick';
  END IF;

  -- The occupied career appointment must survive the structure version change.
  IF sw_police.authorised_post_occupancy_at_tick(v_post_id,5,NULL)<>'filled'
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.career_post_appointment
       WHERE position_appointment_id=v_fixture_appointment_id
         AND post_id=v_post_id AND personnel_id=v_fixture_personnel_id
         AND effective_from_tick=5
     ) THEN
    RAISE EXCEPTION 'reorganisation lost or changed the occupied post appointment';
  END IF;
  SELECT active_members INTO v_fixture_perf_members
  FROM sw_police.unit_readiness WHERE unit_id='SWPS-UNIT-PERF';
  SELECT active_members INTO v_fixture_recruit_members
  FROM sw_police.unit_readiness WHERE unit_id='SWPS-UNIT-RECRUIT';
  IF v_fixture_perf_members<1 OR v_fixture_recruit_members<>0 THEN
    RAISE EXCEPTION 'BP08 readiness did not follow the occupied post owner after reorganisation: performance %, recruitment %',
      v_fixture_perf_members,v_fixture_recruit_members;
  END IF;

  -- BP08 establishment must move the authorised post with its BP05 owner at tick 5.
  SELECT authorised_posts INTO v_bp08_perf_count
  FROM sw_police.unit_establishment WHERE unit_id='SWPS-UNIT-PERF';
  SELECT count(*) INTO v_bp08_resolved_perf_count
  FROM sw_police.authorised_post p
  WHERE sw_police.authorised_post_component_owner_at(p.post_id,5)='SWPS-UNIT-PERF';
  SELECT authorised_posts INTO v_bp08_recruit_count
  FROM sw_police.unit_establishment WHERE unit_id='SWPS-UNIT-RECRUIT';
  SELECT count(*) INTO v_bp08_resolved_recruit_count
  FROM sw_police.authorised_post p
  WHERE sw_police.authorised_post_component_owner_at(p.post_id,5)='SWPS-UNIT-RECRUIT';
  IF v_bp08_perf_count IS DISTINCT FROM v_bp08_resolved_perf_count
     OR v_bp08_recruit_count IS DISTINCT FROM v_bp08_resolved_recruit_count THEN
    RAISE EXCEPTION 'BP08 establishment mismatch: performance %, resolved performance %, recruitment %, resolved recruitment %',
      v_bp08_perf_count,v_bp08_resolved_perf_count,
      v_bp08_recruit_count,v_bp08_resolved_recruit_count;
  END IF;
  IF position('authorised_post_component_owner_at' IN
       pg_get_viewdef('sw_police.unit_readiness'::regclass,true))=0 THEN
    RAISE EXCEPTION 'BP08 readiness still reads stale unit membership ownership';
  END IF;

  IF (SELECT parent_component_id FROM sw_police.organisation_component_at_tick(4)
      WHERE component_id='SWPS-UNIT-RECRUIT')<>v_old_component_parent
     OR (SELECT parent_component_id FROM sw_police.organisation_component_at_tick(5)
      WHERE component_id='SWPS-UNIT-RECRUIT')<>'SWPS-DIV-RES'
     OR (SELECT parent_component_id FROM sw_police.organisation_component_at_tick(4)
      WHERE component_id='SWPS-UNIT-ACADEMY')<>v_academy_parent
     OR (SELECT parent_component_id FROM sw_police.organisation_component_at_tick(5)
      WHERE component_id='SWPS-UNIT-ACADEMY')<>'SWPS-DIV-RES'
     OR (SELECT parent_component_id FROM sw_police.organisation_component_at_tick(4)
      WHERE component_id='SWPS-UNIT-PORT')<>v_port_parent
     OR (SELECT parent_component_id FROM sw_police.organisation_component_at_tick(5)
      WHERE component_id='SWPS-UNIT-PORT')<>'SWPS-DIV-RES' THEN
    RAISE EXCEPTION 'simultaneous component hierarchy moves did not resolve historically before and at the effective tick';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM sw_police.organisation_reporting_at_tick(4)
                 WHERE relationship_id=v_old_component_relationship)
     OR EXISTS (SELECT 1 FROM sw_police.organisation_reporting_at_tick(5)
                WHERE relationship_id=v_old_component_relationship)
     OR NOT EXISTS (SELECT 1 FROM sw_police.organisation_reporting_at_tick(5)
                    WHERE relationship_id='TEST-BP05-REORG-001:PARENT:SWPS-UNIT-RECRUIT'
                      AND to_component_id='SWPS-DIV-RES')
     OR NOT EXISTS (SELECT 1 FROM sw_police.organisation_reporting_at_tick(4)
                    WHERE relationship_id=v_academy_parent_relationship)
     OR EXISTS (SELECT 1 FROM sw_police.organisation_reporting_at_tick(5)
                WHERE relationship_id=v_academy_parent_relationship)
     OR NOT EXISTS (SELECT 1 FROM sw_police.organisation_reporting_at_tick(5)
                    WHERE relationship_id='TEST-BP05-REORG-001:PARENT:SWPS-UNIT-ACADEMY'
                      AND to_component_id='SWPS-DIV-RES')
     OR NOT EXISTS (SELECT 1 FROM sw_police.organisation_reporting_at_tick(4)
                    WHERE relationship_id=v_port_parent_relationship)
     OR EXISTS (SELECT 1 FROM sw_police.organisation_reporting_at_tick(5)
                WHERE relationship_id=v_port_parent_relationship)
     OR NOT EXISTS (SELECT 1 FROM sw_police.organisation_reporting_at_tick(5)
                    WHERE relationship_id='TEST-BP05-REORG-001:PARENT:SWPS-UNIT-PORT'
                      AND to_component_id='SWPS-DIV-RES') THEN
    RAISE EXCEPTION 'simultaneous component parent reporting links were not terminated and replaced at the effective tick';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM sw_police.organisation_reporting_at_tick(4)
                 WHERE relationship_id='TEST-BP05-COMP-REL-OLD')
     OR EXISTS (SELECT 1 FROM sw_police.organisation_reporting_at_tick(5)
                WHERE relationship_id='TEST-BP05-COMP-REL-OLD')
     OR NOT EXISTS (SELECT 1 FROM sw_police.organisation_reporting_at_tick(5)
                    WHERE relationship_id='TEST-BP05-COMP-REL-NEW'
                      AND from_component_id='SWPS-UNIT-RECRUIT'
                      AND to_component_id='SWPS-DIV-RES') THEN
    RAISE EXCEPTION 'explicit component reporting link did not supersede historically';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM sw_police.position_reporting_at_tick(4)
                 WHERE relationship_id='TEST-BP05-POST-REL-OLD')
     OR EXISTS (SELECT 1 FROM sw_police.position_reporting_at_tick(5)
                WHERE relationship_id='TEST-BP05-POST-REL-OLD')
     OR NOT EXISTS (SELECT 1 FROM sw_police.position_reporting_at_tick(5)
                    WHERE relationship_id='TEST-BP05-POST-REL-NEW'
                      AND subordinate_post_id=v_subordinate_post
                      AND supervisor_post_id=v_new_supervisor_post) THEN
    RAISE EXCEPTION 'post-to-post reporting history did not resolve before and at the effective tick';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_police.police_function_coverage_at_tick(4)
    WHERE coverage_id='SWPS-FC-016' AND version_no=1
  ) OR NOT EXISTS (
    SELECT 1 FROM sw_police.police_function_coverage_at_tick(5)
    WHERE coverage_id='SWPS-FC-016-V2' AND version_no=2
      AND accountable_owner_component_id='SWPS-DIV-PS'
      AND operational_performer_component_id='SWPS-UNIT-PERF'
      AND supervisor_component_id='SWPS-CMD-CORP'
  ) THEN
    RAISE EXCEPTION 'functional responsibility did not supersede at the effective tick';
  END IF;

  IF (EXISTS (
    SELECT 1 FROM sw_police.police_function_support_at_tick(5)
    WHERE coverage_id='SWPS-FC-016-V2'
  )) IS DISTINCT FROM (EXISTS (
    SELECT 1 FROM sw_police.police_function_support
    WHERE coverage_id='SWPS-FC-016'
  )) THEN
    RAISE EXCEPTION 'functional support rows were not preserved in the replacement coverage version';
  END IF;

  IF (SELECT count(*) FROM sw_police.organisation_reorganisation_item
      WHERE reorganisation_id='TEST-BP05-REORG-001')<>8 THEN
    RAISE EXCEPTION 'ordered reorganisation item ledger does not contain every manifest item';
  END IF;
  IF (SELECT count(*) FROM sw_police.reorganisation_component_parent_change
      WHERE reorganisation_id='TEST-BP05-REORG-001')<>3
     OR (SELECT count(*) FROM sw_police.reorganisation_reporting_relationship_change
      WHERE reorganisation_id='TEST-BP05-REORG-001')<>1
     OR (SELECT count(*) FROM sw_police.reorganisation_post_reporting_change
      WHERE reorganisation_id='TEST-BP05-REORG-001')<>1
     OR (SELECT count(*) FROM sw_police.position_reporting_relationship_termination
      WHERE relationship_id='TEST-BP05-POST-REL-OLD')<>1 THEN
    RAISE EXCEPTION 'component or post reporting item history was not persisted';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.unit_resource_readiness
    WHERE unit_id='SWPS-UNIT-PORT'
      AND resources_ready IS NOT DISTINCT FROM v_port_resources_ready
      AND requirement_count=v_port_requirement_count
      AND satisfied_requirements=v_port_satisfied_requirements
  ) OR NOT EXISTS (
    SELECT 1 FROM sw_police.unit_readiness
    WHERE unit_id='SWPS-UNIT-PORT'
      AND dispatch_eligible IS NOT DISTINCT FROM v_port_dispatch_eligible
      AND readiness_reason IS NOT DISTINCT FROM v_port_readiness_reason
  ) OR NOT EXISTS (
    SELECT 1 FROM sw_police.resource_allocation
    WHERE unit_id='SWPS-UNIT-PORT' AND status='active' AND effective_to_tick IS NULL
  ) THEN
    RAISE EXCEPTION 'BP09 Port unit resource readiness/allocation changed during BP05 parent reorganisation';
  END IF;
  IF (SELECT count(*) FROM sw_police.position_component_transfer
      WHERE reorganisation_id='TEST-BP05-REORG-001')<>1
     OR (SELECT count(*) FROM sw_police.authorised_post_component_transfer
      WHERE reorganisation_id='TEST-BP05-REORG-001')<>1
     OR (SELECT count(*) FROM sw_police.police_function_coverage_supersession
      WHERE prior_coverage_id='SWPS-FC-016')<>1 THEN
    RAISE EXCEPTION 'coordinated reorganisation did not persist all requested ledger items';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_police.organisation_reorganisation
    WHERE reorganisation_id='TEST-BP05-REORG-001'
      AND structure_change_event_id=v_event_id
      AND length(manifest_sha256)=64
  ) THEN
    RAISE EXCEPTION 'canonical reorganisation header or manifest SHA-256 is missing';
  END IF;

  -- The application role may invoke the writer but cannot bypass it with DML.
  IF NOT has_function_privilege('sw_game_command',v_signature,'EXECUTE')
     OR has_function_privilege('sw_game_readonly',v_signature,'EXECUTE')
     OR EXISTS (
       SELECT 1 FROM pg_proc p,
         LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) acl
       WHERE p.oid=v_signature AND acl.grantee=0 AND acl.privilege_type='EXECUTE'
     ) THEN
    RAISE EXCEPTION 'coordinated reorganisation writer privilege boundary is incorrect';
  END IF;
  IF has_table_privilege('sw_game_command','sw_police.organisation_reorganisation','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.position_component_transfer','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.authorised_post_component_transfer','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.police_function_coverage_supersession','INSERT') THEN
    RAISE EXCEPTION 'game-command role can bypass the coordinated reorganisation writer';
  END IF;
END
$bp05$;

ROLLBACK;
