\set ON_ERROR_STOP on
-- BP05 architecture controls: run after proposals 0023 and 0041 on disposable PostgreSQL.
-- Also triggers the focused BP05-only CI workflow, independent of PKG-001's long benchmark.
DO $bp05$
DECLARE
  v_rejected boolean;
  v_count integer;
  v_personnel_exists boolean;
BEGIN
  IF (SELECT count(*) FROM sw_police.organisation_component_at_tick(0))<>48 THEN
    RAISE EXCEPTION 'effective-time component snapshot must resolve all 48 initial components';
  END IF;
  IF (SELECT count(*) FROM sw_police.organisation_component_at_tick(-1))<>0 THEN
    RAISE EXCEPTION 'negative component snapshot tick must return no rows';
  END IF;
  IF (SELECT count(*) FROM sw_police.organisation_reporting_at_tick(0))<>47 THEN
    RAISE EXCEPTION 'initial reporting snapshot must contain 47 parent relationships';
  END IF;

  IF (SELECT count(*) FROM sw_police.police_function_definition)<>16
     OR (SELECT count(*) FROM sw_police.police_function_coverage)<>16 THEN
    RAISE EXCEPTION 'all 16 BP05 functional domains must have a definition and accountable coverage';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_police.police_function_definition f
    LEFT JOIN sw_police.police_function_coverage c
      ON c.function_code=f.function_code
     AND c.effective_from_tick<=0
     AND (c.effective_to_tick IS NULL OR c.effective_to_tick>=0)
    WHERE f.critical
    GROUP BY f.function_code
    HAVING count(c.coverage_id)<>1
  ) THEN
    RAISE EXCEPTION 'each critical police function must have exactly one accountable coverage record at tick zero';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_police.police_function_coverage c
    LEFT JOIN sw_police.organisation_component o ON o.component_id=c.accountable_owner_component_id
    LEFT JOIN sw_police.organisation_component p ON p.component_id=c.operational_performer_component_id
    LEFT JOIN sw_police.organisation_component s ON s.component_id=c.supervisor_component_id
    WHERE o.component_id IS NULL OR p.component_id IS NULL OR s.component_id IS NULL
  ) THEN
    RAISE EXCEPTION 'functional coverage contains an unresolved owner, performer or supervisor';
  END IF;
  IF (SELECT count(*) FROM sw_police.police_function_support)<20 THEN
    RAISE EXCEPTION 'functional coverage support relationships are incomplete';
  END IF;
  IF (SELECT count(*) FROM sw_police.position_reporting_relationship
      WHERE relationship_type='direct_line_management' AND effective_to_tick IS NULL)<>523 THEN
    RAISE EXCEPTION 'all 523 non-Chief authorised posts must have one current line supervisor';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_police.authorised_post p
    JOIN sw_police.position_definition d USING(position_id)
    LEFT JOIN sw_police.position_reporting_relationship r
      ON r.subordinate_post_id=p.post_id
     AND r.relationship_type='direct_line_management'
     AND r.effective_to_tick IS NULL
    WHERE d.position_code<>'CHIEF_OF_POLICE' AND r.relationship_id IS NULL
  ) THEN
    RAISE EXCEPTION 'a non-Chief authorised post has no structural line supervisor';
  END IF;
  IF (SELECT count(*) FROM sw_police.structure_change_event WHERE change_kind='initial_establishment')<>1 THEN
    RAISE EXCEPTION 'initial organisational establishment must have one immutable change event';
  END IF;

  -- A parent/command edge that closes a cycle must be rejected.
  v_rejected:=false;
  BEGIN
    INSERT INTO sw_police.reporting_relationship(
      relationship_id,from_component_id,to_component_id,relationship_type,
      effective_from_tick,source_ref,authority_ref,actor_ref,reason
    ) VALUES (
      'BP05-TEST-CYCLE','SWPS-DEP-001','SWPS-CMD-EXEC','command',
      0,'BP05-TEST','BP05-TEST','test:bp05','cycle rejection test'
    );
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'circular command relationship was not rejected';
  END IF;

  -- The same typed relationship cannot be active twice over an overlapping interval.
  v_rejected:=false;
  BEGIN
    INSERT INTO sw_police.reporting_relationship(
      relationship_id,from_component_id,to_component_id,relationship_type,
      effective_from_tick,source_ref,authority_ref,actor_ref,reason
    ) VALUES (
      'BP05-TEST-DUPLICATE','SWPS-CMD-EXEC','SWPS-DEP-001','command',
      1,'BP05-TEST','BP05-TEST','test:bp05','overlap rejection test'
    );
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'overlapping duplicate reporting relationship was not rejected';
  END IF;

  -- The Deputy-to-Chief reporting chain must not be reversed into a cycle.
  v_rejected:=false;
  BEGIN
    INSERT INTO sw_police.position_reporting_relationship(
      relationship_id,subordinate_post_id,supervisor_post_id,relationship_type,
      effective_from_tick,relationship_scope,authority_ref,actor_ref,reason,source_ref
    ) VALUES (
      'BP05-TEST-POST-CYCLE',
      'SWPS-POST-SWPS-DIV-EXEC-SWPS-POS-CHIEF-001',
      'SWPS-POST-SWPS-DIV-EXEC-SWPS-POS-DEPUTY-001',
      'direct_line_management',0,'SERVICE_WIDE','BP05-TEST','test:bp05',
      'cycle rejection test','BP05-TEST'
    );
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'circular post-level reporting relationship was not rejected';
  END IF;

  -- A post cannot receive two overlapping primary line supervisors.
  v_rejected:=false;
  BEGIN
    INSERT INTO sw_police.position_reporting_relationship(
      relationship_id,subordinate_post_id,supervisor_post_id,relationship_type,
      effective_from_tick,relationship_scope,authority_ref,actor_ref,reason,source_ref
    ) VALUES (
      'BP05-TEST-POST-DUPLICATE',
      'SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-PATROL-001',
      'SWPS-POST-SWPS-DIV-EXEC-SWPS-POS-CHIEF-001',
      'direct_line_management',1,'COMPONENT','BP05-TEST','test:bp05',
      'duplicate supervisor rejection test','BP05-TEST'
    );
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'overlapping duplicate post supervisor was not rejected';
  END IF;

  -- A finite task/operational link appears only within its effective interval.
  INSERT INTO sw_police.reporting_relationship(
    relationship_id,from_component_id,to_component_id,relationship_type,
    effective_from_tick,effective_to_tick,relationship_scope,source_ref,
    authority_ref,actor_ref,reason
  ) VALUES (
    'BP05-TEST-TEMPORAL','SWPS-UNIT-PATROL','SWPS-DIV-UNIFORM','operational_command',
    1,2,'TASK','BP05-TEST','BP05-TEST','test:bp05','temporal relationship test'
  );
  IF (SELECT count(*) FROM sw_police.organisation_reporting_at_tick(0))<>47
     OR (SELECT count(*) FROM sw_police.organisation_reporting_at_tick(1))<>48
     OR (SELECT count(*) FROM sw_police.organisation_reporting_at_tick(3))<>47 THEN
    RAISE EXCEPTION 'reporting relationships do not resolve against their effective tick intervals';
  END IF;

  -- Structure-change records are append-only.
  v_rejected:=false;
  BEGIN
    UPDATE sw_police.structure_change_event
       SET reason='tampered'
     WHERE change_kind='initial_establishment';
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'structure-change history mutation was not rejected';
  END IF;

  IF (SELECT count(*) FROM sw_police.authorised_post)<>524
     OR (SELECT count(*) FROM sw_police.authorised_post WHERE post_status='vacant')<>524 THEN
    RAISE EXCEPTION 'BP05 architecture controls must not fabricate staffing or change the 524-post vacant establishment';
  END IF;
  IF to_regclass('sw_police.personnel') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM sw_police.personnel)' INTO v_personnel_exists;
    IF v_personnel_exists THEN
      RAISE EXCEPTION 'BP05 architecture controls must not fabricate staffing or change the 524-post vacant establishment';
    END IF;
  END IF;
END
$bp05$;
SELECT 'BP05 temporal architecture and functional coverage acceptance passed' AS result;
