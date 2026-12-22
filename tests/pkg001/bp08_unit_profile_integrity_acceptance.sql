\set ON_ERROR_STOP on
DO $bp08_unit_profile_integrity$
DECLARE
 v_count integer;
 v_constraint text;
BEGIN
 IF (SELECT count(*) FROM sw_police.unit_profile)<>31
 OR EXISTS(SELECT 1 FROM sw_police.unit_profile
  WHERE length(btrim(unit_type_code))<2 OR length(btrim(mandate))<3
   OR length(btrim(prohibited_functions))<3 OR cardinality(capability_codes)=0
   OR array_position(capability_codes,NULL) IS NOT NULL) THEN
  RAISE EXCEPTION 'all 31 canonical unit profiles must retain a meaningful type, mandate, prohibited-function boundary and capability catalogue';
 END IF;
 SELECT count(*) INTO v_count FROM pg_constraint
 WHERE conrelid='sw_police.unit_profile'::regclass AND contype='c'
  AND conname IN ('unit_profile_type_nonempty','unit_profile_mandate_nonempty',
   'unit_profile_prohibited_functions_nonempty','unit_profile_capability_codes_nonempty');
 IF v_count<>4 THEN RAISE EXCEPTION 'unit profile integrity constraints are incomplete'; END IF;

 -- UNIT-001: every canonical unit must have exactly one live administrative
 -- parent, and that parent must be an active BP05 division. A valid unit
 -- profile alone is not sufficient if its organisational ownership is orphaned.
 IF (SELECT count(*) FROM sw_police.unit_profile)<>31
    OR EXISTS (
      SELECT u.unit_id
      FROM sw_police.unit_profile u
      LEFT JOIN LATERAL (
        SELECT r.to_component_id
        FROM sw_police.organisation_reporting_at_tick(0) r
        WHERE r.from_component_id=u.unit_id
          AND r.relationship_type='administrative'
      ) parent ON true
      LEFT JOIN sw_police.organisation_component_at_tick(0) parent_component
        ON parent_component.component_id=parent.to_component_id
      WHERE parent.to_component_id IS NULL
         OR parent_component.component_type<>'division'
         OR parent_component.activation_status<>'active'
      GROUP BY u.unit_id
      HAVING count(parent.to_component_id)<>1
         OR count(parent.to_component_id) FILTER (
              WHERE parent_component.component_type='division'
                AND parent_component.activation_status='active'
            )<>1
    ) THEN
   RAISE EXCEPTION 'every BP08 unit must have exactly one active BP05 division as its administrative parent';
 END IF;
 SELECT pg_get_constraintdef(oid) INTO v_constraint FROM pg_constraint
 WHERE conrelid='sw_police.unit_profile'::regclass AND conname='unit_profile_mandate_nonempty';
 IF position('btrim' IN v_constraint)=0 OR position('1000' IN v_constraint)=0 THEN
  RAISE EXCEPTION 'unit mandate must be non-empty and bounded';
 END IF;
END
$bp08_unit_profile_integrity$;
SELECT 'BP08 unit-profile mandate/type and BP05 parent-boundary acceptance passed' AS result;
