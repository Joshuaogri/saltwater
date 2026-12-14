-- BP08 attachment duration enforcement against BP37's active calendar.
-- BP37-04 approved one tick = one fictional minute (1,440 ticks/day).
-- The active BP37 configuration remains the runtime source of the tick scale.
BEGIN;

CREATE FUNCTION sw_police.bp08_attachment_ticks_per_day()
RETURNS bigint
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_runtime
AS $bp08$
DECLARE v_payload jsonb; v_ticks bigint;
BEGIN
 SELECT payload INTO STRICT v_payload
 FROM sw_runtime.get_active_temporal_configuration();
 v_ticks:=(v_payload->>'ticks_per_day')::bigint;
 IF v_ticks IS NULL OR v_ticks<1 THEN
  RAISE EXCEPTION 'BP08 attachment duration requires a valid active BP37 ticks_per_day';
 END IF;
 RETURN v_ticks;
EXCEPTION WHEN no_data_found THEN
 RAISE EXCEPTION 'BP08 attachment duration requires an active BP37 temporal configuration';
END
$bp08$;

CREATE FUNCTION sw_police.guard_unit_temporary_attachment_duration()
RETURNS trigger
LANGUAGE plpgsql
SET search_path=pg_catalog,sw_police
AS $bp08$
DECLARE v_day_ticks bigint; v_max_30 bigint; v_max_60 bigint;
BEGIN
 v_day_ticks:=sw_police.bp08_attachment_ticks_per_day();
 v_max_30:=v_day_ticks*30;
 v_max_60:=v_day_ticks*60;

 IF TG_OP='INSERT' THEN
  IF NEW.planned_end_tick-NEW.effective_from_tick>v_max_30 THEN
   RAISE EXCEPTION 'initial BP08 temporary attachment cannot exceed 30 BP37 simulation days';
  END IF;
  IF NEW.extension_count<>0 THEN
   RAISE EXCEPTION 'new BP08 attachment cannot begin with an extension';
  END IF;
  RETURN NEW;
 END IF;

 IF NEW.effective_from_tick<>OLD.effective_from_tick THEN
  RAISE EXCEPTION 'BP08 attachment effective start is immutable';
 END IF;
 IF NEW.planned_end_tick IS DISTINCT FROM OLD.planned_end_tick THEN
  IF NEW.planned_end_tick<=OLD.planned_end_tick
   OR OLD.extension_count<>0 OR NEW.extension_count<>1 THEN
   RAISE EXCEPTION 'BP08 attachment permits one forward extension only';
  END IF;
  IF NEW.planned_end_tick-OLD.planned_end_tick>v_max_30
   OR NEW.planned_end_tick-NEW.effective_from_tick>v_max_60 THEN
   RAISE EXCEPTION 'BP08 attachment extension exceeds 30 additional days or 60 days total';
  END IF;
 ELSIF NEW.extension_count IS DISTINCT FROM OLD.extension_count THEN
  RAISE EXCEPTION 'BP08 attachment extension count can change only with its planned end';
 END IF;
 RETURN NEW;
END
$bp08$;

CREATE TRIGGER unit_temporary_attachment_duration_guard
BEFORE INSERT OR UPDATE ON sw_police.unit_temporary_attachment
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_unit_temporary_attachment_duration();

REVOKE ALL ON FUNCTION sw_police.bp08_attachment_ticks_per_day()
 FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.guard_unit_temporary_attachment_duration()
 FROM PUBLIC,sw_game_readonly,sw_game_command;
COMMENT ON FUNCTION sw_police.bp08_attachment_ticks_per_day() IS
 'Reads ticks_per_day from the active BP37 temporal configuration; never duplicates calendar arithmetic.';
COMMENT ON TRIGGER unit_temporary_attachment_duration_guard ON sw_police.unit_temporary_attachment IS
 'Enforces 30 BP37 simulation days initially, one extension of at most 30 additional days, and a 60-day absolute maximum.';

COMMIT;
