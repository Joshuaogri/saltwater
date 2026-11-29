-- BP05 functional-coverage supersession ledger.
-- Preserve immutable coverage versions while allowing tick-aware resolution.
BEGIN;

CREATE TABLE sw_police.police_function_coverage_supersession (
  supersession_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  prior_coverage_id text NOT NULL UNIQUE
    REFERENCES sw_police.police_function_coverage(coverage_id),
  replacement_coverage_id text NOT NULL UNIQUE
    REFERENCES sw_police.police_function_coverage(coverage_id),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CHECK(prior_coverage_id<>replacement_coverage_id),
  CHECK(length(trim(actor_ref))>0 AND length(trim(authority_ref))>0
    AND length(trim(reason))>0 AND length(trim(source_ref))>0)
);
CREATE INDEX police_function_coverage_supersession_tick_idx
  ON sw_police.police_function_coverage_supersession(effective_tick,supersession_id);

CREATE FUNCTION sw_police.validate_function_coverage_supersession()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp05$
DECLARE
  v_prior sw_police.police_function_coverage%ROWTYPE;
  v_replacement sw_police.police_function_coverage%ROWTYPE;
BEGIN
  SELECT * INTO v_prior
  FROM sw_police.police_function_coverage
  WHERE coverage_id=NEW.prior_coverage_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown prior function coverage %',NEW.prior_coverage_id;
  END IF;

  SELECT * INTO v_replacement
  FROM sw_police.police_function_coverage
  WHERE coverage_id=NEW.replacement_coverage_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown replacement function coverage %',NEW.replacement_coverage_id;
  END IF;

  IF v_prior.function_code<>v_replacement.function_code
     OR v_replacement.version_no<>v_prior.version_no+1
     OR v_replacement.effective_from_tick<>NEW.effective_tick
     OR NEW.effective_tick<=v_prior.effective_from_tick
     OR (v_prior.effective_to_tick IS NOT NULL
         AND v_prior.effective_to_tick<NEW.effective_tick) THEN
    RAISE EXCEPTION 'coverage supersession must link consecutive versions of the same function at the replacement effective tick';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.police_function_coverage_supersession s
    WHERE s.prior_coverage_id=NEW.prior_coverage_id
       OR s.replacement_coverage_id=NEW.replacement_coverage_id
  ) THEN
    RAISE EXCEPTION 'function coverage version already participates in a supersession';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.police_function_coverage c
    WHERE c.function_code=v_prior.function_code
      AND c.coverage_id NOT IN (NEW.prior_coverage_id,NEW.replacement_coverage_id)
      AND c.effective_from_tick<=NEW.effective_tick
      AND (c.effective_to_tick IS NULL OR c.effective_to_tick>=NEW.effective_tick)
      AND NOT EXISTS (
        SELECT 1 FROM sw_police.police_function_coverage_supersession s
        WHERE s.prior_coverage_id=c.coverage_id
          AND s.effective_tick<=NEW.effective_tick
      )
  ) THEN
    RAISE EXCEPTION 'another unsuperseded function coverage version overlaps the replacement tick';
  END IF;

  RETURN NEW;
END
$bp05$;

CREATE TRIGGER police_function_coverage_supersession_validate
BEFORE INSERT ON sw_police.police_function_coverage_supersession
FOR EACH ROW EXECUTE FUNCTION sw_police.validate_function_coverage_supersession();

CREATE FUNCTION sw_police.reject_function_coverage_supersession_mutation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp05$
BEGIN
  RAISE EXCEPTION 'function coverage supersession is append-only';
END
$bp05$;

CREATE TRIGGER police_function_coverage_supersession_immutable
BEFORE UPDATE OR DELETE ON sw_police.police_function_coverage_supersession
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_function_coverage_supersession_mutation();
CREATE TRIGGER police_function_coverage_supersession_no_truncate
BEFORE TRUNCATE ON sw_police.police_function_coverage_supersession
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_function_coverage_supersession_mutation();

CREATE FUNCTION sw_police.police_function_coverage_at_tick(p_tick bigint)
RETURNS SETOF sw_police.police_function_coverage
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path=pg_catalog,sw_police
AS $bp05$
  SELECT c.*
  FROM sw_police.police_function_coverage c
  WHERE p_tick>=0
    AND c.effective_from_tick<=p_tick
    AND (c.effective_to_tick IS NULL OR c.effective_to_tick>=p_tick)
    AND NOT EXISTS (
      SELECT 1 FROM sw_police.police_function_coverage_supersession s
      WHERE s.prior_coverage_id=c.coverage_id
        AND s.effective_tick<=p_tick
    )
  ORDER BY c.function_code,c.version_no
$bp05$;

CREATE FUNCTION sw_police.police_function_support_at_tick(p_tick bigint)
RETURNS TABLE (
  coverage_id text,
  function_code text,
  version_no integer,
  support_component_id text,
  support_role text,
  source_ref text
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path=pg_catalog,sw_police
AS $bp05$
  SELECT c.coverage_id,c.function_code,c.version_no,
         s.support_component_id,s.support_role,s.source_ref
  FROM sw_police.police_function_coverage_at_tick(p_tick) c
  JOIN sw_police.police_function_support s USING(coverage_id)
  ORDER BY c.function_code,s.support_component_id
$bp05$;

CREATE VIEW sw_police.police_function_coverage_current AS
SELECT c.*
FROM sw_police.police_function_coverage_at_tick(
  (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
) c;

REVOKE ALL ON sw_police.police_function_coverage_supersession
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.police_function_coverage_supersession,
  sw_police.police_function_coverage_current TO sw_game_readonly;

REVOKE ALL ON FUNCTION sw_police.validate_function_coverage_supersession(),
  sw_police.reject_function_coverage_supersession_mutation()
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.police_function_coverage_at_tick(bigint),
  sw_police.police_function_support_at_tick(bigint)
  FROM PUBLIC,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.police_function_coverage_at_tick(bigint),
  sw_police.police_function_support_at_tick(bigint)
  TO sw_game_readonly;

COMMIT;
