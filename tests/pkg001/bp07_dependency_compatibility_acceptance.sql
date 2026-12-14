\set ON_ERROR_STOP on
DO $bp07_dependency_compatibility$
DECLARE
  v_missing text[]:=ARRAY[]::text[];
BEGIN
  IF to_regclass('sw_police.rank_definition') IS NULL THEN v_missing:=array_append(v_missing,'BP05 rank_definition'); END IF;
  IF to_regclass('sw_police.authorised_post') IS NULL THEN v_missing:=array_append(v_missing,'BP05 authorised_post'); END IF;
  IF to_regclass('sw_police.personnel') IS NULL THEN v_missing:=array_append(v_missing,'BP06 personnel'); END IF;
  IF to_regclass('sw_police.personnel_service_engagement') IS NULL THEN v_missing:=array_append(v_missing,'BP06 service engagement'); END IF;
  IF to_regclass('sw_police.personnel_service_current') IS NULL THEN v_missing:=array_append(v_missing,'BP06 current service projection'); END IF;
  IF to_regclass('sw_police.unit_membership') IS NULL THEN v_missing:=array_append(v_missing,'BP08 unit membership'); END IF;
  IF to_regprocedure('sw_police.unit_roster_at_tick(uuid,text,bigint)') IS NULL THEN v_missing:=array_append(v_missing,'BP08 BP42 roster reader'); END IF;
  IF to_regclass('sw_police.vehicle_profile') IS NULL THEN v_missing:=array_append(v_missing,'BP09 vehicle profile'); END IF;
  IF to_regclass('sw_police.vehicle_dispatch_readiness') IS NULL THEN v_missing:=array_append(v_missing,'BP09 dispatch readiness'); END IF;
  IF to_regprocedure('sw_governance.decision_authorises(text,text,text,text,text,bigint)') IS NULL THEN v_missing:=array_append(v_missing,'BP30 authority resolver'); END IF;
  IF to_regclass('sw_training.qualification_definition') IS NULL THEN v_missing:=array_append(v_missing,'BP32 qualification definition'); END IF;
  IF to_regclass('sw_training.qualification_definition_read') IS NULL THEN v_missing:=array_append(v_missing,'BP32 qualification read model'); END IF;
  IF to_regprocedure('sw_training.publish_qualification_award_to_bp06(text,text,text)') IS NULL THEN v_missing:=array_append(v_missing,'BP32 award publication interface'); END IF;
  IF to_regprocedure('sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)') IS NULL THEN v_missing:=array_append(v_missing,'BP42 permission grant resolver'); END IF;
  IF to_regprocedure('sw_police.career_promotion_panel_record_for_session(uuid,uuid,text)') IS NULL THEN v_missing:=array_append(v_missing,'BP42 confidential BP07 panel reader'); END IF;
  IF to_regclass('sw_police.career_episode') IS NULL
     OR to_regclass('sw_police.career_promotion_decision') IS NULL
     OR to_regclass('sw_police.career_owner_handover_status') IS NULL THEN
    v_missing:=array_append(v_missing,'BP07 owned career/promotion/handover contracts');
  END IF;
  IF has_table_privilege('sw_game_command','sw_police.personnel','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.unit_membership','INSERT')
     OR has_table_privilege('sw_game_command','sw_training.qualification_definition','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.vehicle_profile','INSERT') THEN
    RAISE EXCEPTION 'BP07 cross-owner write boundary is not preserved';
  END IF;
  IF cardinality(v_missing)>0 THEN
    RAISE EXCEPTION 'BP07 dependency contract compatibility failed: %',array_to_string(v_missing,', ');
  END IF;
END
$bp07_dependency_compatibility$;
SELECT 'BP07 upstream interface presence, key signatures and source-owner write boundaries passed' AS result;
