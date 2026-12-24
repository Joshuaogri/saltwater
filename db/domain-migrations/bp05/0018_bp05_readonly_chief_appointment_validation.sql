-- BP05 correction: validate BP07 appointment history without requesting row-lock privileges.
-- BP05 intentionally has SELECT/REFERENCES only on BP07 career records.
BEGIN;
SET LOCAL ROLE sw_police_owner;

CREATE OR REPLACE FUNCTION sw_police.guard_chief_term_insert()
RETURNS trigger LANGUAGE plpgsql
AS $function$
DECLARE
  v_post sw_police.authorised_post%ROWTYPE;
  v_appointment_personnel_id uuid;
  v_episode_personnel_id uuid;
  v_appointment_post_id text;
  v_appointment_from_tick bigint;
  v_appointment_to_tick bigint;
  v_start_calendar jsonb;
  v_expected_end_tick bigint;
  v_prior sw_police.chief_term%ROWTYPE;
  v_next_number integer;
  v_has_accepted_renewal boolean;
BEGIN
  SELECT * INTO STRICT v_post FROM sw_police.authorised_post
  WHERE post_id=NEW.post_id FOR UPDATE;
  IF v_post.position_id <> 'SWPS-POS-CHIEF'
     OR v_post.component_id <> 'SWPS-DIV-EXEC' THEN
    RAISE EXCEPTION 'Chief term must reference the canonical Chief of Police post';
  END IF;

  IF (SELECT count(*) FROM sw_police.chief_term
      WHERE personnel_id=NEW.personnel_id) >= 2 THEN
    RAISE EXCEPTION 'Chief incumbent has reached the two-term maximum';
  END IF;

  v_start_calendar:=sw_runtime.world_date_at_tick(NEW.starts_at_tick);
  IF v_start_calendar->>'configuration_id' IS DISTINCT FROM NEW.temporal_configuration_id
     OR (v_start_calendar->>'configuration_version')::integer IS DISTINCT FROM NEW.temporal_configuration_version THEN
    RAISE EXCEPTION 'Chief term must use the BP37 configuration active at its start tick';
  END IF;
  v_expected_end_tick:=sw_runtime.anniversary_tick(NEW.starts_at_tick,5);
  IF NEW.ends_at_tick_exclusive<>v_expected_end_tick THEN
    RAISE EXCEPTION 'Each Chief term must be exactly five configured calendar years';
  END IF;

  -- BP07 appointment history is append-only. Read it without FOR SHARE:
  -- row-locking SELECT requires UPDATE privilege, which BP05 must not receive.
  SELECT a.personnel_id,c.personnel_id,a.post_id,a.effective_from_tick,a.effective_to_tick
    INTO STRICT v_appointment_personnel_id,v_episode_personnel_id,
                v_appointment_post_id,v_appointment_from_tick,v_appointment_to_tick
  FROM sw_police.career_post_appointment a
  JOIN sw_police.career_episode c ON c.career_episode_id=a.career_episode_id
  WHERE a.career_post_appointment_id=NEW.career_post_appointment_id;
  IF v_appointment_personnel_id <> NEW.personnel_id
     OR v_episode_personnel_id <> NEW.personnel_id
     OR v_appointment_personnel_id <> v_episode_personnel_id
     OR v_appointment_post_id <> NEW.post_id
     OR v_appointment_from_tick <> NEW.starts_at_tick
     OR v_appointment_to_tick IS DISTINCT FROM NEW.ends_at_tick_exclusive - 1 THEN
    RAISE EXCEPTION 'Chief term must exactly match its BP07 substantive post appointment';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.chief_term prior
    WHERE prior.post_id=NEW.post_id
      AND int8range(prior.starts_at_tick,prior.ends_at_tick_exclusive,'[)')
          && int8range(NEW.starts_at_tick,NEW.ends_at_tick_exclusive,'[)')
  ) THEN
    RAISE EXCEPTION 'Chief term intervals cannot overlap';
  END IF;

  SELECT COALESCE(max(term_number),0)+1 INTO v_next_number
  FROM sw_police.chief_term WHERE personnel_id=NEW.personnel_id;
  IF NEW.term_number<>v_next_number THEN
    RAISE EXCEPTION 'Chief term numbers must increase sequentially';
  END IF;

  IF NEW.renewal_of_term_id IS NOT NULL THEN
    SELECT * INTO STRICT v_prior FROM sw_police.chief_term
    WHERE term_id=NEW.renewal_of_term_id AND post_id=NEW.post_id FOR UPDATE;
    IF v_prior.personnel_id<>NEW.personnel_id
       OR v_prior.term_number<>1
       OR NEW.term_number<>2
       OR v_prior.ends_at_tick_exclusive<>NEW.starts_at_tick THEN
      RAISE EXCEPTION 'The single renewal must immediately follow the same incumbent first term';
    END IF;
    SELECT EXISTS (
      SELECT 1 FROM sw_police.chief_term_event e
      WHERE e.term_id=v_prior.term_id AND e.event_kind='renewal_accepted'
    ) INTO v_has_accepted_renewal;
    IF NOT v_has_accepted_renewal THEN
      RAISE EXCEPTION 'A second term requires the incumbent to accept the single renewal';
    END IF;
  ELSIF NEW.term_number<>1 THEN
    RAISE EXCEPTION 'A non-initial Chief term must reference its prior term';
  END IF;
  RETURN NEW;
END
$function$;

RESET ROLE;
COMMIT;
