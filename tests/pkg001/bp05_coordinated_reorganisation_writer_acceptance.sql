\set ON_ERROR_STOP on
BEGIN;

DO $bp05$
DECLARE
  v_post_id text;
  v_manifest jsonb;
  v_event_id bigint;
  v_replay_id bigint;
  v_rejected boolean:=false;
  v_position_owner text;
  v_post_owner text;
  v_signature regprocedure:=
    'sw_police.apply_coordinated_organisation_reorganisation(text,bigint,text,text,text,jsonb,text,text)'::regprocedure;
BEGIN
  -- Bring the disposable runtime online and advance only committed ticks.
  UPDATE sw_runtime.state SET state=1 WHERE singleton=1;
  UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1;
  UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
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
