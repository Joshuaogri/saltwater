\set ON_ERROR_STOP on
DO $test$
DECLARE
  v_offer regprocedure := to_regprocedure('sw_police.player_chief_renewal_offer(uuid)');
  v_decision regprocedure := to_regprocedure('sw_police.respond_to_player_chief_renewal(uuid,text)');
  v_offer_def text;
  v_decision_def text;
BEGIN
  IF v_offer IS NULL OR v_decision IS NULL THEN
    RAISE EXCEPTION 'BP05 player-scoped Chief renewal functions are missing';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=v_offer AND prosecdef)
     OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=v_decision AND prosecdef) THEN
    RAISE EXCEPTION 'player-scoped Chief renewal functions must be SECURITY DEFINER';
  END IF;
  IF NOT has_function_privilege('sw_game_command',v_offer,'EXECUTE')
     OR NOT has_function_privilege('sw_game_command',v_decision,'EXECUTE')
     OR has_function_privilege('sw_game_readonly',v_offer,'EXECUTE')
     OR has_function_privilege('sw_game_readonly',v_decision,'EXECUTE') THEN
    RAISE EXCEPTION 'player Chief renewal functions have incorrect role grants';
  END IF;
  v_offer_def:=pg_get_functiondef(v_offer);
  v_decision_def:=pg_get_functiondef(v_decision);
  IF position('identity_binding' in v_offer_def)=0
     OR position('principal_kind' in v_offer_def)=0
     OR position('runtime.world_tick=e.effective_tick' in v_offer_def)=0 THEN
    RAISE EXCEPTION 'player Chief renewal offer read is missing authenticated identity/current-tick scope';
  END IF;
  IF position('identity_binding' in v_decision_def)=0
     OR position('principal_id' in v_decision_def)=0
     OR position('record_chief_term_event' in v_decision_def)=0
     OR position('FOR UPDATE' in v_decision_def)=0
     OR position('player Chief renewal replay' in v_decision_def)=0
     OR position('e.source_event_id' in v_decision_def)=0 THEN
    RAISE EXCEPTION 'player Chief renewal command writer is missing actor binding, lock, lifecycle writer or replay checks';
  END IF;
END
$test$;
