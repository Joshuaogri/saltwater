BEGIN;
DO $bp10_connector$
DECLARE register_def text;
BEGIN
  IF to_regclass('sw_police.patrol_access_node_connector') IS NULL
     OR to_regprocedure('sw_police.resolve_patrol_access_node(text,bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP10 authoritative access-node connector is not installed';
  END IF;
  IF to_regprocedure('sw_police.register_patrol_access_node_connector(uuid,text,text,bigint,text,text,text,text)') IS NULL THEN
    RAISE EXCEPTION 'BP10 evidence-gated connector registration writer is missing';
  END IF;
  register_def:=pg_get_functiondef(
    'sw_police.register_patrol_access_node_connector(uuid,text,text,bigint,text,text,text,text)'::regprocedure
  );
  IF position('governance_decision' IN register_def)=0
     OR position('authority_grant' IN register_def)=0
     OR position('physical_access_state' IN register_def)=0
     OR position('legal_access_state' IN register_def)=0
     OR position('verified_pass' IN register_def)=0
     OR position('authorised' IN register_def)=0
     OR position('gameplay_release_accepted' IN register_def)=0
     OR NOT has_function_privilege('sw_game_command',
       'sw_police.register_patrol_access_node_connector(uuid,text,text,bigint,text,text,text,text)','EXECUTE')
     OR has_function_privilege('sw_game_readonly',
       'sw_police.register_patrol_access_node_connector(uuid,text,text,bigint,text,text,text,text)','EXECUTE')
     OR NOT EXISTS(SELECT 1 FROM pg_trigger
       WHERE tgname='patrol_access_node_connector_immutable' AND NOT tgisinternal) THEN
    RAISE EXCEPTION 'BP10 connector registration does not enforce BP30 evidence approval, immutability and command-only writes';
  END IF;
  IF has_table_privilege('sw_game_command','sw_police.patrol_access_node_connector','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_police.patrol_access_node_connector','SELECT')
     OR NOT has_function_privilege('sw_game_readonly',
       'sw_police.resolve_patrol_access_node(text,bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'BP10 access connector direct table access or resolver grants are incorrect';
  END IF;
  BEGIN
    PERFORM * FROM sw_police.resolve_patrol_access_node(
      'SW-TEST-UNRESOLVED-ACCESS-POINT',0
    );
    RAISE EXCEPTION 'unmapped access point unexpectedly resolved';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='unmapped access point unexpectedly resolved' THEN
      RAISE;
    END IF;
  END;
END
$bp10_connector$;
ROLLBACK;
