-- BP16 durable investigation snapshots and append-only event history.
-- Additive proposal: applied only by disposable PostgreSQL acceptance until separately authorised.
BEGIN;

CREATE TABLE sw_police.investigation_record (
 investigation_id text PRIMARY KEY CHECK(investigation_id ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
 case_id text NOT NULL REFERENCES sw_police.case_record(case_id),
 title text NOT NULL CHECK(length(btrim(title)) BETWEEN 1 AND 300),
 investigation_state text NOT NULL CHECK(investigation_state IN ('OPEN','ACTIVE','PAUSED','BLOCKED','DORMANT','CLOSED')),
 created_by text NOT NULL CHECK(length(btrim(created_by)) BETWEEN 1 AND 200),
 created_tick bigint NOT NULL CHECK(created_tick>=0),
 last_event_tick bigint NOT NULL CHECK(last_event_tick>=created_tick),
 record_version integer NOT NULL DEFAULT 1 CHECK(record_version>=1),
 snapshot jsonb NOT NULL CHECK(jsonb_typeof(snapshot)='object'),
 updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX investigation_record_case_idx
 ON sw_police.investigation_record(case_id,created_tick,investigation_id);

CREATE TABLE sw_police.investigation_event (
 investigation_id text NOT NULL REFERENCES sw_police.investigation_record(investigation_id),
 event_id text NOT NULL CHECK(length(btrim(event_id)) BETWEEN 1 AND 160),
 event_kind text NOT NULL CHECK(length(btrim(event_kind)) BETWEEN 1 AND 100),
 actor_ref text NOT NULL CHECK(length(btrim(actor_ref)) BETWEEN 1 AND 200),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 1000),
 source_refs text[] NOT NULL DEFAULT '{}',
 idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 1 AND 160),
 event_payload jsonb NOT NULL DEFAULT '{}'::jsonb CHECK(jsonb_typeof(event_payload)='object'),
 created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(investigation_id,event_id)
);

CREATE INDEX investigation_event_chronology_idx
 ON sw_police.investigation_event(investigation_id,effective_tick,event_id);

CREATE FUNCTION sw_police.reject_investigation_event_mutation()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_police
AS $bp16_immutable$
BEGIN
 RAISE EXCEPTION 'BP16 investigation events are append-only';
END
$bp16_immutable$;

CREATE TRIGGER investigation_event_append_only
 BEFORE UPDATE OR DELETE ON sw_police.investigation_event
 FOR EACH ROW EXECUTE FUNCTION sw_police.reject_investigation_event_mutation();

CREATE FUNCTION sw_police.save_investigation_snapshot(
 p_investigation_id text,
 p_case_id text,
 p_expected_version integer,
 p_snapshot jsonb,
 p_actor_ref text,
 p_tick bigint,
 p_reason text,
 p_source_refs text[],
 p_idempotency_key text
) RETURNS TABLE(investigation_id text,record_version integer,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police
AS $bp16_save$
DECLARE v_row sw_police.investigation_record%ROWTYPE;
        v_prior sw_police.investigation_event%ROWTYPE;
        v_new_version integer;
BEGIN
 IF p_investigation_id IS NULL OR p_investigation_id !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_case_id IS NULL OR p_expected_version IS NULL OR p_expected_version<0
 OR p_snapshot IS NULL OR jsonb_typeof(p_snapshot)<>'object'
 OR octet_length(p_snapshot::text)>1048576
 OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 200
 OR p_tick IS NULL OR p_tick<0
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 1000
 OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key)) NOT BETWEEN 1 AND 160
 OR p_source_refs IS NULL OR array_position(p_source_refs,NULL) IS NOT NULL
 THEN RAISE EXCEPTION 'invalid BP16 investigation snapshot command'; END IF;

 IF p_snapshot->>'investigation_id' IS DISTINCT FROM p_investigation_id
 OR p_snapshot->>'case_id' IS DISTINCT FROM p_case_id
 OR p_snapshot->>'status' NOT IN ('OPEN','ACTIVE','PAUSED','BLOCKED','DORMANT','CLOSED')
 OR jsonb_typeof(p_snapshot->'events')<>'array'
 OR jsonb_typeof(p_snapshot->'tasks')<>'array'
 OR jsonb_typeof(p_snapshot->'items')<>'array'
 THEN RAISE EXCEPTION 'BP16 snapshot identity or structure mismatch'; END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('BP16:INV:'||p_investigation_id,0));
 SELECT * INTO v_row FROM sw_police.investigation_record
  WHERE investigation_record.investigation_id=p_investigation_id FOR UPDATE;

 SELECT * INTO v_prior FROM sw_police.investigation_event
  WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_prior.investigation_id<>p_investigation_id
   OR v_prior.event_payload IS DISTINCT FROM p_snapshot
   OR v_prior.actor_ref<>p_actor_ref OR v_prior.effective_tick<>p_tick
   OR v_prior.reason<>p_reason OR v_prior.source_refs<>p_source_refs
  THEN RAISE EXCEPTION 'BP16 idempotency conflict'; END IF;
  RETURN QUERY SELECT p_investigation_id,
    (SELECT r.record_version FROM sw_police.investigation_record AS r WHERE r.investigation_id=p_investigation_id),true;
  RETURN;
 END IF;

 IF v_row.investigation_id IS NULL THEN
  IF p_expected_version<>0 THEN RAISE EXCEPTION 'BP16 initial version conflict'; END IF;
  IF NOT EXISTS (SELECT 1 FROM sw_police.case_record c WHERE c.case_id=p_case_id)
   THEN RAISE EXCEPTION 'BP16 parent BP15 case not found'; END IF;
  IF p_tick < coalesce((p_snapshot->>'created_tick')::bigint,0)
   THEN RAISE EXCEPTION 'BP16 tick precedes investigation creation'; END IF;
  INSERT INTO sw_police.investigation_record AS inserted(
   investigation_id,case_id,title,investigation_state,created_by,created_tick,last_event_tick,record_version,snapshot
  ) VALUES (
   p_investigation_id,p_case_id,
   coalesce(nullif(p_snapshot->>'title',''),p_investigation_id),
   p_snapshot->>'status',p_snapshot->>'created_by',
   (p_snapshot->>'created_tick')::bigint,p_tick,1,p_snapshot
  ) RETURNING inserted.record_version INTO v_new_version;
 ELSE
  IF v_row.record_version<>p_expected_version THEN RAISE EXCEPTION 'BP16 optimistic version conflict'; END IF;
  IF v_row.case_id<>p_case_id THEN RAISE EXCEPTION 'BP16 case ownership is immutable'; END IF;
  IF p_tick<v_row.last_event_tick THEN RAISE EXCEPTION 'BP16 event tick must be monotonic'; END IF;
  UPDATE sw_police.investigation_record AS r SET
   title=coalesce(nullif(p_snapshot->>'title',''),r.title),
   investigation_state=p_snapshot->>'status',
   last_event_tick=p_tick,record_version=r.record_version+1,
   snapshot=p_snapshot,updated_at=now()
   WHERE r.investigation_id=p_investigation_id
   RETURNING r.record_version INTO v_new_version;
 END IF;

 INSERT INTO sw_police.investigation_event(
  investigation_id,event_id,event_kind,actor_ref,effective_tick,reason,
  source_refs,idempotency_key,event_payload
 ) VALUES (
  p_investigation_id,
  'SNAPSHOT:'||v_new_version::text,
  'INVESTIGATION_SNAPSHOT_SAVED',p_actor_ref,p_tick,p_reason,
  p_source_refs,p_idempotency_key,p_snapshot
 );
 RETURN QUERY SELECT p_investigation_id,v_new_version,false;
END
$bp16_save$;

REVOKE ALL ON sw_police.investigation_record,sw_police.investigation_event FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.investigation_record,sw_police.investigation_event TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.save_investigation_snapshot(text,text,integer,jsonb,text,bigint,text,text[],text)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.save_investigation_snapshot(text,text,integer,jsonb,text,bigint,text,text[],text)
 TO sw_game_command;


-- Bind the BP16 domain snapshot to a BP39 global checkpoint manifest.
CREATE TABLE sw_police.investigation_checkpoint_binding (
 checkpoint_id uuid NOT NULL REFERENCES sw_runtime.checkpoint_manifest(checkpoint_id),
 investigation_id text NOT NULL REFERENCES sw_police.investigation_record(investigation_id),
 record_version integer NOT NULL CHECK(record_version>=1),
 snapshot_digest text NOT NULL CHECK(snapshot_digest ~ '^[0-9a-f]{32}
),
 event_count integer NOT NULL CHECK(event_count>=1),
 source_ref_digest text NOT NULL CHECK(source_ref_digest ~ '^[0-9a-f]{32}
),
 snapshot jsonb NOT NULL CHECK(jsonb_typeof(snapshot)='object'),
 created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(checkpoint_id,investigation_id)
);
CREATE INDEX investigation_checkpoint_binding_investigation_idx
 ON sw_police.investigation_checkpoint_binding(investigation_id,created_at DESC);

CREATE FUNCTION sw_police.bind_investigation_checkpoint(
 p_checkpoint_id uuid,p_investigation_id text,p_expected_version integer
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime
AS $bp16_bind$
DECLARE r sw_police.investigation_record%ROWTYPE;
        prior sw_police.investigation_checkpoint_binding%ROWTYPE;
        n integer;
BEGIN
 IF p_checkpoint_id IS NULL OR p_investigation_id IS NULL OR p_expected_version IS NULL THEN
  RAISE EXCEPTION 'BP16 checkpoint binding identity is required'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP16:CHECKPOINT:'||p_checkpoint_id::text||':'||p_investigation_id,0));
 SELECT * INTO r FROM sw_police.investigation_record
  WHERE investigation_id=p_investigation_id FOR SHARE;
 IF NOT FOUND OR r.record_version<>p_expected_version THEN
  RAISE EXCEPTION 'BP16 checkpoint binding version mismatch'; END IF;
 SELECT count(*) INTO n FROM sw_police.investigation_event
  WHERE investigation_id=p_investigation_id;
 SELECT * INTO prior FROM sw_police.investigation_checkpoint_binding
  WHERE checkpoint_id=p_checkpoint_id AND investigation_id=p_investigation_id;
 IF FOUND THEN
  IF prior.record_version<>r.record_version OR prior.snapshot_digest<>md5(r.snapshot::text) THEN
   RAISE EXCEPTION 'BP16 checkpoint binding conflicts with existing manifest'; END IF;
  RETURN jsonb_build_object('checkpoint_id',p_checkpoint_id,'investigation_id',p_investigation_id,
    'record_version',prior.record_version,'event_count',prior.event_count,'replayed',true);
 END IF;
 INSERT INTO sw_police.investigation_checkpoint_binding(
  checkpoint_id,investigation_id,record_version,snapshot_digest,event_count,
  source_ref_digest,snapshot
 ) VALUES (
  p_checkpoint_id,p_investigation_id,r.record_version,md5(r.snapshot::text),n,
  md5(coalesce(r.snapshot->'source_refs','[]'::jsonb)::text),r.snapshot
 );
 RETURN jsonb_build_object('checkpoint_id',p_checkpoint_id,'investigation_id',p_investigation_id,
   'record_version',r.record_version,'event_count',n,'replayed',false);
END
$bp16_bind$;

CREATE FUNCTION sw_police.validate_investigation_checkpoint(
 p_checkpoint_id uuid,p_investigation_id text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime
AS $bp16_validate$
DECLARE b sw_police.investigation_checkpoint_binding%ROWTYPE;
        r sw_police.investigation_record%ROWTYPE;
        n integer;
        digest_ok boolean;
        version_ok boolean;
        events_ok boolean;
        refs_ok boolean;
BEGIN
 SELECT * INTO b FROM sw_police.investigation_checkpoint_binding
  WHERE checkpoint_id=p_checkpoint_id AND investigation_id=p_investigation_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'BP16 checkpoint binding not found'; END IF;
 SELECT * INTO r FROM sw_police.investigation_record
  WHERE investigation_id=p_investigation_id;
 IF NOT FOUND THEN
  RETURN jsonb_build_object('valid',false,'reason','investigation_missing_after_restore'); END IF;
 SELECT count(*) INTO n FROM sw_police.investigation_event
  WHERE investigation_id=p_investigation_id;
 digest_ok:=md5(r.snapshot::text)=b.snapshot_digest;
 version_ok:=r.record_version=b.record_version;
 events_ok:=n=b.event_count;
 refs_ok:=md5(coalesce(r.snapshot->'source_refs','[]'::jsonb)::text)=b.source_ref_digest;
 RETURN jsonb_build_object('valid',digest_ok AND version_ok AND events_ok AND refs_ok,
  'checkpoint_id',p_checkpoint_id,'investigation_id',p_investigation_id,
  'gates',jsonb_build_object('snapshot_digest',digest_ok,'record_version',version_ok,
    'event_count',events_ok,'source_references',refs_ok),
  'record_version',r.record_version,'event_count',n);
END
$bp16_validate$;


REVOKE ALL ON sw_police.investigation_checkpoint_binding FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.investigation_checkpoint_binding TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.bind_investigation_checkpoint(uuid,text,integer) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.bind_investigation_checkpoint(uuid,text,integer) TO sw_game_command;
REVOKE ALL ON FUNCTION sw_police.validate_investigation_checkpoint(uuid,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.validate_investigation_checkpoint(uuid,text) TO sw_game_readonly,sw_game_command;

COMMIT;
