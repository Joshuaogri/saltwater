-- BP06 opening 500-person cohort integration test on disposable PostgreSQL only.
BEGIN;
DO $$
DECLARE
  v_members jsonb;
  v_bad jsonb;
  v_blocked boolean;
  v_result integer;
  v_people_before integer;
BEGIN
  SELECT jsonb_agg(jsonb_build_object(
    'candidate_ref','SWPSEED-'||lpad(n::text,6,'0'),
    'personnel_category',CASE
      WHEN n<=398 THEN 'sworn_officer'
      WHEN n<=418 THEN 'reserve'
      ELSE 'civilian_employee'
    END,
    'service_number','SWP-'||lpad(n::text,8,'0')
  ) ORDER BY n)
  INTO v_members
  FROM generate_series(1,500) AS n;

  SELECT count(*) INTO v_people_before FROM sw_people.person;

  v_blocked:=false;
  BEGIN
    PERFORM sw_police.provision_opening_personnel_cohort(
      v_members-499,'BP06-DISPOSABLE-COHORT','system:bp06-disposable-test',
      'BP06-DISPOSABLE-APPROVAL','BP06-DISPOSABLE-APPROVAL',repeat('a',64)
    );
  EXCEPTION WHEN raise_exception THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION '499-member cohort must be rejected'; END IF;

  v_bad:=jsonb_set(v_members,'{0,personnel_category}','"civilian_employee"'::jsonb);
  v_blocked:=false;
  BEGIN
    PERFORM sw_police.provision_opening_personnel_cohort(
      v_bad,'BP06-DISPOSABLE-COHORT','system:bp06-disposable-test',
      'BP06-DISPOSABLE-APPROVAL','BP06-DISPOSABLE-APPROVAL',repeat('a',64)
    );
  EXCEPTION WHEN raise_exception THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'wrong sworn/civilian split must be rejected'; END IF;

  v_bad:=jsonb_set(v_members,'{0,service_number}','"SWP-99999999"'::jsonb);
  v_blocked:=false;
  BEGIN
    PERFORM sw_police.provision_opening_personnel_cohort(
      v_bad,'BP06-DISPOSABLE-COHORT','system:bp06-disposable-test',
      'BP06-DISPOSABLE-APPROVAL',repeat('a',64)
    );
  EXCEPTION WHEN raise_exception THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'candidate/service-number mismatch must be rejected'; END IF;

  v_bad:=jsonb_set(
    jsonb_set(v_members,'{0,candidate_ref}','"SWPSEED-999999"'::jsonb),
    '{0,service_number}','"SWP-99999999"'::jsonb
  );
  v_blocked:=false;
  BEGIN
    PERFORM sw_police.provision_opening_personnel_cohort(
      v_bad,'BP06-DISPOSABLE-COHORT','system:bp06-disposable-test',
      'BP06-DISPOSABLE-APPROVAL',repeat('a',64)
    );
  EXCEPTION WHEN raise_exception THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'missing BP03 person identity must be rejected'; END IF;

  v_result:=sw_police.provision_opening_personnel_cohort(
    v_members,'BP06-DISPOSABLE-COHORT','system:bp06-disposable-test',
    'BP06-DISPOSABLE-APPROVAL','BP06-DISPOSABLE-APPROVAL',repeat('a',64)
  );
  IF v_result<>500 THEN RAISE EXCEPTION 'expected 500 personnel records, got %',v_result; END IF;

  IF (SELECT count(*) FROM sw_police.personnel)<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement)<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event)<>500
     OR (SELECT count(*) FROM sw_police.service_number_history)<>500
     OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member)<>500
     OR (SELECT count(*) FROM sw_police.personnel WHERE service_number IS NOT NULL)<>500 THEN
    RAISE EXCEPTION 'BP06 500-person cohort tables do not reconcile';
  END IF;

  IF (SELECT count(*) FROM sw_police.personnel WHERE personnel_category='sworn_officer')<>398
     OR (SELECT count(*) FROM sw_police.personnel WHERE personnel_category='reserve')<>20
     OR (SELECT count(*) FROM sw_police.personnel WHERE personnel_category='civilian_employee')<>82 THEN
    RAISE EXCEPTION 'BP06 personnel category split is incorrect';
  END IF;

  IF (SELECT count(*) FROM sw_police.opening_personnel_cohort_member
      WHERE candidate_ref BETWEEN 'SWPSEED-000419' AND 'SWPSEED-000452'
        AND personnel_category='civilian_employee')<>34 THEN
    RAISE EXCEPTION 'all 34 Academy employees must be in the 82 civilian personnel records';
  END IF;

  IF (SELECT count(*) FROM sw_police.personnel
      WHERE service_classification='sworn')<>418
     OR (SELECT count(*) FROM sw_police.personnel
      WHERE service_classification='civilian')<>82 THEN
    RAISE EXCEPTION 'BP06 sworn/civilian service classification split is incorrect';
  END IF;

  IF (SELECT count(*) FROM sw_police.personnel_service_engagement
      WHERE service_state='active' AND is_primary=true)<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_event
      WHERE event_kind='appointed' AND new_state='active')<>500 THEN
    RAISE EXCEPTION 'BP06 active service engagements/events are incomplete';
  END IF;

  IF (SELECT count(*) FROM sw_people.person)<>v_people_before+500
     OR (SELECT count(*) FROM sw_people.population_state WHERE active_police_service=true)<>500 THEN
    RAISE EXCEPTION 'BP06 must not create or mutate BP03 people/population state';
  END IF;

  v_result:=sw_police.provision_opening_personnel_cohort(
    v_members,'BP06-DISPOSABLE-COHORT','system:bp06-disposable-test',
    'BP06-DISPOSABLE-APPROVAL',repeat('a',64)
  );
  IF v_result<>500 OR (SELECT count(*) FROM sw_police.personnel)<>500 THEN
    RAISE EXCEPTION 'BP06 cohort idempotent replay failed';
  END IF;

  IF to_regclass('sw_police.authorised_post') IS NOT NULL THEN
    RAISE EXCEPTION 'BP06 cohort provisioning must not create BP05 post records';
  END IF;
END $$;
COMMIT;
