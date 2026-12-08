\set ON_ERROR_STOP on
BEGIN;

-- The acceptance runs in disposable PostgreSQL. Bring only its runtime singleton
-- into a player-present state so the shared event guard remains authoritative.
DO $bp31_runtime$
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
      RAISE EXCEPTION 'BP31 disposable setup cannot close bootstrap outside ready tick zero';
    END IF;
    UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1;
  END IF;
  IF v_state IN (1,3) THEN
    UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
  ELSIF v_state=2 AND v_present THEN
    NULL;
  ELSE
    RAISE EXCEPTION 'BP31 acceptance requires ready, paused or running disposable runtime';
  END IF;
END
$bp31_runtime$;

CREATE TEMP TABLE bp31_test_people(role_code text PRIMARY KEY,person_id integer NOT NULL);
CREATE TEMP TABLE bp31_test_personnel(role_code text PRIMARY KEY,personnel_id uuid NOT NULL);

DO $bp31$
DECLARE
  v_tick bigint;
  v_admin uuid:=gen_random_uuid();
  v_session uuid:=gen_random_uuid();
  v_policy text;
  v_at timestamptz:=clock_timestamp();
  v_outcome_count bigint;
  v_event_type smallint;
  v_event bigint;
  v_person integer;
  v_role text;
  v_complainant integer;
  v_subject integer;
  v_investigator integer;
  v_conflicted_investigator integer;
  v_screener integer;
  v_decision_maker integer;
  v_supervisor_personnel uuid;
  v_subject_personnel uuid;
  v_personnel uuid;
  v_before_service bigint;
  v_after_service bigint;
  v_before_career bigint;
  v_after_career bigint;
  v_before_rank bigint;
  v_after_rank bigint;
  v_before_post bigint;
  v_after_post bigint;
  v_rejected boolean;
  v_result text;
  v_finding text;
  v_overturn text;
  v_career_id uuid:=gen_random_uuid();
  v_snapshot_id uuid;
  v_snapshot_after_overturn uuid;
  v_snapshot_criteria jsonb;
  v_panel_record_id uuid;
  v_denied_principal uuid:=gen_random_uuid();
  v_denied_session uuid:=gen_random_uuid();
  v_panel_allowed_count integer;
  v_panel_denied_count integer;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1
    AND state=2 AND player_present;

  INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind,status)
  VALUES(v_admin,'saltwater-test','bp31-test-approver','administrator','active');
  INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_by)
  VALUES(v_admin,'recruitment_approver',v_admin);

  SELECT policy_version INTO v_policy FROM sw_auth.policy_version WHERE active=true;
  IF v_policy IS NULL THEN
    v_policy:='BP06-CONDUCT-ACCEPT-'||gen_random_uuid()::text;
    INSERT INTO sw_auth.policy_version(policy_version,description,active)
    VALUES(v_policy,'Disposable BP06 conduct outcome reader acceptance',true);
  END IF;
  INSERT INTO sw_auth.session(
    session_id,principal_id,credential_digest,issued_at,expires_at,policy_version
  ) VALUES(
    v_session,v_admin,gen_random_bytes(32),v_at-interval '1 minute',
    v_at+interval '1 hour',v_policy
  );

  SELECT event_type_id INTO STRICT v_event_type
    FROM sw_core.event_type WHERE event_code='PERSON_CREATED';

  FOREACH v_role IN ARRAY ARRAY[
    'complainant','subject','investigator','conflicted_investigator','screener','decision_maker'
  ] LOOP
    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
    ) VALUES(
      v_event_type,clock_timestamp(),v_tick,'person',
      'BP31:TEST:PERSON:'||v_role,
      jsonb_build_object('fixture',true,'role',v_role,'authorised_by_principal_id',v_admin),
      'BP31:TEST:PERSON:'||v_role
    ) RETURNING event_id INTO v_event;

    INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
    VALUES('NPC',initcap(replace(v_role,'_',' ')),v_tick,'BP31:TEST:PERSON:'||v_role,v_event)
    RETURNING person_id INTO v_person;

    INSERT INTO sw_people.population_state(
      person_id,life_status,scope_status,effective_tick,last_event_id,
      usual_resident,physically_present,active_police_service
    ) VALUES(v_person,1,1,v_tick,v_event,true,false,false);

    INSERT INTO bp31_test_people(role_code,person_id) VALUES(v_role,v_person);
  END LOOP;

  SELECT person_id INTO v_complainant FROM bp31_test_people WHERE role_code='complainant';
  SELECT person_id INTO v_subject FROM bp31_test_people WHERE role_code='subject';
  SELECT person_id INTO v_investigator FROM bp31_test_people WHERE role_code='investigator';
  SELECT person_id INTO v_conflicted_investigator FROM bp31_test_people WHERE role_code='conflicted_investigator';
  SELECT person_id INTO v_screener FROM bp31_test_people WHERE role_code='screener';
  SELECT person_id INTO v_decision_maker FROM bp31_test_people WHERE role_code='decision_maker';

  SELECT event_type_id INTO STRICT v_event_type
    FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED';

  FOREACH v_role IN ARRAY ARRAY[
    'subject','investigator','conflicted_investigator','screener','decision_maker'
  ] LOOP
    SELECT person_id INTO v_person FROM bp31_test_people WHERE role_code=v_role;
    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
    ) VALUES(
      v_event_type,clock_timestamp(),v_tick,'person',v_person,
      'BP31:TEST:APPOINTMENT:'||v_role,
      jsonb_build_object('fixture',true,'role',v_role,'authorised_by_principal_id',v_admin),
      'BP31:TEST:APPOINTMENT:'||v_role
    ) RETURNING event_id INTO v_event;

    v_personnel:=gen_random_uuid();
    INSERT INTO sw_police.personnel(
      personnel_id,person_id,service_number,service_standing,service_status,
      supervisor_person_id,appointment_tick,appointment_source,appointment_event_id
    ) VALUES(
      v_personnel,v_person,'BP31-TEST-'||upper(v_role),'established','active',
      v_complainant,v_tick,'BP31:disposable-acceptance',v_event
    );
    INSERT INTO bp31_test_personnel(role_code,personnel_id) VALUES(v_role,v_personnel);
  END LOOP;

  SELECT personnel_id INTO v_supervisor_personnel FROM bp31_test_personnel
    WHERE role_code='conflicted_investigator';
  SELECT personnel_id INTO v_subject_personnel FROM bp31_test_personnel
    WHERE role_code='subject';

  INSERT INTO sw_police.personnel_supervision_link(
    supervision_link_id,supervisor_personnel_id,supervisee_personnel_id,
    relationship_type,effective_from_tick,authority_source,source_ref
  ) VALUES(
    'BP31-TEST-KNOWN-CONFLICT',v_supervisor_personnel,v_subject_personnel,
    'line_supervisor',v_tick,'BP05:disposable-supervision',
    'BP31:TEST:KNOWN-SUPERVISION-CONFLICT'
  );

  SELECT count(*) INTO v_before_service FROM sw_police.personnel_service_event;
  SELECT count(*) INTO v_before_career FROM sw_police.career_event;
  SELECT count(*) INTO v_before_rank FROM sw_police.career_rank_assignment;
  SELECT count(*) INTO v_before_post FROM sw_police.career_post_appointment;

  v_result:=sw_professional_standards.record_matter(
    'PS-TEST-001','public_complaint','public_text',v_complainant,v_screener,
    'NPC complainant reports an officer used dismissive language during a routine service interaction.',
    'BP31:TEST:MATTER:001'
  );
  IF v_result<>'PS-TEST-001' THEN RAISE EXCEPTION 'BP31 matter writer returned an unexpected identifier'; END IF;

  -- Exact retry is idempotent; conflicting reuse of the matter ID is rejected.
  IF sw_professional_standards.record_matter(
    'PS-TEST-001','public_complaint','public_text',v_complainant,v_screener,
    'NPC complainant reports an officer used dismissive language during a routine service interaction.',
    'BP31:TEST:MATTER:001'
  )<>'PS-TEST-001' THEN
    RAISE EXCEPTION 'BP31 exact matter replay did not return the original matter';
  END IF;
  v_rejected:=false;
  BEGIN
    PERFORM sw_professional_standards.record_matter(
      'PS-TEST-001','public_complaint','written',v_complainant,v_screener,
      'Conflicting replay must not overwrite the original intake record.',
      'BP31:TEST:MATTER:001'
    );
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'BP31 conflicting matter replay was accepted'; END IF;

  PERFORM sw_professional_standards.record_allegation(
    'PS-TEST-ALLEG-001','PS-TEST-001',v_subject,'UNPROFESSIONAL_CONDUCT',
    'The officer is alleged to have used dismissive language during the recorded interaction.',
    v_screener,'BP31:TEST:ALLEGATION:001'
  );

  -- PERS-015: a received complaint/allegation remains pending, not a finding.
  IF NOT EXISTS(
       SELECT 1 FROM sw_professional_standards.matter
       WHERE matter_id='PS-TEST-001' AND matter_type='public_complaint'
     )
     OR NOT EXISTS(
       SELECT 1 FROM sw_professional_standards.allegation
       WHERE allegation_id='PS-TEST-ALLEG-001' AND matter_id='PS-TEST-001'
     )
     OR EXISTS(
       SELECT 1 FROM sw_professional_standards.final_finding
       WHERE allegation_id='PS-TEST-ALLEG-001'
     )
     OR EXISTS(
       SELECT 1 FROM sw_professional_standards.bp31_downstream_finding_reference
       WHERE allegation_id='PS-TEST-ALLEG-001'
     )
     OR (SELECT count(*) FROM sw_police.personnel_service_event)<>v_before_service
     OR (SELECT count(*) FROM sw_police.career_event)<>v_before_career
     OR (SELECT count(*) FROM sw_police.career_rank_assignment)<>v_before_rank
     OR (SELECT count(*) FROM sw_police.career_post_appointment)<>v_before_post
     OR (SELECT count(*) FROM sw_police.personnel_conduct_outcome_at_tick(v_session,v_subject,v_tick))<>0 THEN
    RAISE EXCEPTION 'pending BP31 complaint/allegation was treated as a finding, exposed as an outcome or changed BP06/BP07 personnel history';
  END IF;

  INSERT INTO sw_auth.permission_grant(
    action,resource_pattern,purpose,effect,principal_id,policy_version,valid_from
  ) VALUES(
    'read_personnel_conduct_outcome','personnel/'||v_subject::text||'/conduct',
    'personnel_management','allow',v_admin,v_policy,v_at-interval '1 minute'
  );

  -- Known active BP06 supervision is a disqualifying conflict.
  v_rejected:=false;
  BEGIN
    PERFORM sw_professional_standards.assign_investigator(
      'PS-TEST-ASSIGN-CONFLICT','PS-TEST-001',v_conflicted_investigator,v_screener,
      'BP32:COMPETENCE:PROFESSIONAL-STANDARDS-INVESTIGATION',
      'BP05:AUTHORITY:PROFESSIONAL-STANDARDS-INVESTIGATION',
      'The proposed investigator is the subject officer current line supervisor.',
      'BP31:TEST:ASSIGNMENT:CONFLICT'
    );
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'BP31 assignment accepted an active supervisor conflict'; END IF;

  PERFORM sw_professional_standards.assign_investigator(
    'PS-TEST-ASSIGN-001','PS-TEST-001',v_investigator,v_screener,
    'BP32:COMPETENCE:PROFESSIONAL-STANDARDS-INVESTIGATION',
    'BP05:AUTHORITY:PROFESSIONAL-STANDARDS-INVESTIGATION',
    'Independent screen checked matter participants and active BP06 supervision links; no known conflict was identified.',
    'BP31:TEST:ASSIGNMENT:001'
  );
  IF sw_professional_standards.assign_investigator(
    'PS-TEST-ASSIGN-001','PS-TEST-001',v_investigator,v_screener,
    'BP32:COMPETENCE:PROFESSIONAL-STANDARDS-INVESTIGATION',
    'BP05:AUTHORITY:PROFESSIONAL-STANDARDS-INVESTIGATION',
    'Independent screen checked matter participants and active BP06 supervision links; no known conflict was identified.',
    'BP31:TEST:ASSIGNMENT:001'
  )<>'PS-TEST-ASSIGN-001' THEN
    RAISE EXCEPTION 'BP31 exact investigator assignment replay failed';
  END IF;

  -- The investigator cannot decide their own investigation.
  v_rejected:=false;
  BEGIN
    PERFORM sw_professional_standards.record_final_finding(
      'PS-TEST-FINDING-BAD','PS-TEST-ALLEG-001',v_investigator,
      'BP05:AUTHORITY:PROFESSIONAL-STANDARDS-FINDING','BP44:STANDARD:PS-001',
      'Whether the recorded words met the configured professional standard.',
      '[{"source_owner":"BP12","source_ref":"INCIDENT-TEST-01","version":"1"}]'::jsonb,
      '[{"source_owner":"BP19","source_ref":"ACCOUNT-TEST-01","version":"1"}]'::jsonb,
      'The two accounts are assessed for consistency, proximity and contemporaneous recording.',
      '["The interaction occurred."]'::jsonb,'[]'::jsonb,'["Exact wording remains disputed."]'::jsonb,
      'The available material supports that an interaction occurred, but the precise wording remains disputed and the contradictory account has been retained.',
      'inconclusive','Independent review route: professional standards review officer.',
      'BP31:TEST:FINDING:BAD'
    );
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'BP31 allowed investigator to issue their own final finding'; END IF;

  v_finding:=sw_professional_standards.record_final_finding(
    'PS-TEST-FINDING-001','PS-TEST-ALLEG-001',v_decision_maker,
    'BP05:AUTHORITY:PROFESSIONAL-STANDARDS-FINDING','BP44:STANDARD:PS-001',
    'Whether the recorded words met the configured professional standard.',
    '[{"source_owner":"BP12","source_ref":"INCIDENT-TEST-01","version":"1","relevance":"supports occurrence"}]'::jsonb,
    '[{"source_owner":"BP19","source_ref":"ACCOUNT-TEST-01","version":"1","relevance":"contradicts exact wording"}]'::jsonb,
    'The two accounts are assessed for consistency, proximity and contemporaneous recording; neither account is treated as automatically conclusive.',
    '["The interaction occurred."]'::jsonb,
    '[]'::jsonb,
    '["The exact wording remains disputed."]'::jsonb,
    'The available material supports that an interaction occurred, but the precise wording remains disputed. The contradictory account is retained and the uncertainty is not resolved by assumption.',
    'inconclusive',
    'Independent review route: professional standards review officer.',
    'BP31:TEST:FINDING:001'
  );
  IF v_finding<>'PS-TEST-FINDING-001' THEN RAISE EXCEPTION 'BP31 final finding writer returned an unexpected identifier'; END IF;

  SELECT count(*) INTO v_outcome_count
  FROM sw_police.personnel_conduct_outcome_at_tick(v_session,v_subject,v_tick)
  WHERE allegation_id='PS-TEST-ALLEG-001'
    AND finding_id='PS-TEST-FINDING-001'
    AND outcome='inconclusive'
    AND authority_ref='BP05:AUTHORITY:PROFESSIONAL-STANDARDS-FINDING';
  IF v_outcome_count<>1 THEN
    RAISE EXCEPTION 'BP06 authorised conduct outcome reader did not return exactly one final BP31 finding';
  END IF;

  -- CAREER-017: a current final finding must be carried into eligibility
  -- evidence, but remains not_assessed until governing policy determines its
  -- effect. It is not an automatic promotion bar.
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_EPISODE_OPENED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES(
    v_event_type,clock_timestamp(),v_tick,'person',v_subject,
    'BP31:TEST:CAREER:OPEN',
    jsonb_build_object('fixture',true,'career_stage','established','player_controlled',false),
    'BP31:TEST:CAREER:OPEN'
  ) RETURNING event_id INTO v_event;
  INSERT INTO sw_police.career_episode(
    career_id,player_id,personnel_id,episode_no,career_stage,
    career_status,started_tick,start_event_id
  ) VALUES(
    v_career_id,NULL,v_subject_personnel,1,'established','active',v_tick,v_event
  );

  v_snapshot_criteria:='[
    {"criterion_code":"minimum_time_in_rank","outcome":"not_assessed",
     "evidence_refs":[],"reason":"Disposable evidence fixture; no time-in-rank determination is made."}
  ]'::jsonb;
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.record_npc_eligibility_snapshot(
      v_subject_personnel,'CONSTABLE',NULL,v_tick,'BP07-TEST-POLICY-v1',
      v_snapshot_criteria,'simulation:promotion-board','BP07:BOARD-OF-PROMOTIONS',
      'Test omission of current final finding must be rejected',
      'BP31:TEST:ELIGIBILITY:OMISSION','bp31-test-eligibility-omission-0001'
    );
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'BP07 eligibility snapshot omitted a current final BP31 finding';
  END IF;

  v_snapshot_criteria:=v_snapshot_criteria||jsonb_build_array(jsonb_build_object(
    'criterion_code','professional_standards_final_finding',
    'outcome','not_assessed',
    'evidence_refs',jsonb_build_array('PS-TEST-FINDING-001:inconclusive'),
    'reason','Current final finding disclosed for Board consideration; no automatic bar is applied.'
  ));
  v_snapshot_id:=sw_police.record_npc_eligibility_snapshot(
    v_subject_personnel,'CONSTABLE',NULL,v_tick,'BP07-TEST-POLICY-v1',
    v_snapshot_criteria,'simulation:promotion-board','BP07:BOARD-OF-PROMOTIONS',
    'Record the current final finding as mandatory, not-assessed promotion evidence',
    'BP31:TEST:ELIGIBILITY:INCONCLUSIVE','bp31-test-eligibility-inconclusive-0001'
  );
  IF NOT EXISTS(
    SELECT 1 FROM sw_police.career_eligibility_snapshot s
    CROSS JOIN LATERAL jsonb_array_elements(s.criterion_results) x
    WHERE s.eligibility_snapshot_id=v_snapshot_id
      AND x->>'criterion_code'='professional_standards_final_finding'
      AND x->>'outcome'='not_assessed'
      AND x->'evidence_refs' @> '["PS-TEST-FINDING-001:inconclusive"]'::jsonb
  ) THEN
    RAISE EXCEPTION 'BP07 eligibility snapshot did not preserve the current inconclusive BP31 finding';
  END IF;

  -- CAREER-039: panel records are confidential, never directly selectable by
  -- game roles, and are returned only through a BP42 session permission.
  v_panel_record_id:=sw_police.record_career_promotion_panel_record(
    v_snapshot_id,'conduct_review_note',
    jsonb_build_object(
      'summary','Confidential Board evidence: current final finding disclosed for consideration.',
      'finding_ref','PS-TEST-FINDING-001',
      'disposition','pending policy-based Board assessment'
    ),
    'simulation:board-of-promotions','BP07:BOARD-OF-PROMOTIONS',
    'Disposable confidential promotion panel record',
    'BP07:TEST:PANEL:CONDUCT:001','bp07-test-panel-conduct-0001'
  );
  INSERT INTO sw_auth.permission_grant(
    action,resource_pattern,purpose,effect,principal_id,policy_version
  ) VALUES(
    'read_promotion_panel_record','promotion-panel/'||v_panel_record_id::text,
    'promotion_board','allow',v_admin,v_policy
  );
  SELECT count(*) INTO v_panel_allowed_count
  FROM sw_police.career_promotion_panel_record_for_session(
    v_session,v_panel_record_id,'promotion_board'
  );
  IF v_panel_allowed_count<>1
     OR NOT has_table_privilege('sw_game_readonly','sw_police.career_promotion_panel_record','SELECT')=false
     OR NOT has_table_privilege('sw_game_command','sw_police.career_promotion_panel_record','SELECT')=false THEN
    RAISE EXCEPTION 'BP42 did not protect and permit authorised promotion panel access';
  END IF;

  INSERT INTO sw_auth.principal(
    principal_id,issuer,subject,principal_kind,status,person_id
  ) VALUES(
    v_denied_principal,'saltwater-test','bp07-panel-denied-player',
    'player','active',v_subject
  );
  INSERT INTO sw_auth.session(
    session_id,principal_id,credential_digest,status,issued_at,expires_at,
    active_person_id,policy_version
  ) VALUES(
    v_denied_session,v_denied_principal,gen_random_bytes(32),'active',
    clock_timestamp(),clock_timestamp()+interval '1 hour',v_subject,v_policy
  );
  SELECT count(*) INTO v_panel_denied_count
  FROM sw_police.career_promotion_panel_record_for_session(
    v_denied_session,v_panel_record_id,'promotion_board'
  );
  IF v_panel_denied_count<>0
     OR NOT EXISTS(
       SELECT 1 FROM sw_auth.audit
       WHERE session_id=v_denied_session
         AND action='read_promotion_panel_record'
         AND resource='promotion-panel/'||v_panel_record_id::text
         AND purpose='promotion_board' AND NOT allowed
     )
     OR NOT EXISTS(
       SELECT 1 FROM sw_auth.audit
       WHERE session_id=v_session
         AND action='read_promotion_panel_record'
         AND resource='promotion-panel/'||v_panel_record_id::text
         AND purpose='promotion_board' AND allowed
     )
     OR has_function_privilege('sw_game_readonly',
       'sw_police.record_career_promotion_panel_record(uuid,text,jsonb,text,text,text,text,text)','EXECUTE')
     OR NOT has_function_privilege('sw_game_readonly',
       'sw_police.career_promotion_panel_record_for_session(uuid,uuid,text)','EXECUTE') THEN
    RAISE EXCEPTION 'BP42 promotion panel reader did not deny/audit unauthorised access or preserve authorised access';
  END IF;

  -- PERS-017: an independent authorised review supersedes the current outcome,
  -- while the original BP31 finding remains immutable and available in history.
  v_overturn:=sw_professional_standards.overturn_final_finding(
    'PS-TEST-OVERTURN-001'::text,'PS-TEST-FINDING-001'::text,v_screener::integer,
    'BP30:AUTHORITY:CONDUCT-APPEAL-REVIEW'::text,
    'Independent review re-examined the contemporaneous record and determined that the original inconclusive finding should be replaced by a not-substantiated finding.'::text,
    'not_substantiated'::text,'BP31:TEST:OVERTURN:001'::text
  );
  IF v_overturn<>'PS-TEST-OVERTURN-001'
     OR sw_professional_standards.overturn_final_finding(
       'PS-TEST-OVERTURN-001'::text,'PS-TEST-FINDING-001'::text,v_screener::integer,
       'BP30:AUTHORITY:CONDUCT-APPEAL-REVIEW'::text,
       'Independent review re-examined the contemporaneous record and determined that the original inconclusive finding should be replaced by a not-substantiated finding.'::text,
       'not_substantiated'::text,'BP31:TEST:OVERTURN:001'::text
     )<>'PS-TEST-OVERTURN-001' THEN
    RAISE EXCEPTION 'BP31 exact finding-overturn replay failed';
  END IF;

  SELECT count(*) INTO v_outcome_count
  FROM sw_police.personnel_conduct_outcome_at_tick(v_session,v_subject,v_tick)
  WHERE allegation_id='PS-TEST-ALLEG-001'
    AND finding_id='PS-TEST-FINDING-001'
    AND outcome='not_substantiated'
    AND authority_ref='BP30:AUTHORITY:CONDUCT-APPEAL-REVIEW';
  IF v_outcome_count<>1
     OR (SELECT outcome FROM sw_professional_standards.final_finding
         WHERE finding_id='PS-TEST-FINDING-001')<>'inconclusive'
     OR NOT EXISTS(
       SELECT 1 FROM sw_professional_standards.finding_overturn
       WHERE overturn_id='PS-TEST-OVERTURN-001'
         AND previous_outcome='inconclusive'
         AND replacement_outcome='not_substantiated'
     )
     OR (SELECT count(*) FROM sw_professional_standards.bp31_downstream_finding_reference
         WHERE allegation_id='PS-TEST-ALLEG-001' AND outcome='not_substantiated')<>1 THEN
    RAISE EXCEPTION 'BP06 current conduct projection did not switch to the overturned outcome while preserving original BP31 history';
  END IF;

  v_rejected:=false;
  BEGIN
    UPDATE sw_professional_standards.finding_overturn
       SET review_basis='tampered'
     WHERE overturn_id='PS-TEST-OVERTURN-001';
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'BP31 finding-overturn history was mutable'; END IF;

  -- The later snapshot uses the current overturned outcome, while the first
  -- immutable snapshot retains the earlier inconclusive evidence.
  v_snapshot_criteria:='[
    {"criterion_code":"minimum_time_in_rank","outcome":"not_assessed",
     "evidence_refs":[],"reason":"Disposable evidence fixture; no time-in-rank determination is made."},
    {"criterion_code":"professional_standards_final_finding","outcome":"not_assessed",
     "evidence_refs":["PS-TEST-FINDING-001:not_substantiated"],
     "reason":"Current overturned finding disclosed for Board consideration; no automatic bar is applied."}
  ]'::jsonb;
  v_snapshot_after_overturn:=sw_police.record_npc_eligibility_snapshot(
    v_subject_personnel,'CONSTABLE',NULL,v_tick,'BP07-TEST-POLICY-v1',
    v_snapshot_criteria,'simulation:promotion-board','BP07:BOARD-OF-PROMOTIONS',
    'Record the current overturned final finding as mandatory, not-assessed promotion evidence',
    'BP31:TEST:ELIGIBILITY:OVERTURNED','bp31-test-eligibility-overturned-0001'
  );
  IF NOT EXISTS(
    SELECT 1 FROM sw_police.career_eligibility_snapshot s
    CROSS JOIN LATERAL jsonb_array_elements(s.criterion_results) x
    WHERE s.eligibility_snapshot_id=v_snapshot_after_overturn
      AND x->>'criterion_code'='professional_standards_final_finding'
      AND x->>'outcome'='not_assessed'
      AND x->'evidence_refs' @> '["PS-TEST-FINDING-001:not_substantiated"]'::jsonb
  ) OR NOT EXISTS(
    SELECT 1 FROM sw_police.career_eligibility_snapshot s
    CROSS JOIN LATERAL jsonb_array_elements(s.criterion_results) x
    WHERE s.eligibility_snapshot_id=v_snapshot_id
      AND x->>'criterion_code'='professional_standards_final_finding'
      AND x->'evidence_refs' @> '["PS-TEST-FINDING-001:inconclusive"]'::jsonb
  ) THEN
    RAISE EXCEPTION 'BP07 snapshots did not preserve versioned current conduct evidence across BP31 overturn';
  END IF;

  -- Include the deliberately created BP07 career/snapshot fixture in the
  -- baseline; the remaining BP31 assertions must not mutate it.
  SELECT count(*) INTO v_before_career FROM sw_police.career_event;

  IF (SELECT count(*) FROM sw_police.personnel_conduct_outcome_at_tick(gen_random_uuid(),v_subject,v_tick))<>0
     OR has_function_privilege('sw_game_readonly',
       'sw_police.personnel_conduct_outcome_at_tick(uuid,integer,bigint)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_police.personnel_conduct_outcome_at_tick(uuid,integer,bigint)','EXECUTE')
     OR has_table_privilege('sw_game_command','sw_professional_standards.final_finding','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_professional_standards.final_finding','SELECT') THEN
    RAISE EXCEPTION 'BP06 conduct outcome reader authorization or underlying table boundary is incorrect';
  END IF;

  IF sw_professional_standards.record_final_finding(
    'PS-TEST-FINDING-001','PS-TEST-ALLEG-001',v_decision_maker,
    'BP05:AUTHORITY:PROFESSIONAL-STANDARDS-FINDING','BP44:STANDARD:PS-001',
    'Whether the recorded words met the configured professional standard.',
    '[{"source_owner":"BP12","source_ref":"INCIDENT-TEST-01","version":"1","relevance":"supports occurrence"}]'::jsonb,
    '[{"source_owner":"BP19","source_ref":"ACCOUNT-TEST-01","version":"1","relevance":"contradicts exact wording"}]'::jsonb,
    'The two accounts are assessed for consistency, proximity and contemporaneous recording; neither account is treated as automatically conclusive.',
    '["The interaction occurred."]'::jsonb,
    '[]'::jsonb,
    '["The exact wording remains disputed."]'::jsonb,
    'The available material supports that an interaction occurred, but the precise wording remains disputed. The contradictory account is retained and the uncertainty is not resolved by assumption.',
    'inconclusive',
    'Independent review route: professional standards review officer.',
    'BP31:TEST:FINDING:001'
  )<>'PS-TEST-FINDING-001' THEN
    RAISE EXCEPTION 'BP31 exact final finding replay failed';
  END IF;

  IF (SELECT count(*) FROM sw_professional_standards.bp31_downstream_finding_reference
      WHERE matter_id='PS-TEST-001' AND allegation_id='PS-TEST-ALLEG-001'
        AND outcome='not_substantiated')<>1 THEN
    RAISE EXCEPTION 'BP31 downstream read-only finding reference is missing or incorrect';
  END IF;

  v_rejected:=false;
  BEGIN
    UPDATE sw_professional_standards.final_finding
       SET rationale='tampered'
     WHERE finding_id='PS-TEST-FINDING-001';
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'BP31 final finding history was mutable'; END IF;

  v_rejected:=false;
  BEGIN
    DELETE FROM sw_professional_standards.matter WHERE matter_id='PS-TEST-001';
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'BP31 matter history was deletable'; END IF;

  SELECT count(*) INTO v_after_service FROM sw_police.personnel_service_event;
  SELECT count(*) INTO v_after_career FROM sw_police.career_event;
  SELECT count(*) INTO v_after_rank FROM sw_police.career_rank_assignment;
  SELECT count(*) INTO v_after_post FROM sw_police.career_post_appointment;
  IF (v_before_service,v_before_career,v_before_rank,v_before_post)
     IS DISTINCT FROM (v_after_service,v_after_career,v_after_rank,v_after_post) THEN
    RAISE EXCEPTION 'BP31 changed BP06 or BP07 authoritative history';
  END IF;

  IF has_table_privilege('sw_game_command','sw_professional_standards.matter','INSERT')
     OR has_table_privilege('sw_game_command','sw_professional_standards.final_finding','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_professional_standards.matter','SELECT')
     OR NOT has_table_privilege('sw_game_readonly',
       'sw_professional_standards.bp31_downstream_finding_reference','SELECT')
     OR NOT has_function_privilege('sw_game_command',
       'sw_professional_standards.record_matter(text,text,text,integer,integer,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'BP31 table or command privilege boundary is incorrect';
  END IF;
END
$bp31$;

ROLLBACK;
SELECT 'BP31 minimum NPC matter, conflict-screened assignment, reasoned finding and owner-boundary acceptance passed' AS result;
