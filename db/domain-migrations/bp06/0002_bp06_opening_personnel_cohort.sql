-- BP06 opening 500-person personnel cohort provisioning.
-- Links existing BP03 police-person identities to BP06 personnel dossiers only.
-- Does not create people, change population state, fill BP05 posts, or create BP07/BP08 records.
BEGIN;

CREATE TABLE sw_police.opening_personnel_cohort (
  cohort_code text PRIMARY KEY CHECK (cohort_code='OPENING-POLICE-500'),
  member_manifest jsonb NOT NULL CHECK
    (jsonb_typeof(member_manifest)='array' AND jsonb_array_length(member_manifest)=500),
  manifest_sha256 text NOT NULL CHECK (manifest_sha256 ~ '^[0-9a-f]{64}$'),
  member_count smallint NOT NULL CHECK (member_count=500),
  effective_tick bigint NOT NULL CHECK (effective_tick=0),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  actor_ref text NOT NULL CHECK (length(btrim(actor_ref)) BETWEEN 1 AND 120),
  authority_ref text NOT NULL CHECK (length(btrim(authority_ref)) BETWEEN 1 AND 200),
  approval_reference text NOT NULL CHECK (length(btrim(approval_reference)) BETWEEN 1 AND 200),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE sw_police.opening_personnel_cohort_member (
  cohort_code text NOT NULL REFERENCES sw_police.opening_personnel_cohort(cohort_code),
  candidate_ref text NOT NULL UNIQUE CHECK (candidate_ref ~ '^SWPSEED-[0-9]{6}$'),
  person_id integer NOT NULL UNIQUE REFERENCES sw_people.person(person_id),
  personnel_id uuid NOT NULL UNIQUE REFERENCES sw_police.personnel(personnel_id),
  personnel_category text NOT NULL CHECK (personnel_category IN
    ('sworn_officer','reserve','civilian_employee')),
  service_number text NOT NULL UNIQUE CHECK (service_number ~ '^SWP-[0-9]{8} text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number,
    'academy_file_ref',x.academy_file_ref
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;


  IF (SELECT count(*) FROM jsonb_to_recordset(v_manifest) AS x(
        candidate_ref text,personnel_category text,service_number text,academy_file_ref text
      ) WHERE academy_file_ref IS NOT NULL)<>34
     OR (SELECT count(DISTINCT academy_file_ref) FROM jsonb_to_recordset(v_manifest) AS x(
        candidate_ref text,personnel_category text,service_number text,academy_file_ref text
      ) WHERE academy_file_ref IS NOT NULL)<>34
     OR EXISTS (
       SELECT 1 FROM jsonb_to_recordset(v_manifest) AS x(
         candidate_ref text,personnel_category text,service_number text,academy_file_ref text
       )
       WHERE (substring(x.candidate_ref from 'SWPSEED-([0-9]{6})

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,x.academy_file_ref,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_file_reference
         WHERE section_code='academy_personnel_file' AND record_owner='BP32')<>34
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  academy_file_ref text UNIQUE CHECK (academy_file_ref IS NULL OR academy_file_ref ~ '^APF-[0-9]{3} text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),8,'0')
       OR (x.academy_file_ref IS NOT NULL AND x.academy_file_ref !~ '^APF-[0-9]{3}
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  academy_file_ref text UNIQUE CHECK (academy_file_ref IS NULL OR academy_file_ref ~ '^APF-[0-9]{3} text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
)
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  academy_file_ref text UNIQUE CHECK (academy_file_ref IS NULL OR academy_file_ref ~ '^APF-[0-9]{3} text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
)::integer BETWEEN 419 AND 452
              AND (x.academy_file_ref IS NULL
                   OR x.academy_file_ref <> 'APF-'||lpad((substring(x.candidate_ref from 'SWPSEED-([0-9]{6})

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  academy_file_ref text UNIQUE CHECK (academy_file_ref IS NULL OR academy_file_ref ~ '^APF-[0-9]{3} text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),8,'0')
       OR (x.academy_file_ref IS NOT NULL AND x.academy_file_ref !~ '^APF-[0-9]{3}
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  academy_file_ref text UNIQUE CHECK (academy_file_ref IS NULL OR academy_file_ref ~ '^APF-[0-9]{3} text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
)
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  academy_file_ref text UNIQUE CHECK (academy_file_ref IS NULL OR academy_file_ref ~ '^APF-[0-9]{3} text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
)::integer-418)::text,3,'0')
                   OR x.personnel_category<>'civilian_employee'))
          OR (substring(x.candidate_ref from 'SWPSEED-([0-9]{6})

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  academy_file_ref text UNIQUE CHECK (academy_file_ref IS NULL OR academy_file_ref ~ '^APF-[0-9]{3} text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),8,'0')
       OR (x.academy_file_ref IS NOT NULL AND x.academy_file_ref !~ '^APF-[0-9]{3}
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  academy_file_ref text UNIQUE CHECK (academy_file_ref IS NULL OR academy_file_ref ~ '^APF-[0-9]{3} text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
)
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  academy_file_ref text UNIQUE CHECK (academy_file_ref IS NULL OR academy_file_ref ~ '^APF-[0-9]{3} text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
)::integer NOT BETWEEN 419 AND 452
              AND x.academy_file_ref IS NOT NULL)
     ) THEN
    RAISE EXCEPTION '34 Academy personnel file references must map one-to-one to civilian candidates 419..452';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  academy_file_ref text UNIQUE CHECK (academy_file_ref IS NULL OR academy_file_ref ~ '^APF-[0-9]{3} text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),8,'0')
       OR (x.academy_file_ref IS NOT NULL AND x.academy_file_ref !~ '^APF-[0-9]{3}
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  academy_file_ref text UNIQUE CHECK (academy_file_ref IS NULL OR academy_file_ref ~ '^APF-[0-9]{3} text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
)
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  academy_file_ref text UNIQUE CHECK (academy_file_ref IS NULL OR academy_file_ref ~ '^APF-[0-9]{3} text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  PRIMARY KEY (cohort_code,candidate_ref)
);

CREATE TRIGGER opening_personnel_cohort_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER opening_personnel_cohort_member_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_cohort_member
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.provision_opening_personnel_cohort(
  p_members jsonb,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_approval_reference text,
  p_manifest_sha256 text
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime
AS $function$
DECLARE
  v_manifest jsonb;
  v_existing_manifest jsonb;
  v_existing_sha text;
  v_existing_source text;
  v_existing_actor text;
  v_existing_authority text;
  v_existing_approval text;
  v_tick bigint;
  v_count integer;
  v_sworn integer;
  v_civilian integer;
  v_reserve integer;
  v_member record;
  v_personnel_id uuid;
  v_appointment_id uuid;
BEGIN
  IF p_members IS NULL OR jsonb_typeof(p_members)<>'array'
     OR jsonb_array_length(p_members)<>500 THEN
    RAISE EXCEPTION 'opening police personnel cohort must contain exactly 500 entries';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_approval_reference IS NULL OR length(btrim(p_approval_reference)) NOT BETWEEN 1 AND 200
     OR p_manifest_sha256 IS NULL OR p_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'opening personnel cohort provenance and manifest checksum are required';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref',x.candidate_ref,
    'personnel_category',x.personnel_category,
    'service_number',x.service_number
  ) ORDER BY x.candidate_ref)
  INTO v_manifest
  FROM jsonb_to_recordset(p_members) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );

  IF v_manifest IS NULL OR jsonb_array_length(v_manifest)<>500 THEN
    RAISE EXCEPTION 'opening cohort manifest must contain 500 well-formed records';
  END IF;

  SELECT count(*),count(DISTINCT candidate_ref),count(DISTINCT service_number)
    INTO v_count,v_sworn,v_civilian
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_count<>500 OR v_sworn<>500 OR v_civilian<>500 THEN
    RAISE EXCEPTION 'opening cohort candidate references and service numbers must be unique';
  END IF;

  SELECT count(*) FILTER (WHERE personnel_category IN ('sworn_officer','reserve')),
         count(*) FILTER (WHERE personnel_category='civilian_employee'),
         count(*) FILTER (WHERE personnel_category='reserve')
    INTO v_sworn,v_civilian,v_reserve
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text,academy_file_ref text
  );
  IF v_sworn<>418 OR v_civilian<>82 OR v_reserve<>20 THEN
    RAISE EXCEPTION 'opening cohort categories must reconcile to 418 sworn (including 20 reserves) and 82 civilian';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    WHERE x.candidate_ref IS NULL OR x.personnel_category IS NULL OR x.service_number IS NULL
       OR x.candidate_ref !~ '^SWPSEED-[0-9]{6}$'
       OR x.personnel_category NOT IN ('sworn_officer','reserve','civilian_employee')
       OR x.service_number <> 'SWP-'||lpad(substring(x.candidate_ref from 'SWPSEED-([0-9]{6})$'),8,'0')
  ) THEN
    RAISE EXCEPTION 'opening cohort candidate/category/service-number mapping is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:opening-police-cohort-v1',0));

  SELECT member_manifest,manifest_sha256,source_ref,actor_ref,authority_ref,approval_reference
    INTO v_existing_manifest,v_existing_sha,v_existing_source,v_existing_actor,v_existing_authority,v_existing_approval
  FROM sw_police.opening_personnel_cohort
  WHERE cohort_code='OPENING-POLICE-500'
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_manifest IS DISTINCT FROM v_manifest
       OR v_existing_sha IS DISTINCT FROM p_manifest_sha256
       OR v_existing_source IS DISTINCT FROM p_source_ref
       OR v_existing_actor IS DISTINCT FROM p_actor_ref
       OR v_existing_authority IS DISTINCT FROM p_authority_ref
       OR v_existing_approval IS DISTINCT FROM p_approval_reference
       OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
           WHERE cohort_code='OPENING-POLICE-500')<>500 THEN
      RAISE EXCEPTION 'opening personnel cohort exists with a different manifest or provenance';
    END IF;
    RETURN 500;
  END IF;

  SELECT world_tick INTO v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=1 AND player_present=false
    AND bootstrap_open=true AND world_tick=0
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'opening personnel cohort may only be provisioned during untouched tick-zero bootstrap';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(v_manifest) AS x(
    candidate_ref text,personnel_category text,service_number text
  )
  JOIN sw_people.person p
    ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
  JOIN sw_people.population_state ps ON ps.person_id=p.person_id
  WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true;
  IF v_count<>500 THEN
    RAISE EXCEPTION 'all 500 BP03 police identities must already exist and be active police-service members; found %',v_count;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    JOIN sw_police.personnel existing ON existing.person_id=p.person_id
  ) THEN
    RAISE EXCEPTION 'one or more opening police identities already have BP06 personnel dossiers';
  END IF;

  INSERT INTO sw_police.opening_personnel_cohort(
    cohort_code,member_manifest,manifest_sha256,member_count,effective_tick,
    source_ref,actor_ref,authority_ref,approval_reference
  ) VALUES (
    'OPENING-POLICE-500',v_manifest,p_manifest_sha256,500,0,
    p_source_ref,p_actor_ref,p_authority_ref,p_approval_reference
  );

  FOR v_member IN
    SELECT x.candidate_ref,x.personnel_category,x.service_number,p.person_id
    FROM jsonb_to_recordset(v_manifest) AS x(
      candidate_ref text,personnel_category text,service_number text
    )
    JOIN sw_people.person p
      ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
    ORDER BY x.candidate_ref
  LOOP
    v_personnel_id:=gen_random_uuid();
    v_appointment_id:=gen_random_uuid();

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
    ) VALUES (
      v_personnel_id,v_member.person_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve') THEN 'sworn' ELSE 'civilian' END,
      'serving','verified',v_tick,
      'SW-OPENING-POLICE-PERSONNEL-V1:'||v_member.candidate_ref,p_actor_ref
    );

    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref,authority_ref
    ) VALUES (
      v_appointment_id,v_personnel_id,v_member.personnel_category,
      CASE WHEN v_member.personnel_category IN ('sworn_officer','reserve')
           THEN 'direct_entry' ELSE 'civilian_appointment' END,
      'active',true,v_tick,
      'SW-OPENING-POLICE-APPOINTMENT-V1:'||v_member.candidate_ref,p_authority_ref
    );

    INSERT INTO sw_police.personnel_service_event(
      personnel_id,appointment_id,event_kind,new_state,effective_tick,
      actor_ref,authority_ref,source_ref,reason
    ) VALUES (
      v_personnel_id,v_appointment_id,'appointed','active',v_tick,
      p_actor_ref,p_authority_ref,
      'SW-OPENING-POLICE-SERVICE-EVENT-V1:'||v_member.candidate_ref,
      'Opening police personnel service engagement provisioned from the approved BP03 cohort manifest'
    );

    INSERT INTO sw_police.service_number_history(
      personnel_id,service_number,event_kind,effective_tick,source_ref
    ) VALUES (
      v_personnel_id,v_member.service_number,'issued',v_tick,
      'SW-OPENING-POLICE-SERVICE-NUMBER-V1:'||v_member.candidate_ref
    );

    INSERT INTO sw_police.opening_personnel_cohort_member(
      cohort_code,candidate_ref,person_id,personnel_id,personnel_category,
      service_number,source_ref
    ) VALUES (
      'OPENING-POLICE-500',v_member.candidate_ref,v_member.person_id,
      v_personnel_id,v_member.personnel_category,v_member.service_number,
      'SW-OPENING-POLICE-COHORT-MEMBER-V1:'||v_member.candidate_ref
    );
  END LOOP;

  SELECT count(*) INTO v_count
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_count<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event e
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.service_number_history h
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500')<>500
     OR (SELECT count(*) FROM sw_police.personnel p
         JOIN sw_police.opening_personnel_cohort_member m USING (personnel_id)
         WHERE m.cohort_code='OPENING-POLICE-500'
           AND p.service_number=m.service_number)<>500 THEN
    RAISE EXCEPTION 'BP06 opening cohort did not fully reconcile all 500 personnel, engagements, events and service numbers';
  END IF;
  RETURN v_count;
END
$function$;

REVOKE ALL ON TABLE sw_police.opening_personnel_cohort,
  sw_police.opening_personnel_cohort_member
  FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.provision_opening_personnel_cohort(jsonb,text,text,text,text)
  TO sw_police_personnel_owner;

COMMIT;
