-- BP16 specialist owner record persistence.
-- The source-domain object remains owned by BP17-BP27; this table stores a
-- typed, versioned durable owner-record snapshot linked to its BP16 request.
BEGIN;

CREATE TABLE sw_police.investigation_specialist_owner_record (
  investigation_id text NOT NULL REFERENCES sw_police.investigation_record(investigation_id),
  request_id text NOT NULL,
  owner_division text NOT NULL CHECK(owner_division IN
    ('BP17','BP18','BP19','BP20','BP21','BP22','BP23','BP24','BP25','BP26','BP27')),
  record_ref text NOT NULL CHECK(length(btrim(record_ref)) BETWEEN 1 AND 160),
  record_type text NOT NULL CHECK(length(btrim(record_type)) BETWEEN 1 AND 200),
  payload_digest text NOT NULL CHECK(payload_digest ~ '^[0-9a-f]{64}$'),
  dispatched_by text NOT NULL CHECK(length(btrim(dispatched_by)) BETWEEN 1 AND 200),
  dispatched_tick bigint NOT NULL CHECK(dispatched_tick>=0),
  record_version integer NOT NULL CHECK(record_version>=1),
  snapshot jsonb NOT NULL CHECK(jsonb_typeof(snapshot)='object'),
  snapshot_digest text NOT NULL CHECK(length(snapshot_digest)=32),
  updated_by text NOT NULL CHECK(length(btrim(updated_by)) BETWEEN 1 AND 200),
  updated_tick bigint NOT NULL CHECK(updated_tick>=dispatched_tick),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(investigation_id,request_id),
  UNIQUE(investigation_id,owner_division,record_ref)
);

CREATE INDEX investigation_specialist_owner_division_idx
  ON sw_police.investigation_specialist_owner_record(investigation_id,owner_division,updated_tick);

CREATE TABLE sw_police.investigation_specialist_owner_event (
  investigation_id text NOT NULL,
  request_id text NOT NULL,
  record_version integer NOT NULL CHECK(record_version>=1),
  event_id text NOT NULL CHECK(length(btrim(event_id)) BETWEEN 1 AND 160),
  event_kind text NOT NULL CHECK(event_kind IN ('OWNER_RECORD_CREATED','OWNER_RECORD_PROGRESS_RECORDED')),
  owner_division text NOT NULL,
  record_ref text NOT NULL,
  record_type text NOT NULL,
  payload_digest text NOT NULL,
  dispatched_by text NOT NULL,
  dispatched_tick bigint NOT NULL,
  actor_ref text NOT NULL CHECK(length(btrim(actor_ref)) BETWEEN 1 AND 200),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 1000),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 8 AND 160),
  snapshot_digest text NOT NULL CHECK(length(snapshot_digest)=32),
  snapshot jsonb NOT NULL CHECK(jsonb_typeof(snapshot)='object'),
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(investigation_id,request_id,record_version),
  UNIQUE(investigation_id,request_id,event_id),
  FOREIGN KEY(investigation_id,request_id)
    REFERENCES sw_police.investigation_specialist_owner_record(investigation_id,request_id)
    DEFERRABLE INITIALLY DEFERRED
);

CREATE FUNCTION sw_police.reject_specialist_owner_event_mutation()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_police
AS $bp16_owner_immutable$
BEGIN
  RAISE EXCEPTION 'BP16 specialist owner events are append-only';
END
$bp16_owner_immutable$;

CREATE TRIGGER investigation_specialist_owner_event_append_only
  BEFORE UPDATE OR DELETE ON sw_police.investigation_specialist_owner_event
  FOR EACH ROW EXECUTE FUNCTION sw_police.reject_specialist_owner_event_mutation();

CREATE FUNCTION sw_police.save_investigation_specialist_owner_record(
  p_investigation_id text,
  p_request_id text,
  p_owner_division text,
  p_record_ref text,
  p_record_type text,
  p_payload_digest text,
  p_dispatched_by text,
  p_dispatched_tick bigint,
  p_expected_version integer,
  p_snapshot jsonb,
  p_actor_ref text,
  p_tick bigint,
  p_reason text,
  p_event_id text,
  p_idempotency_key text
) RETURNS TABLE(record_version integer,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp16_owner_save$
DECLARE
  v_row sw_police.investigation_specialist_owner_record%ROWTYPE;
  v_prior sw_police.investigation_specialist_owner_event%ROWTYPE;
  v_new_version integer;
  v_kind text;
  v_digest text;
BEGIN
  IF p_investigation_id IS NULL OR length(btrim(p_investigation_id)) NOT BETWEEN 1 AND 128
     OR p_request_id IS NULL OR length(btrim(p_request_id)) NOT BETWEEN 1 AND 160
     OR p_owner_division NOT IN ('BP17','BP18','BP19','BP20','BP21','BP22','BP23','BP24','BP25','BP26','BP27')
     OR p_record_ref IS NULL OR length(btrim(p_record_ref)) NOT BETWEEN 1 AND 160
     OR p_record_type IS NULL OR length(btrim(p_record_type)) NOT BETWEEN 1 AND 200
     OR p_payload_digest IS NULL OR p_payload_digest !~ '^[0-9a-f]{64}$'
     OR p_dispatched_by IS NULL OR length(btrim(p_dispatched_by)) NOT BETWEEN 1 AND 200
     OR p_dispatched_tick IS NULL OR p_dispatched_tick<0
     OR p_expected_version IS NULL OR p_expected_version<0
     OR NOT (
       (p_owner_division='BP17' AND p_record_type LIKE 'runtime.bp17_victims_witnesses.%') OR
       (p_owner_division='BP18' AND p_record_type LIKE 'runtime.bp18_suspects_offenders.%') OR
       (p_owner_division='BP19' AND p_record_type LIKE 'runtime.bp19_interviews.%') OR
       (p_owner_division='BP20' AND p_record_type LIKE 'runtime.bp20_surveillance.%') OR
       (p_owner_division='BP21' AND p_record_type LIKE 'runtime.bp21_intelligence.%') OR
       (p_owner_division='BP22' AND p_record_type LIKE 'runtime.bp22_crime_scenes.%') OR
       (p_owner_division='BP23' AND p_record_type LIKE 'runtime.bp23_evidence_management.%') OR
       (p_owner_division='BP24' AND p_record_type LIKE 'runtime.bp24_forensic_examination.%') OR
       (p_owner_division='BP25' AND p_record_type LIKE 'runtime.bp25_arrests_warrants.%') OR
       (p_owner_division='BP26' AND p_record_type LIKE 'runtime.bp26_custody_detention.%') OR
       (p_owner_division='BP27' AND p_record_type LIKE 'runtime.bp27_legal_processes.%')
     )
     OR p_snapshot IS NULL OR jsonb_typeof(p_snapshot)<>'object'
     OR octet_length(p_snapshot::text)>1048576
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 200
     OR p_tick IS NULL OR p_tick<p_dispatched_tick
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 1000
     OR p_event_id IS NULL OR length(btrim(p_event_id)) NOT BETWEEN 1 AND 160
     OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key)) NOT BETWEEN 8 AND 160
  THEN
    RAISE EXCEPTION 'invalid BP16 specialist owner snapshot command';
  END IF;

  IF p_snapshot->>'$type' IS NULL OR p_snapshot->'$fields' IS NULL
     OR jsonb_typeof(p_snapshot->'$fields')<>'object'
  THEN
    RAISE EXCEPTION 'BP16 specialist owner snapshot must be a typed source-domain record';
  END IF;

  v_digest:=md5(p_snapshot::text);
  PERFORM pg_advisory_xact_lock(hashtextextended(
    'BP16:OWNER:'||p_investigation_id||':'||p_request_id,0));

  SELECT * INTO v_prior FROM sw_police.investigation_specialist_owner_event
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_prior.investigation_id<>p_investigation_id
       OR v_prior.request_id<>p_request_id
       OR v_prior.event_id<>p_event_id
       OR v_prior.actor_ref<>p_actor_ref
       OR v_prior.effective_tick<>p_tick
       OR v_prior.reason<>p_reason
       OR v_prior.owner_division<>p_owner_division
       OR v_prior.record_ref<>p_record_ref
       OR v_prior.record_type<>p_record_type
       OR v_prior.payload_digest<>p_payload_digest
       OR v_prior.dispatched_by<>p_dispatched_by
       OR v_prior.dispatched_tick<>p_dispatched_tick
       OR v_prior.snapshot_digest<>v_digest
       OR v_prior.snapshot<>p_snapshot
    THEN
      RAISE EXCEPTION 'BP16 specialist owner idempotency conflict';
    END IF;
    RETURN QUERY SELECT v_prior.record_version,true;
    RETURN;
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM sw_police.investigation_record i,
         LATERAL jsonb_array_elements(i.snapshot->'items') AS item
    WHERE i.investigation_id=p_investigation_id
      AND item->>'record_id'=p_request_id
      AND item->>'kind'='SPECIALIST_REQUEST'
  ) THEN
    RAISE EXCEPTION 'BP16 specialist owner record requires an existing specialist request';
  END IF;

  SELECT * INTO v_row
  FROM sw_police.investigation_specialist_owner_record
  WHERE investigation_id=p_investigation_id AND request_id=p_request_id
  FOR UPDATE;

  IF NOT FOUND THEN
    IF p_expected_version<>0 THEN
      RAISE EXCEPTION 'BP16 specialist owner initial version conflict';
    END IF;
    v_new_version:=1;
    v_kind:='OWNER_RECORD_CREATED';
    INSERT INTO sw_police.investigation_specialist_owner_record(
      investigation_id,request_id,owner_division,record_ref,record_type,
      payload_digest,dispatched_by,dispatched_tick,record_version,
      snapshot,snapshot_digest,updated_by,updated_tick
    ) VALUES (
      p_investigation_id,p_request_id,p_owner_division,p_record_ref,p_record_type,
      p_payload_digest,p_dispatched_by,p_dispatched_tick,v_new_version,
      p_snapshot,v_digest,p_actor_ref,p_tick
    );
  ELSE
    IF v_row.record_version<>p_expected_version THEN
      RAISE EXCEPTION 'BP16 specialist owner optimistic version conflict';
    END IF;
    IF p_tick<v_row.updated_tick THEN
      RAISE EXCEPTION 'BP16 specialist owner event tick must be monotonic';
    END IF;
    IF v_row.owner_division<>p_owner_division
       OR v_row.record_ref<>p_record_ref
       OR v_row.record_type<>p_record_type
       OR v_row.payload_digest<>p_payload_digest
       OR v_row.dispatched_by<>p_dispatched_by
       OR v_row.dispatched_tick<>p_dispatched_tick
    THEN
      RAISE EXCEPTION 'BP16 specialist owner identity and dispatch provenance are immutable';
    END IF;
    v_new_version:=v_row.record_version+1;
    v_kind:='OWNER_RECORD_PROGRESS_RECORDED';
    UPDATE sw_police.investigation_specialist_owner_record
    SET record_version=v_new_version,snapshot=p_snapshot,snapshot_digest=v_digest,
        updated_by=p_actor_ref,updated_tick=p_tick,updated_at=now()
    WHERE investigation_id=p_investigation_id AND request_id=p_request_id;
  END IF;

  INSERT INTO sw_police.investigation_specialist_owner_event(
    investigation_id,request_id,record_version,event_id,event_kind,
    owner_division,record_ref,record_type,payload_digest,dispatched_by,dispatched_tick,
    actor_ref,effective_tick,reason,idempotency_key,snapshot_digest,snapshot
  ) VALUES (
    p_investigation_id,p_request_id,v_new_version,p_event_id,v_kind,
    p_owner_division,p_record_ref,p_record_type,p_payload_digest,p_dispatched_by,p_dispatched_tick,
    p_actor_ref,p_tick,p_reason,p_idempotency_key,v_digest,p_snapshot
  );

  RETURN QUERY SELECT v_new_version,false;
END
$bp16_owner_save$;

REVOKE ALL ON sw_police.investigation_specialist_owner_record,
  sw_police.investigation_specialist_owner_event FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.investigation_specialist_owner_record,
  sw_police.investigation_specialist_owner_event TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.save_investigation_specialist_owner_record(
  text,text,text,text,text,text,text,bigint,integer,jsonb,text,bigint,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.save_investigation_specialist_owner_record(
  text,text,text,text,text,text,text,bigint,integer,jsonb,text,bigint,text,text,text
) TO sw_game_command;

COMMIT;
