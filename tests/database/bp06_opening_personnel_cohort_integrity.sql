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
    'service_number','SWP-'||lpad(n::text,8,'0'),
    'academy_file_ref',CASE WHEN n BETWEEN 419 AND 452 THEN 'APF-'||lpad((n-418)::text,3,'0') ELSE NULL END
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
      'BP06-DISPOSABLE-APPROVAL','BP06-DISPOSABLE-APPROVAL',repeat('a',64)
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
      'BP06-DISPOSABLE-APPROVAL','BP06-DISPOSABLE-APPROVAL',repeat('a',64)
    );
  EXCEPTION WHEN raise_exception THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'missing BP03 person identity must be rejected'; END IF;

  IF (SELECT count(*) FROM sw_police.personnel)<>0
     OR (SELECT count(*) FROM sw_police.opening_personnel_cohort)<>0
     OR (SELECT count(*) FROM sw_police.opening_personnel_cohort_member)<>0 THEN
    RAISE EXCEPTION 'invalid BP06 cohort inputs must not leave partial personnel rows';
  END IF;

END $$;
COMMIT;
