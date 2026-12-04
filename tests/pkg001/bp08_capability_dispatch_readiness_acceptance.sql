\set ON_ERROR_STOP on
BEGIN;
DO $bp08_capability_dispatch$
DECLARE
  v_before record;
  v_after record;
  v_definition text;
BEGIN
  SELECT * INTO STRICT v_before
  FROM sw_police.unit_readiness
  WHERE unit_id='SWPS-UNIT-PATROL';

  IF v_before.capability_qualification_readiness<>'unknown'
     OR v_before.declared_capability_count<1
     OR v_before.verified_capability_count<>0 THEN
    RAISE EXCEPTION 'a unit with unconfigured capability policy must aggregate to unknown';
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
  FROM sw_police.unit_readiness
  WHERE unit_id='SWPS-UNIT-PATROL';

  IF v_after.capability_qualification_readiness<>'gap'
     OR v_after.verified_capability_count<>0
     OR v_after.dispatch_eligible IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'a capability qualification gap must block dispatch eligibility';
  END IF;

  SELECT pg_get_viewdef('sw_police.unit_readiness'::regclass) INTO v_definition;
  IF position('capability.qualification_readiness' IN v_definition)=0
     OR position('verified' IN v_definition)=0 THEN
    RAISE EXCEPTION 'canonical unit readiness does not consume aggregate capability qualification readiness';
  END IF;
END
$bp08_capability_dispatch$;
ROLLBACK;
SELECT 'BP08 capability qualification dispatch-readiness acceptance passed' AS result;
