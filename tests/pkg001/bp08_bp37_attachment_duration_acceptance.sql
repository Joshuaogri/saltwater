\set ON_ERROR_STOP on
DO $bp08_attachment_duration$
DECLARE v_guard text; v_reader text;
BEGIN
 IF to_regprocedure('sw_police.bp08_attachment_ticks_per_day()') IS NULL
 OR to_regprocedure('sw_police.guard_unit_temporary_attachment_duration()') IS NULL
 OR NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='unit_temporary_attachment_duration_guard' AND NOT tgisinternal) THEN
  RAISE EXCEPTION 'BP08 BP37 attachment duration guard or trigger missing';
 END IF;
 SELECT pg_get_functiondef('sw_police.bp08_attachment_ticks_per_day()'::regprocedure) INTO v_reader;
 IF position('get_active_temporal_configuration' IN v_reader)=0
 OR position('ticks_per_day' IN v_reader)=0 THEN
  RAISE EXCEPTION 'BP08 duration must read the active BP37 temporal configuration';
 END IF;
 SELECT pg_get_functiondef('sw_police.guard_unit_temporary_attachment_duration()'::regprocedure) INTO v_guard;
 IF position('30 BP37 simulation days' IN v_guard)=0
 OR position('30 additional days or 60 days total' IN v_guard)=0
 OR position('one forward extension only' IN v_guard)=0 THEN
  RAISE EXCEPTION 'BP08 attachment guard must enforce initial 30-day, single 30-day extension and 60-day cap';
 END IF;
 IF has_function_privilege('sw_game_readonly',
  'sw_police.bp08_attachment_ticks_per_day()','EXECUTE')
 OR has_function_privilege('sw_game_readonly',
  'sw_police.guard_unit_temporary_attachment_duration()','EXECUTE') THEN
  RAISE EXCEPTION 'BP08 internal duration helpers must not be callable by read-only role';
 END IF;
END
$bp08_attachment_duration$;
SELECT 'BP08 BP37-backed attachment duration acceptance passed' AS result;
