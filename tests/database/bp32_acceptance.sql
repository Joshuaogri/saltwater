-- BP32 end-to-end disposable owner contract acceptance.
DO $bp32_acceptance$
DECLARE
  v_definition text;
  v_assessment text;
  v_record_id bigint;
  v_replayed bigint;
  v_failed boolean:=false;
BEGIN
  v_definition:=sw_training.register_qualification_definition(
    'SWPS-QUAL-TEST','1','Test qualification','Saltwater Academy',
    '{"standard":"pass assessment"}'::jsonb,'BP30:DEC-APPROVED','npc:chief',
    0,NULL,'BP32:TEST:DEFINITION'
  );
  IF v_definition<>'SWPS-QUAL-TEST:1' THEN
    RAISE EXCEPTION 'qualification definition registration returned unexpected identity %',v_definition;
  END IF;

  v_assessment:=sw_training.record_qualification_assessment_outcome(
    'BP32:ASSESS:TEST','00000000-0000-0000-0000-000000000001',
    'SWPS-QUAL-TEST','1','pass',0,'npc:assessor','BP32:METHOD:WRITTEN',
    'BP32:EVIDENCE:TEST','Passing assessment evidence for the BP32 disposable contract.',
    'BP32:ASSESSMENT-SOURCE:TEST','BP32:ASSESSMENT-IDEMPOTENCY:TEST'
  );

  PERFORM sw_training.record_qualification_award(
    'BP32:AWARD:TEST','00000000-0000-0000-0000-000000000001',
    'SWPS-QUAL-TEST','1','Saltwater Academy','BP30:DEC-APPROVED','npc:chief',
    0,NULL,v_assessment,'BP32:AWARD-SOURCE:TEST','BP32:AWARD-IDEMPOTENCY:TEST'
  );

  v_record_id:=sw_training.publish_qualification_award_to_bp06(
    'BP32:AWARD:TEST','Disposable passing assessment award','BP32:PUBLISH-IDEMPOTENCY:TEST'
  );
  v_replayed:=sw_training.publish_qualification_award_to_bp06(
    'BP32:AWARD:TEST','Disposable passing assessment award','BP32:PUBLISH-IDEMPOTENCY:TEST'
  );
  IF v_record_id<>v_replayed OR
     (SELECT count(*) FROM sw_police.personnel_qualification_reference
       WHERE source_ref='BP32:AWARD:TEST' AND verification_status='verified')<>1 THEN
    RAISE EXCEPTION 'BP32 publication/replay did not produce exactly one BP06 verified reference';
  END IF;

  BEGIN
    INSERT INTO sw_police.personnel_qualification_reference(
      personnel_id,qualification_ref,qualification_version,issuer_ref,
      verification_status,effective_from_tick,actor_ref,authority_ref,
      reason,source_ref,idempotency_key
    ) VALUES(
      '00000000-0000-0000-0000-000000000001','SWPS-QUAL-TEST','1',
      'Saltwater Academy','verified',0,'npc:chief','BP30:DEC-APPROVED',
      'Forged verified qualification without a BP32 award','BP32:FAKE:AWARD','BP32:FAKE:IDEMPOTENCY'
    );
  EXCEPTION WHEN OTHERS THEN
    v_failed:=true;
  END;
  IF NOT v_failed THEN RAISE EXCEPTION 'BP06 accepted a verified qualification without a matching BP32 award'; END IF;

  v_failed:=false;
  BEGIN
    UPDATE sw_training.qualification_award_authority
    SET evidence_ref='tampered'
    WHERE award_ref='BP32:AWARD:TEST';
  EXCEPTION WHEN OTHERS THEN
    v_failed:=true;
  END;
  IF NOT v_failed THEN RAISE EXCEPTION 'BP32 award authority accepted mutation'; END IF;

  IF has_table_privilege('sw_game_command','sw_training.qualification_award_authority','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_training.qualification_award_authority','SELECT')
     OR has_function_privilege('public','sw_training.publish_qualification_award_to_bp06(text,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'BP32 private table/function ACL is too broad';
  END IF;
  IF NOT has_function_privilege('sw_game_command','sw_training.publish_qualification_award_to_bp06(text,text,text)','EXECUTE')
     OR has_function_privilege('sw_game_readonly','sw_training.publish_qualification_award_to_bp06(text,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'BP32 command/read-only function ACL mismatch';
  END IF;
END
$bp32_acceptance$;
