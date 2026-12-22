-- NPC Director assigns opening BP02 district responsibilities to all 31
-- city-state units. Patrol owns primary coverage; specialist units support.
BEGIN;

CREATE FUNCTION sw_police.materialise_bp08_opening_geographic_responsibilities(
  p_chief_personnel_id uuid,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_geo,sw_runtime,sw_player,sw_people
AS $bp08_opening_geography$
DECLARE
  v_tick bigint;
  v_term_id uuid;
  v_unit record;
  v_district record;
  v_kind text;
  v_actor text;
  v_authority text;
  v_reason text;
  v_source text;
  v_key text;
  v_id uuid;
  v_count integer:=0;
BEGIN
  IF p_chief_personnel_id IS NULL
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 120
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 120 THEN
    RAISE EXCEPTION 'opening geography materialisation requires Chief authority and complete provenance';
  END IF;

  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present
  FOR UPDATE;
  IF v_tick<>0 THEN
    RAISE EXCEPTION 'opening geographic responsibilities are limited to tick zero';
  END IF;

  SELECT t.term_id INTO STRICT v_term_id
  FROM sw_police.chief_term t
  JOIN sw_police.career_post_appointment a
    ON a.position_appointment_id=t.position_appointment_id
   AND a.personnel_id=t.personnel_id
   AND a.appointment_type='substantive'
   AND a.effective_from_tick<=0
   AND (a.effective_to_tick IS NULL OR a.effective_to_tick>=0)
  JOIN sw_police.career_episode ce
    ON ce.career_id=a.career_id AND ce.personnel_id=a.personnel_id
   AND ce.player_id IS NULL AND ce.career_status='active'
  WHERE t.personnel_id=p_chief_personnel_id
    AND t.term_number=1 AND t.starts_at_tick=0
    AND t.renewal_of_term_id IS NULL
    AND NOT EXISTS(SELECT 1 FROM sw_police.chief_term_event e
      WHERE e.term_id=t.term_id
        AND e.event_kind IN ('term_ended_retirement','term_ended_terminal'));

  IF (SELECT count(*) FROM sw_police.unit_profile
      WHERE lifecycle_state='active' AND geographic_scope='SALTWATER_CITY_STATE')<>31 THEN
    RAISE EXCEPTION 'opening geographic allocation requires all 31 active city-state units';
  END IF;
  IF (SELECT count(*) FROM sw_geo.bp02_district
      WHERE source_id IN ('SW-D01','SW-D02','SW-D03','SW-D04','SW-D05','SW-D06','SW-D07','SW-D08'))<>8 THEN
    RAISE EXCEPTION 'approved BP02 SW-GEO-V1 eight-district source geometry is not materialised';
  END IF;

  FOR v_unit IN
    SELECT u.unit_id,u.mandate,d.delegate_personnel_id,p.person_id
    FROM sw_police.unit_profile u
    JOIN sw_police.bp08_opening_command_delegation d
      ON d.unit_id=u.unit_id
     AND d.authority_code='geographic_responsibility_assign'
     AND sw_police.bp08_opening_command_authority_at_tick(
       d.unit_id,d.delegate_personnel_id,d.authority_code,0::bigint
     )
    JOIN sw_police.personnel p ON p.personnel_id=d.delegate_personnel_id
    WHERE u.lifecycle_state='active'
      AND u.geographic_scope='SALTWATER_CITY_STATE'
    ORDER BY u.unit_id
  LOOP
    v_actor:='officer-person:'||v_unit.person_id::text;
    v_authority:='BP08-OPENING:'||v_unit.unit_id||':geographic_responsibility_assign';
    FOR v_district IN
      SELECT source_id,name
      FROM sw_geo.bp02_district
      WHERE source_id IN ('SW-D01','SW-D02','SW-D03','SW-D04','SW-D05','SW-D06','SW-D07','SW-D08')
        AND (
          v_unit.unit_id NOT IN ('SWPS-UNIT-PORT','SWPS-UNIT-MARITIME')
          OR source_id IN ('SW-D04','SW-D08')
        )
      ORDER BY source_id
    LOOP
      v_kind:=CASE WHEN v_unit.unit_id='SWPS-UNIT-PATROL' THEN 'primary' ELSE 'support' END;
      v_reason:=CASE
        WHEN v_unit.unit_id='SWPS-UNIT-PATROL'
          THEN 'NPC Director opening primary patrol responsibility for BP02 district '||v_district.name||'.'
        WHEN v_unit.unit_id IN ('SWPS-UNIT-PORT','SWPS-UNIT-MARITIME')
          THEN 'NPC Director opening port and maritime support responsibility for BP02 district '||v_district.name||'.'
        WHEN v_unit.unit_id='SWPS-UNIT-TRAFFIC'
          THEN 'NPC Director opening traffic and road-safety support responsibility for BP02 district '||v_district.name||'.'
        ELSE 'NPC Director opening city-state specialist support responsibility for BP02 district '||v_district.name||'.'
      END;
      v_source:=p_source_ref||':'||v_unit.unit_id||':'||v_district.source_id;
      v_key:=p_idempotency_key||':'||v_unit.unit_id||':'||v_district.source_id;
      v_id:=md5('BP08-OPENING-GEO|'||v_unit.unit_id||'|'||v_district.source_id||'|'||v_kind)::uuid;

      PERFORM 1
      FROM sw_police.assign_unit_geographic_responsibility(
        v_id,v_unit.unit_id,
        'bp02:bp02_district:'||v_district.source_id,
        'SW-GEO-V1',v_kind,0::bigint,
        v_actor,v_authority,v_reason,v_source,v_key
      );
      v_count:=v_count+1;
    END LOOP;
  END LOOP;

  IF v_count<>236 THEN
    RAISE EXCEPTION 'opening geographic responsibility allocation expected 236 district/unit assignments, created %',v_count;
  END IF;
  RETURN v_count;
END
$bp08_opening_geography$;

REVOKE ALL ON FUNCTION sw_police.materialise_bp08_opening_geographic_responsibilities(uuid,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.materialise_bp08_opening_geographic_responsibilities(uuid,text,text,text)
  TO sw_game_command;

COMMENT ON FUNCTION sw_police.materialise_bp08_opening_geographic_responsibilities(uuid,text,text,text) IS
 'NPC Director opening geographic allocation against the imported SW-GEO-V1 source districts. Patrol receives primary responsibility for all eight districts; Traffic and citywide specialist units receive support; Port and Maritime support the two harbour districts. Uses only the approved per-unit geographic-assignment delegations and the existing BP08 writer.';

COMMIT;
