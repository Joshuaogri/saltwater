-- BP04 migration 0041: compact business identity + schedule bridge for archive-only gameplay.
-- Keeps the canonical compressed archives authoritative; does not materialise typed business/property entities.
BEGIN;
SET LOCAL ROLE sw_property_owner;

CREATE TABLE sw_property.business_operational_identity (
  business_id text NOT NULL,
  establishment_id text NOT NULL,
  source_release_id text NOT NULL REFERENCES sw_property.import_release(release_id),
  registry_source_sha256 char(64) NOT NULL CHECK (registry_source_sha256 ~ '^[0-9a-f]{64}$'),
  operations_source_sha256 char(64) NOT NULL CHECK (operations_source_sha256 ~ '^[0-9a-f]{64}$'),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  PRIMARY KEY (business_id, establishment_id),
  UNIQUE (establishment_id)
);
COMMENT ON TABLE sw_property.business_operational_identity IS
 'Compact BP04 identity bridge derived from the verified registry archive. It supplies stable business/establishment identity to schedules and event writers without materialising typed business, establishment, property, building, premises or unit rows.';

ALTER TABLE sw_property.business_weekly_profile
  DROP CONSTRAINT business_weekly_profile_business_id_fkey,
  DROP CONSTRAINT business_weekly_profile_establishment_id_fkey,
  ADD CONSTRAINT business_weekly_profile_identity_fk
    FOREIGN KEY (business_id, establishment_id)
    REFERENCES sw_property.business_operational_identity(business_id, establishment_id)
    DEFERRABLE INITIALLY DEFERRED,
  ADD COLUMN source_archive_sha256 char(64),
  ADD COLUMN source_release_id text REFERENCES sw_property.import_release(release_id),
  ADD CONSTRAINT business_weekly_profile_archive_provenance_ck
    CHECK ((source_archive_sha256 IS NULL AND source_release_id IS NULL)
       OR (source_archive_sha256 ~ '^[0-9a-f]{64}$' AND source_release_id IS NOT NULL));

ALTER TABLE sw_property.business_daily_schedule
  DROP CONSTRAINT business_daily_schedule_business_id_fkey,
  DROP CONSTRAINT business_daily_schedule_establishment_id_fkey,
  ADD CONSTRAINT business_daily_schedule_identity_fk
    FOREIGN KEY (business_id, establishment_id)
    REFERENCES sw_property.business_operational_identity(business_id, establishment_id)
    DEFERRABLE INITIALLY DEFERRED,
  ADD COLUMN source_archive_sha256 char(64),
  ADD COLUMN source_release_id text REFERENCES sw_property.import_release(release_id),
  ADD CONSTRAINT business_daily_schedule_archive_provenance_ck
    CHECK ((source_archive_sha256 IS NULL AND source_release_id IS NULL)
       OR (source_archive_sha256 ~ '^[0-9a-f]{64}$' AND source_release_id IS NOT NULL));

ALTER TABLE sw_property.business_operational_event
  DROP CONSTRAINT business_operational_event_business_id_fkey,
  DROP CONSTRAINT business_operational_event_establishment_id_fkey,
  ADD CONSTRAINT business_operational_event_identity_fk
    FOREIGN KEY (business_id, establishment_id)
    REFERENCES sw_property.business_operational_identity(business_id, establishment_id)
    DEFERRABLE INITIALLY DEFERRED;

CREATE OR REPLACE FUNCTION sw_property.validate_business_operational_event()
RETURNS trigger LANGUAGE plpgsql AS $bp04$
DECLARE
  v_actual_status text;
  v_temporary_closure boolean;
  v_capacity numeric;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_property.business_operational_identity i
    WHERE i.establishment_id=NEW.establishment_id
      AND i.business_id=NEW.business_id
  ) THEN
    RAISE EXCEPTION 'business operational event must match the verified archive identity';
  END IF;
  IF NEW.event_type IN ('business_opened','business_closed','business_temporarily_closed','business_reopened','availability_changed') THEN
    v_actual_status := NEW.event_payload->>'actual_status';
    IF v_actual_status IS NULL OR v_actual_status NOT IN ('open','limited','closed','temporarily_closed','unavailable','unknown') THEN
      RAISE EXCEPTION 'business operational event requires an explicit actual_status';
    END IF;
    IF jsonb_typeof(NEW.event_payload->'temporary_closure') IS DISTINCT FROM 'boolean' THEN
      RAISE EXCEPTION 'business operational event requires an explicit temporary_closure boolean';
    END IF;
    v_temporary_closure := (NEW.event_payload->>'temporary_closure')::boolean;
    IF NEW.event_type='business_opened' AND (v_actual_status<>'open' OR v_temporary_closure) THEN
      RAISE EXCEPTION 'business_opened must record open status without a temporary closure';
    ELSIF NEW.event_type='business_closed' AND (v_actual_status<>'closed' OR v_temporary_closure) THEN
      RAISE EXCEPTION 'business_closed must record closed status without a temporary closure';
    ELSIF NEW.event_type='business_temporarily_closed' AND (v_actual_status<>'temporarily_closed' OR NOT v_temporary_closure) THEN
      RAISE EXCEPTION 'temporary business closure must be explicitly identified';
    ELSIF NEW.event_type='business_reopened' AND (v_actual_status<>'open' OR v_temporary_closure) THEN
      RAISE EXCEPTION 'business_reopened must record open status and clear temporary closure';
    END IF;
  ELSIF NEW.event_type='capacity_changed' THEN
    IF jsonb_typeof(NEW.event_payload->'capacity_value') IS DISTINCT FROM 'number'
       OR jsonb_typeof(NEW.event_payload->'capacity_unit') IS DISTINCT FROM 'string'
       OR length(trim(NEW.event_payload->>'capacity_unit'))=0 THEN
      RAISE EXCEPTION 'business capacity change requires a numeric value and explicit unit';
    END IF;
    v_capacity := (NEW.event_payload->>'capacity_value')::numeric;
    IF v_capacity<0 THEN RAISE EXCEPTION 'business capacity cannot be negative'; END IF;
  END IF;
  RETURN NEW;
END
$bp04$;

CREATE OR REPLACE FUNCTION sw_property.record_business_operational_event(
  p_business_id text, p_establishment_id text, p_event_type text,
  p_effective_tick bigint, p_recorded_tick bigint, p_actor_ref text,
  p_source_ref text, p_idempotency_key text, p_event_payload jsonb
) RETURNS TABLE(event_id uuid, replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_property
AS $bp04_event$
DECLARE
  v_prior sw_property.business_operational_event%ROWTYPE;
  v_event_id uuid;
BEGIN
  IF p_business_id IS NULL OR length(btrim(p_business_id)) NOT BETWEEN 1 AND 160
     OR p_establishment_id IS NULL OR length(btrim(p_establishment_id)) NOT BETWEEN 1 AND 160
     OR p_event_type IS NULL OR p_event_type NOT IN ('business_temporarily_closed','business_reopened','capacity_changed')
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_recorded_tick IS NULL OR p_recorded_tick<0
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^npc-director:[A-Za-z0-9._/-]{1,120}$'
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_event_payload IS NULL OR jsonb_typeof(p_event_payload)<>'object'
  THEN RAISE EXCEPTION 'invalid BP04 business lifecycle event request'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('BP04:BUSINESS:OPERATIONAL:EVENT',0));
  SELECT e.* INTO v_prior FROM sw_property.business_operational_event e
   WHERE e.idempotency_key=p_idempotency_key FOR UPDATE;
  IF FOUND THEN
    IF ROW(v_prior.business_id,v_prior.establishment_id,v_prior.event_type,v_prior.effective_tick,
       v_prior.recorded_tick,v_prior.actor_ref,v_prior.source_ref,v_prior.event_payload)
       IS DISTINCT FROM ROW(p_business_id,p_establishment_id,p_event_type,p_effective_tick,
       p_recorded_tick,p_actor_ref,btrim(p_source_ref),p_event_payload)
    THEN RAISE EXCEPTION 'BP04 lifecycle event idempotency conflict'; END IF;
    RETURN QUERY SELECT v_prior.event_id,true; RETURN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM sw_property.business_operational_identity i
    WHERE i.establishment_id=p_establishment_id AND i.business_id=p_business_id) THEN
    RAISE EXCEPTION 'BP04 business and establishment do not match verified archive identity';
  END IF;
  INSERT INTO sw_property.business_operational_event(
    business_id,establishment_id,event_type,effective_tick,recorded_tick,
    actor_ref,source_ref,idempotency_key,event_payload
  ) VALUES (p_business_id,p_establishment_id,p_event_type,p_effective_tick,p_recorded_tick,
    p_actor_ref,btrim(p_source_ref),p_idempotency_key,p_event_payload)
  RETURNING sw_property.business_operational_event.event_id INTO v_event_id;
  RETURN QUERY SELECT v_event_id,false;
END
$bp04_event$;

REVOKE ALL ON sw_property.business_operational_identity FROM PUBLIC;
GRANT SELECT ON sw_property.business_operational_identity TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_property.record_business_operational_event(text,text,text,bigint,bigint,text,text,text,jsonb)
  FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_property.record_business_operational_event(text,text,text,bigint,bigint,text,text,text,jsonb)
  TO sw_game_command;
COMMENT ON FUNCTION sw_property.record_business_operational_event(text,text,text,bigint,bigint,text,text,text,jsonb) IS
 'Controlled, idempotent BP04 NPC Director business lifecycle writer. Validates identity against the verified archive bridge, not typed property/business materialisations.';
COMMIT;
