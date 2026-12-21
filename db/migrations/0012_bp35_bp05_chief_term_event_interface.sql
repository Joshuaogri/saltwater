-- BP35-owned integration checkpoint: canonical Chief-term event interface and FK.
-- Applied after BP05 tables exist so this migration can install the cross-domain FK
-- under the BP05 owner after BP35 grants the narrow event interface.
BEGIN;

DO $preflight$
BEGIN
  IF (SELECT count(*) FROM sw_police.bp06_schema_migration)<>10
     OR (SELECT max(version) FROM sw_police.bp06_schema_migration)<>10 THEN
    RAISE EXCEPTION 'BP35 Chief-term checkpoint requires BP06 migrations 10/10';
  END IF;
  IF (SELECT count(*) FROM sw_police.bp07_schema_migration)<>5
     OR (SELECT max(version) FROM sw_police.bp07_schema_migration)<>5 THEN
    RAISE EXCEPTION 'BP35 Chief-term checkpoint requires BP07 migrations 5/5';
  END IF;
  IF (SELECT count(*) FROM sw_runtime.bp37_schema_migration)<>4
     OR (SELECT max(version) FROM sw_runtime.bp37_schema_migration)<>4 THEN
    RAISE EXCEPTION 'BP35 Chief-term checkpoint requires BP37 migrations 4/4';
  END IF;
  IF (SELECT count(*) FROM sw_auth.bp42_schema_migration)<>4
     OR (SELECT max(version) FROM sw_auth.bp42_schema_migration)<>4 THEN
    RAISE EXCEPTION 'BP35 Chief-term checkpoint requires BP42 migrations 4/4';
  END IF;
  IF (SELECT count(*) FROM sw_police.bp05_schema_migration)<>12
     OR (SELECT max(version) FROM sw_police.bp05_schema_migration)<>12 THEN
    RAISE EXCEPTION 'BP35 Chief-term checkpoint requires BP05 migrations 12/12';
  END IF;
  IF (SELECT count(*) FROM sw_police.chief_term)<>0
     OR (SELECT count(*) FROM sw_police.chief_term_event)<>0 THEN
    RAISE EXCEPTION 'BP35 checkpoint refuses pre-existing Chief-term data; reconcile records first';
  END IF;
  IF NOT has_table_privilege('sw_police_owner','sw_police.personnel','SELECT')
     OR NOT has_table_privilege('sw_police_owner','sw_police.personnel','REFERENCES')
     OR NOT has_table_privilege('sw_police_owner','sw_police.career_episode','SELECT')
     OR NOT has_table_privilege('sw_police_owner','sw_police.career_post_appointment','REFERENCES')
     OR NOT has_function_privilege('sw_police_owner','sw_runtime.anniversary_tick(bigint,integer)','EXECUTE')
     OR NOT has_function_privilege('sw_police_owner','sw_auth.active_session_person(uuid)','EXECUTE')
     OR NOT has_function_privilege('sw_police_owner','sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)','EXECUTE')
     OR NOT has_column_privilege('sw_police_owner','sw_runtime.state','last_event_id','UPDATE') THEN
    RAISE EXCEPTION 'BP35 checkpoint found an incomplete BP05 upstream owner interface';
  END IF;
END
$preflight$;

SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_core_owner;

INSERT INTO sw_core.event_type(event_code,description)
VALUES ('CHIEF_TERM_LIFECYCLE_RECORDED',
        'A Police Chief term offer, decision or terminal event was recorded')
ON CONFLICT(event_code) DO NOTHING;

GRANT USAGE ON SCHEMA sw_core TO sw_police_owner;
GRANT SELECT ON TABLE sw_core.event_type TO sw_police_owner;
GRANT INSERT ON TABLE sw_core.simulation_event TO sw_police_owner;
GRANT SELECT(event_id),REFERENCES(event_id) ON TABLE sw_core.simulation_event TO sw_police_owner;
DO $grant_sequence$
DECLARE seq_name text;
BEGIN
  seq_name:=pg_get_serial_sequence('sw_core.simulation_event','event_id');
  IF seq_name IS NULL THEN RAISE EXCEPTION 'simulation event identity sequence is missing'; END IF;
  EXECUTE format('GRANT USAGE,SELECT ON SEQUENCE %s TO sw_police_owner',seq_name);
END
$grant_sequence$;

RESET ROLE;
SET LOCAL ROLE sw_police_owner;

DO $install_fk$
DECLARE
  v_constraint oid;
BEGIN
  SELECT oid INTO v_constraint
  FROM pg_constraint
  WHERE conrelid='sw_police.chief_term_event'::regclass
    AND conname='chief_term_event_source_event_fk';
  IF v_constraint IS NULL THEN
    ALTER TABLE sw_police.chief_term_event
      ADD CONSTRAINT chief_term_event_source_event_fk
      FOREIGN KEY(source_event_id) REFERENCES sw_core.simulation_event(event_id);
  ELSIF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE oid=v_constraint AND contype='f'
      AND confrelid='sw_core.simulation_event'::regclass
  ) THEN
    RAISE EXCEPTION 'Chief-term source-event constraint exists with unexpected definition';
  END IF;
END
$install_fk$;

DO $verify$
BEGIN
  IF NOT has_schema_privilege('sw_police_owner','sw_core','USAGE')
     OR NOT has_table_privilege('sw_police_owner','sw_core.event_type','SELECT')
     OR NOT has_table_privilege('sw_police_owner','sw_core.simulation_event','INSERT')
     OR NOT has_column_privilege('sw_police_owner','sw_core.simulation_event','event_id','SELECT')
     OR NOT has_column_privilege('sw_police_owner','sw_core.simulation_event','event_id','REFERENCES')
     OR NOT has_sequence_privilege('sw_police_owner',pg_get_serial_sequence('sw_core.simulation_event','event_id'),'USAGE')
     OR NOT EXISTS (
       SELECT 1 FROM pg_constraint
       WHERE conrelid='sw_police.chief_term_event'::regclass
         AND conname='chief_term_event_source_event_fk'
         AND contype='f' AND confrelid='sw_core.simulation_event'::regclass
     ) THEN
    RAISE EXCEPTION 'BP35 Chief-term event interface or FK failed postflight';
  END IF;
END
$verify$;

RESET ROLE;
COMMIT;