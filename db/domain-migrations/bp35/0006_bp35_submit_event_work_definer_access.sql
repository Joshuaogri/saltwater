-- BP35 submit-only event intake for authenticated game-command callers.
-- The trusted runtime owner performs the guarded queue writes; callers cannot
-- write or claim event-work rows directly.
BEGIN;

ALTER FUNCTION sw_runtime.submit_event_work(
  text,text,text,integer,integer,bigint,integer,text,text,text,text,bigint,uuid,text,integer
) SECURITY DEFINER;
ALTER FUNCTION sw_runtime.submit_event_work(
  text,text,text,integer,integer,bigint,integer,text,text,text,text,bigint,uuid,text,integer
) SET search_path = pg_catalog, sw_runtime, sw_core;

REVOKE ALL ON FUNCTION sw_runtime.submit_event_work(
  text,text,text,integer,integer,bigint,integer,text,text,text,text,bigint,uuid,text,integer
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_runtime.submit_event_work(
  text,text,text,integer,integer,bigint,integer,text,text,text,text,bigint,uuid,text,integer
) TO sw_police_owner, sw_game_command;

DO $verify$
DECLARE v_owner text; v_security_definer boolean; v_config text[];
BEGIN
  SELECT pg_get_userbyid(p.proowner),p.prosecdef,p.proconfig
    INTO v_owner,v_security_definer,v_config
  FROM pg_proc p
  WHERE p.oid='sw_runtime.submit_event_work(text,text,text,integer,integer,bigint,integer,text,text,text,text,bigint,uuid,text,integer)'::regprocedure;
  IF v_owner IS DISTINCT FROM 'sw_runtime_owner'
     OR v_security_definer IS DISTINCT FROM true
     OR NOT coalesce(v_config @> ARRAY['search_path=pg_catalog, sw_runtime, sw_core'],false)
     OR NOT has_function_privilege('sw_game_command',
       'sw_runtime.submit_event_work(text,text,text,integer,integer,bigint,integer,text,text,text,text,bigint,uuid,text,integer)',
       'EXECUTE') THEN
    RAISE EXCEPTION 'BP35 submit-only event intake owner, search path or game-command grant is invalid';
  END IF;
END
$verify$;

COMMIT;
