\set ON_ERROR_STOP on
DO $bp07_player_career_read$
DECLARE
  v_player_id uuid;
  v_person_id integer;
  v_expected bigint;
  v_actual bigint;
  v_rejected boolean:=false;
  v_proc regprocedure;
BEGIN
  SELECT binding.player_id,binding.person_id
    INTO STRICT v_player_id,v_person_id
  FROM sw_player.identity_binding binding
  JOIN sw_auth.principal principal
    ON principal.principal_id=binding.principal_id
   AND principal.person_id=binding.person_id
  WHERE principal.principal_kind='player'
    AND principal.status='active'
  ORDER BY binding.bound_at DESC
  LIMIT 1;

  SELECT count(*) INTO v_expected
  FROM sw_police.career_episode career
  JOIN sw_police.personnel personnel
    ON personnel.personnel_id=career.personnel_id
  WHERE personnel.person_id=v_person_id;

  SELECT count(*) INTO v_actual
  FROM sw_police.player_own_career(v_player_id);

  IF v_expected=0 OR v_actual<>v_expected THEN
    RAISE EXCEPTION 'player own-career reader returned % episodes; expected % for the bound person',
      v_actual,v_expected;
  END IF;

  IF EXISTS(
    SELECT 1
    FROM sw_police.player_own_career(v_player_id) own
    JOIN sw_police.career_episode career USING(career_id)
    JOIN sw_police.personnel personnel ON personnel.personnel_id=career.personnel_id
    WHERE personnel.person_id<>v_person_id
  ) THEN
    RAISE EXCEPTION 'player own-career reader exposed another person''s career';
  END IF;

  BEGIN
    PERFORM 1 FROM sw_police.player_own_career(gen_random_uuid());
    RAISE EXCEPTION 'unbound player unexpectedly read a career';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='unbound player unexpectedly read a career' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'player own-career reader did not reject an unbound player identity';
  END IF;

  v_proc:=to_regprocedure('sw_police.player_own_career(uuid)');
  IF v_proc IS NULL
     OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=v_proc AND prosecdef)
     OR NOT has_function_privilege('sw_game_command',v_proc,'EXECUTE')
     OR has_function_privilege('sw_game_readonly',v_proc,'EXECUTE')
     OR EXISTS (SELECT 1 FROM pg_proc p, LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
               WHERE p.oid=v_proc AND a.grantee=0 AND a.privilege_type='EXECUTE') THEN
    RAISE EXCEPTION 'player own-career reader security-definer or execution grants are incorrect';
  END IF;
END
$bp07_player_career_read$;

SELECT 'BP07 player own-career read, identity binding and no-cross-person disclosure passed' AS result;
