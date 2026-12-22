\set ON_ERROR_STOP on
BEGIN;
DO $bp08_capability_dispatch$
DECLARE
  v_before record;
  v_after record;
  v_definition text;
  v_resource_definition text;
  v_readiness_tick bigint;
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
     OR position('unit_resource_readiness' IN v_definition)=0
     OR position('personnel_service_current' IN v_definition)=0
     OR position('career_current_rank' IN v_definition)=0
     OR position('verified' IN v_definition)=0 THEN
    RAISE EXCEPTION 'canonical unit readiness must consume current BP06 service, BP07 rank, BP09 resource and BP32 qualification sources';
  END IF;
  SELECT relkind INTO STRICT v_resource_definition
  FROM pg_class WHERE oid='sw_police.unit_resource_readiness'::regclass;
  IF v_resource_definition<>'v'
     OR (SELECT relkind FROM pg_class WHERE oid='sw_police.unit_readiness'::regclass)<>'v' THEN
    RAISE EXCEPTION 'BP08 readiness must remain view-backed, not a stale materialised projection';
  END IF;
  SELECT readiness_tick INTO STRICT v_readiness_tick
  FROM sw_police.unit_readiness WHERE unit_id='SWPS-UNIT-PATROL';
  IF v_readiness_tick<>(SELECT world_tick FROM sw_runtime.state WHERE singleton=1) THEN
    RAISE EXCEPTION 'BP08 readiness must resolve against the current BP37 simulation tick';
  END IF;
END
$bp08_capability_dispatch$;
ROLLBACK;
SELECT 'BP08 capability qualification dispatch-readiness acceptance passed' AS result;
