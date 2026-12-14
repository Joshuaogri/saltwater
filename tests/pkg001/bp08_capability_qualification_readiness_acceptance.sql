\set ON_ERROR_STOP on
BEGIN;
DO $bp08_capability_qualification$
DECLARE
  v_before record;
  v_after record;
  v_rejected boolean:=false;
BEGIN
  SELECT * INTO STRICT v_before
  FROM sw_police.unit_capability_qualification_readiness
  WHERE unit_id='SWPS-UNIT-PATROL' AND capability_code='patrol';

  IF v_before.qualification_readiness<>'unknown'
     OR v_before.requirement_count<>0
     OR v_before.readiness_tick<>(SELECT world_tick FROM sw_runtime.state WHERE singleton=1) THEN
    RAISE EXCEPTION 'unconfigured unit capability qualifications must remain explicitly unknown at the current simulation tick';
  END IF;

  -- Port's three specialist capabilities must remain explicitly unknown
  -- until BP32 standards and BP05 approval are supplied. Never infer readiness.
  IF (
    SELECT count(*)
    FROM sw_police.unit_capability_qualification_readiness
    WHERE unit_id='SWPS-UNIT-PORT'
      AND capability_code=ANY(ARRAY['port','maritime','cargo_interface']::text[])
      AND qualification_readiness='unknown'
      AND requirement_count=0
  )<>3 OR (
    SELECT count(*)
    FROM sw_police.unit_capability_qualification_readiness
    WHERE unit_id='SWPS-UNIT-PORT'
      AND capability_code=ANY(ARRAY['port','maritime','cargo_interface']::text[])
  )<>3 THEN
    RAISE EXCEPTION 'Port specialist capabilities must remain explicitly unknown until approved BP32 qualification standards and BP05 policy requirements exist';
  END IF;

  INSERT INTO sw_police.unit_capability_qualification_requirement(
    unit_id,capability_code,qualification_ref,minimum_qualified_members,
    effective_from_tick,approval_ref,source_ref
  ) VALUES (
    'SWPS-UNIT-PATROL','patrol','SWPS-QUAL-PATROL-CORE',1,
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1),
    'BP05:TEST-POLICY-APPROVAL','BP32:TEST-QUALIFICATION-STANDARD'
  );

  SELECT * INTO STRICT v_after
  FROM sw_police.unit_capability_qualification_readiness
  WHERE unit_id='SWPS-UNIT-PATROL' AND capability_code='patrol';

  IF v_after.qualification_readiness<>'gap'
     OR v_after.requirement_count<>1
     OR v_after.satisfied_requirement_count<>0
     OR v_after.qualified_member_shortfall<>1
     OR v_after.readiness_reason<>'verified_qualified_members_below_policy_minimum' THEN
    RAISE EXCEPTION 'a configured qualification requirement without verified qualified unit members must be reported as a capability gap';
  END IF;

  v_rejected:=false;
  BEGIN
    INSERT INTO sw_police.unit_capability_qualification_requirement(
      unit_id,capability_code,qualification_ref,minimum_qualified_members,
      effective_from_tick,approval_ref,source_ref
    ) VALUES (
      'SWPS-UNIT-PATROL','not_a_unit_capability','SWPS-QUAL-PATROL-OTHER',1,
      (SELECT world_tick FROM sw_runtime.state WHERE singleton=1),
      'BP05:TEST-POLICY-APPROVAL','BP32:TEST-QUALIFICATION-STANDARD'
    );
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'unit accepted a qualification requirement for an undeclared capability';
  END IF;

  v_rejected:=false;
  BEGIN
    UPDATE sw_police.unit_capability_qualification_requirement
    SET minimum_qualified_members=2
    WHERE unit_id='SWPS-UNIT-PATROL' AND capability_code='patrol'
      AND qualification_ref='SWPS-QUAL-PATROL-CORE';
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'unit capability qualification policy history was mutable';
  END IF;
END
$bp08_capability_qualification$;
ROLLBACK;
SELECT 'BP08 capability qualification readiness acceptance passed' AS result;
