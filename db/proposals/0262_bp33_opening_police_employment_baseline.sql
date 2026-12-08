-- BP33 opening employment baseline for the canonical Saltwater Police Service.
-- Reuses the existing 500 BP03/BP06 personnel identities; creates no people or ranks.
BEGIN;

CREATE FUNCTION sw_hr.materialise_opening_police_employment(
  p_chief_personnel_id uuid,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_hr,sw_police,sw_people,sw_property,sw_runtime,sw_player
AS $bp33_opening_employment$
DECLARE
  v_tick bigint;
  v_term_id uuid;
  v_count integer:=0;
  v_row record;
  v_existing sw_hr.employment%ROWTYPE;
  v_employment_id text;
  v_role_title text;
  v_source text;
  v_key text;
  v_actor text:='NPC-DIRECTOR:BP33:OPENING-EMPLOYMENT';
BEGIN
  IF p_chief_personnel_id IS NULL
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
    RAISE EXCEPTION 'opening employment baseline requires the initial Chief and complete provenance';
  END IF;

  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present
  FOR UPDATE;
  IF v_tick<>0 THEN
    RAISE EXCEPTION 'opening employment baseline is limited to tick zero';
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
    ON ce.career_id=a.career_id
   AND ce.personnel_id=a.personnel_id
   AND ce.player_id IS NULL
   AND ce.career_status='active'
  WHERE t.personnel_id=p_chief_personnel_id
    AND t.term_number=1 AND t.starts_at_tick=0
    AND t.renewal_of_term_id IS NULL
    AND NOT EXISTS(SELECT 1 FROM sw_police.chief_term_event e
      WHERE e.term_id=t.term_id
        AND e.event_kind IN ('term_ended_retirement','term_ended_terminal'));

  INSERT INTO sw_property.organisation(
    organisation_id,display_name,organisation_type,registered_city,status,source_dataset
  ) VALUES (
    'SWPS-DEP-001','Saltwater Police Service','public_safety_agency',
    'Saltwater','active','saltwater-fictional-canon'
  ) ON CONFLICT(organisation_id) DO NOTHING;

  IF NOT EXISTS(
    SELECT 1 FROM sw_property.organisation o
    WHERE o.organisation_id='SWPS-DEP-001'
      AND o.display_name='Saltwater Police Service'
      AND o.status='active'
  ) THEN
    RAISE EXCEPTION 'BP04 employer organisation SWPS-DEP-001 conflicts with the canonical Saltwater Police Service';
  END IF;

  FOR v_row IN
    SELECT p.personnel_id,p.person_id,service.personnel_category,
           COALESCE(position.position_title,
             CASE service.personnel_category
               WHEN 'sworn_officer' THEN 'Police Constable (Unposted Opening Cohort)'
               ELSE 'Police Staff (Opening Cohort)'
             END) AS role_title
    FROM sw_police.personnel p
    JOIN LATERAL sw_police.personnel_service_at_tick(p.personnel_id,0::bigint) service
      ON service.service_state='active'
    JOIN sw_police.career_episode ce
      ON ce.personnel_id=p.personnel_id
     AND ce.player_id IS NULL
     AND ce.career_status='active'
     AND ce.started_tick<=0
    LEFT JOIN LATERAL (
      SELECT position.position_title
      FROM sw_police.career_post_appointment a
      JOIN sw_police.authorised_post post ON post.post_id=a.post_id
      JOIN sw_police.position_definition position ON position.position_id=post.position_id
      WHERE a.personnel_id=p.personnel_id
        AND a.career_id=ce.career_id
        AND a.appointment_type='substantive'
        AND a.effective_from_tick<=0
        AND (a.effective_to_tick IS NULL OR a.effective_to_tick>=0)
      ORDER BY a.effective_from_tick DESC,a.position_appointment_id
      LIMIT 1
    ) position ON true
    WHERE p.service_status='active'
      AND NOT EXISTS(SELECT 1 FROM sw_player.identity_binding b WHERE b.person_id=p.person_id)
    ORDER BY p.personnel_id
  LOOP
    v_employment_id:='SWPS-EMP-OPENING-'||v_row.personnel_id::text;
    v_source:='BP33:OPENING:POLICE-EMPLOYMENT:'||v_row.personnel_id::text;
    v_key:='BP33:OPENING:POLICE-EMPLOYMENT:'||v_row.personnel_id::text;

    SELECT * INTO v_existing FROM sw_hr.employment
    WHERE employment_id=v_employment_id;
    IF FOUND THEN
      IF v_existing.person_id<>v_row.person_id
         OR v_existing.employer_organisation_id<>'SWPS-DEP-001'
         OR v_existing.role_title<>v_row.role_title
         OR v_existing.employment_status<>'active'
         OR v_existing.effective_from_tick<>0
         OR v_existing.recorded_tick<>0
         OR v_existing.source_ref<>v_source
         OR v_existing.actor_ref<>v_actor
         OR v_existing.evidence_class<>'generated_fictional_canon'
         OR v_existing.idempotency_key<>v_key THEN
        RAISE EXCEPTION 'opening BP33 employment identity conflicts for personnel %',v_row.personnel_id;
      END IF;
    ELSE
      INSERT INTO sw_hr.employment(
        employment_id,person_id,employer_organisation_id,role_title,
        employment_status,effective_from_tick,recorded_tick,source_ref,
        actor_ref,evidence_class,idempotency_key
      ) VALUES (
        v_employment_id,v_row.person_id,'SWPS-DEP-001',v_row.role_title,
        'active',0,0,v_source,v_actor,'generated_fictional_canon',v_key
      );
    END IF;

    INSERT INTO sw_hr.employment_event(
      employment_id,event_type,effective_tick,recorded_tick,actor_ref,
      source_ref,idempotency_key,event_payload
    ) VALUES (
      v_employment_id,'employment_started',0,0,v_actor,v_source,
      'BP33:OPENING:EMPLOYMENT-START:'||v_row.personnel_id::text,
      jsonb_build_object('personnel_id',v_row.personnel_id,
        'personnel_category',v_row.personnel_category,
        'employer_organisation_id','SWPS-DEP-001',
        'opening_baseline',true,'reason',p_reason,'chief_term_id',v_term_id)
    ) ON CONFLICT(employment_id,idempotency_key) DO NOTHING;

    v_count:=v_count+1;
  END LOOP;

  IF v_count<>500 THEN
    RAISE EXCEPTION 'opening BP33 employment baseline expected 500 active NPC personnel, found %',v_count;
  END IF;

  RETURN v_count;
END
$bp33_opening_employment$;

REVOKE ALL ON FUNCTION sw_hr.materialise_opening_police_employment(uuid,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_hr.materialise_opening_police_employment(uuid,text,text,text)
  TO sw_game_command;

COMMENT ON FUNCTION sw_hr.materialise_opening_police_employment(uuid,text,text,text) IS
 'Idempotently links the existing 500 BP03/BP06 opening police personnel to the canonical Saltwater Police Service employer at tick zero. Creates no identities, ranks or appointments; records append-only BP33 employment start events with generated-fictional-canon provenance. Requires the active initial BP05 Chief and running tick-zero simulation.';

COMMIT;
