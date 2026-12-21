-- BP05 persistent Police Chief five-year term and renewal event ledgers.
-- Term intervals are half-open [starts_at_tick, ends_at_tick_exclusive).
-- BP37 calendar resolution is performed by the runtime; no tick/year ratio is stored.
BEGIN;

CREATE TABLE sw_police.chief_term (
  term_id uuid PRIMARY KEY,
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  position_appointment_id uuid NOT NULL UNIQUE
    REFERENCES sw_police.career_post_appointment(position_appointment_id),
  post_id text NOT NULL REFERENCES sw_police.authorised_post(post_id),
  term_number integer NOT NULL CHECK (term_number >= 1),
  renewal_of_term_id uuid REFERENCES sw_police.chief_term(term_id),
  starts_at_tick bigint NOT NULL CHECK (starts_at_tick >= 0),
  ends_at_tick_exclusive bigint NOT NULL,
  temporal_configuration_id text NOT NULL,
  temporal_configuration_version integer NOT NULL CHECK (temporal_configuration_version >= 1),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 240),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK (ends_at_tick_exclusive > starts_at_tick),
  FOREIGN KEY (temporal_configuration_id, temporal_configuration_version)
    REFERENCES sw_runtime.temporal_configuration(configuration_id, configuration_version),
  UNIQUE (post_id, term_number)
);

CREATE INDEX chief_term_personnel_history_idx
  ON sw_police.chief_term(personnel_id, starts_at_tick, ends_at_tick_exclusive);

CREATE FUNCTION sw_police.guard_chief_term_insert()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
DECLARE
  v_post sw_police.authorised_post%ROWTYPE;
  v_appointment sw_police.career_post_appointment%ROWTYPE;
  v_prior sw_police.chief_term%ROWTYPE;
  v_next_number integer;
BEGIN
  SELECT * INTO STRICT v_post
  FROM sw_police.authorised_post
  WHERE post_id=NEW.post_id
  FOR UPDATE;

  IF v_post.position_id <> 'SWPS-POS-CHIEF'
     OR v_post.component_id <> 'SWPS-DIV-EXEC' THEN
    RAISE EXCEPTION 'Chief term must reference the canonical Chief of Police post';
  END IF;

  -- The canonical-post row lock above serializes all Chief-term inserts.
  -- One incumbent may hold only the initial five-year term and one renewal.
  IF (SELECT count(*) FROM sw_police.chief_term
      WHERE personnel_id=NEW.personnel_id) >= 2 THEN
    RAISE EXCEPTION 'Chief incumbent has reached the two-term (ten-year) maximum';
  END IF;

  SELECT * INTO STRICT v_appointment
  FROM sw_police.career_post_appointment
  WHERE position_appointment_id=NEW.position_appointment_id;

  IF v_appointment.personnel_id <> NEW.personnel_id
     OR v_appointment.post_id <> NEW.post_id
     OR v_appointment.effective_from_tick <> NEW.starts_at_tick
     OR v_appointment.effective_to_tick IS DISTINCT FROM NEW.ends_at_tick_exclusive - 1 THEN
    RAISE EXCEPTION 'Chief term must exactly match its immutable substantive post appointment interval';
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
  FROM sw_police.chief_term WHERE post_id=NEW.post_id;
  IF NEW.term_number<>v_next_number THEN
    RAISE EXCEPTION 'Chief term numbers must increase sequentially for the canonical post';
  END IF;

  IF NEW.renewal_of_term_id IS NOT NULL THEN
    SELECT * INTO STRICT v_prior
    FROM sw_police.chief_term
    WHERE term_id=NEW.renewal_of_term_id AND post_id=NEW.post_id
    FOR UPDATE;
    IF v_prior.personnel_id<>NEW.personnel_id
       OR v_prior.term_number+1<>NEW.term_number
       OR v_prior.ends_at_tick_exclusive<>NEW.starts_at_tick THEN
      RAISE EXCEPTION 'a renewed Chief term must immediately follow the same incumbent prior term';
    END IF;
  END IF;

  RETURN NEW;
END
$function$;

CREATE TRIGGER chief_term_insert_guard
BEFORE INSERT ON sw_police.chief_term
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_chief_term_insert();

CREATE FUNCTION sw_police.reject_chief_term_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
BEGIN
  RAISE EXCEPTION 'Chief term records are immutable; record lifecycle changes in chief_term_event';
END
$function$;

CREATE TRIGGER chief_term_immutable
BEFORE UPDATE OR DELETE ON sw_police.chief_term
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_chief_term_mutation();

CREATE TABLE sw_police.chief_term_event (
  chief_term_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  term_id uuid NOT NULL REFERENCES sw_police.chief_term(term_id),
  event_kind text NOT NULL CHECK (event_kind IN (
    'renewal_offered',
    'renewal_accepted',
    'renewal_rejected',
    'term_ended_retirement',
    'term_ended_terminal'
  )),
  effective_tick bigint NOT NULL CHECK (effective_tick >= 0),
  actor_ref text NOT NULL CHECK (length(btrim(actor_ref)) BETWEEN 1 AND 200),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 240),
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 500),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);

CREATE INDEX chief_term_event_history_idx
  ON sw_police.chief_term_event(term_id,effective_tick,chief_term_event_id);

CREATE FUNCTION sw_police.guard_chief_term_event()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
DECLARE
  v_term sw_police.chief_term%ROWTYPE;
  v_prior_kind text;
BEGIN
  SELECT * INTO STRICT v_term
  FROM sw_police.chief_term
  WHERE term_id=NEW.term_id
  FOR SHARE;

  IF NEW.effective_tick < v_term.starts_at_tick
     OR NEW.effective_tick > v_term.ends_at_tick_exclusive THEN
    RAISE EXCEPTION 'Chief term lifecycle event is outside its term interval';
  END IF;
  IF NEW.event_kind IN ('renewal_offered','renewal_accepted','renewal_rejected')
     AND NEW.effective_tick<>v_term.ends_at_tick_exclusive-1 THEN
    RAISE EXCEPTION 'Chief renewal offer and decision must occur on the final day of the term';
  END IF;

  SELECT event_kind INTO v_prior_kind
  FROM sw_police.chief_term_event
  WHERE term_id=NEW.term_id
  ORDER BY effective_tick DESC,chief_term_event_id DESC
  LIMIT 1;

  IF NEW.event_kind='renewal_offered'
     AND v_prior_kind IS NOT NULL THEN
    RAISE EXCEPTION 'renewal offer must be the first lifecycle event for a term';
  ELSIF NEW.event_kind IN ('renewal_accepted','renewal_rejected')
     AND v_prior_kind IS DISTINCT FROM 'renewal_offered' THEN
    RAISE EXCEPTION 'renewal decision requires a prior renewal offer';
  ELSIF NEW.event_kind IN ('term_ended_retirement','term_ended_terminal')
     AND v_prior_kind IN ('renewal_accepted','renewal_rejected','term_ended_retirement','term_ended_terminal') THEN
    RAISE EXCEPTION 'Chief term already has a terminal lifecycle decision';
  END IF;

  RETURN NEW;
END
$function$;

CREATE TRIGGER chief_term_event_guard
BEFORE INSERT ON sw_police.chief_term_event
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_chief_term_event();

CREATE FUNCTION sw_police.reject_chief_term_event_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
BEGIN
  RAISE EXCEPTION 'Chief term lifecycle events are append-only';
END
$function$;

CREATE TRIGGER chief_term_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.chief_term_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_chief_term_event_mutation();

CREATE VIEW sw_police.chief_term_at_tick AS
SELECT
  t.*,
  CASE
    WHEN EXISTS (
      SELECT 1 FROM sw_police.chief_term_event e
      WHERE e.term_id=t.term_id
        AND e.event_kind IN ('term_ended_retirement','term_ended_terminal')
    ) THEN 'ended'
    WHEN r.world_tick < t.starts_at_tick THEN 'scheduled'
    WHEN r.world_tick >= t.ends_at_tick_exclusive THEN 'term_boundary_due'
    ELSE 'active'
  END AS term_state,
  r.world_tick AS evaluated_tick
FROM sw_police.chief_term t
CROSS JOIN sw_runtime.state r
WHERE r.singleton=1;

COMMENT ON TABLE sw_police.chief_term IS
  'Immutable five-year Police Chief office terms. Half-open tick intervals are calculated from the active BP37 calendar; the 35-year BP07 retirement boundary may shorten a term.';
COMMENT ON TABLE sw_police.chief_term_event IS
  'Append-only Chief renewal offer, accept/reject, and terminal term lifecycle events. Character-control mode determines whether the player or NPC decision system supplies the incumbent decision.';
COMMENT ON VIEW sw_police.chief_term_at_tick IS
  'Current BP37 tick projection of Chief term status; a term boundary due is not itself a renewal decision or successor appointment.';

REVOKE ALL ON sw_police.chief_term,sw_police.chief_term_event FROM PUBLIC;
REVOKE ALL ON sw_police.chief_term_at_tick FROM PUBLIC;

COMMIT;
