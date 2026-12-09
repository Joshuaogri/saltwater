-- BP15 durable case-administration snapshots and append-only revision history.
-- Additive to 0250: no production execution is implied by this proposal.
BEGIN;

ALTER TABLE sw_police.case_record
 ADD COLUMN case_admin_version integer NOT NULL DEFAULT 0 CHECK(case_admin_version>=0),
 ADD COLUMN case_admin_payload jsonb NOT NULL DEFAULT '{}'::jsonb
   CHECK(jsonb_typeof(case_admin_payload)='object');

ALTER TABLE sw_police.case_event
 ADD COLUMN case_admin_payload jsonb;

ALTER TABLE sw_police.case_event
 DROP CONSTRAINT case_event_event_kind_check;
ALTER TABLE sw_police.case_event
 ADD CONSTRAINT case_event_event_kind_check CHECK(event_kind IN (
  'CASE_REGISTERED','CASE_OWNER_ASSIGNED','CASE_STATE_CHANGED',
  'CASE_ADMINISTRATION_UPDATED'
));

CREATE FUNCTION sw_police.update_case_administration(
 p_case_id text,p_expected_version integer,p_payload jsonb,p_actor_ref text,
 p_tick bigint,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(case_id text,case_admin_version integer,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police
AS $bp15_admin$
DECLARE v_case sw_police.case_record%ROWTYPE; v_prior sw_police.case_event%ROWTYPE;
BEGIN
 IF p_case_id IS NULL OR p_expected_version IS NULL OR p_expected_version<0
 OR p_payload IS NULL OR jsonb_typeof(p_payload)<>'object'
 OR octet_length(p_payload::text)>32768
 OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 200
 OR p_tick IS NULL OR p_tick<0
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 500
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 THEN RAISE EXCEPTION 'invalid BP15 case administration command'; END IF;

 IF EXISTS (SELECT 1 FROM jsonb_object_keys(p_payload) AS object_keys(key) WHERE object_keys.key NOT IN (
  'summary','priority','urgency','complexity','sensitivity','supervisor_ref','unit_ref',
  'assisting_officer_refs','related_case_refs','party_refs','document_refs',
  'referrals','reviews','handovers','next_review_tick','closure_outcome'
 )) THEN RAISE EXCEPTION 'unknown BP15 case administration field'; END IF;

 IF p_payload ? 'summary' AND
  (jsonb_typeof(p_payload->'summary')<>'string' OR length(p_payload->>'summary')>2000)
 THEN RAISE EXCEPTION 'invalid BP15 case summary'; END IF;
 IF p_payload ? 'priority' AND (jsonb_typeof(p_payload->'priority')<>'string' OR p_payload->>'priority' NOT IN ('CRITICAL','HIGH','MEDIUM','LOW'))
 THEN RAISE EXCEPTION 'invalid BP15 case priority'; END IF;
 IF p_payload ? 'urgency' AND (jsonb_typeof(p_payload->'urgency')<>'string' OR p_payload->>'urgency' NOT IN ('IMMEDIATE','URGENT','ROUTINE','DEFERRED'))
 THEN RAISE EXCEPTION 'invalid BP15 case urgency'; END IF;
 IF p_payload ? 'complexity' AND (jsonb_typeof(p_payload->'complexity')<>'string' OR p_payload->>'complexity' NOT IN ('STRAIGHTFORWARD','STANDARD','COMPLEX','EXCEPTIONAL'))
 THEN RAISE EXCEPTION 'invalid BP15 case complexity'; END IF;
 IF p_payload ? 'sensitivity' AND (jsonb_typeof(p_payload->'sensitivity')<>'string' OR p_payload->>'sensitivity' NOT IN ('ORDINARY','RESTRICTED','HIGHLY_SENSITIVE'))
 THEN RAISE EXCEPTION 'invalid BP15 case sensitivity'; END IF;
 IF p_payload ? 'supervisor_ref' AND jsonb_typeof(p_payload->'supervisor_ref') NOT IN ('string','null')
 THEN RAISE EXCEPTION 'invalid BP15 supervisor reference'; END IF;
 IF p_payload ? 'unit_ref' AND jsonb_typeof(p_payload->'unit_ref') NOT IN ('string','null')
 THEN RAISE EXCEPTION 'invalid BP15 unit reference'; END IF;
 IF p_payload ? 'next_review_tick' AND (jsonb_typeof(p_payload->'next_review_tick') NOT IN ('number','null') OR (jsonb_typeof(p_payload->'next_review_tick')='number' AND ((p_payload->>'next_review_tick')::numeric<0 OR trunc((p_payload->>'next_review_tick')::numeric)<>(p_payload->>'next_review_tick')::numeric)))
 THEN RAISE EXCEPTION 'invalid BP15 next review tick'; END IF;
 IF p_payload ? 'closure_outcome' AND
  (jsonb_typeof(p_payload->'closure_outcome') NOT IN ('string','null') OR
   (jsonb_typeof(p_payload->'closure_outcome')='string' AND
    p_payload->>'closure_outcome' NOT IN ('ADMINISTRATIVE','REFERRED','NO_FURTHER_ACTION','DUPLICATE_LINKED','OTHER')))
 THEN RAISE EXCEPTION 'invalid BP15 closure outcome'; END IF;

 IF EXISTS (SELECT 1 FROM (VALUES
  ('assisting_officer_refs'),('related_case_refs')
 ) AS a(key) WHERE p_payload ? a.key AND jsonb_typeof(p_payload->a.key)<>'array')
 THEN RAISE EXCEPTION 'BP15 reference collections must be arrays'; END IF;
 IF EXISTS (SELECT 1 FROM jsonb_array_elements(coalesce(p_payload->'assisting_officer_refs','[]'::jsonb)) AS entries(value) WHERE jsonb_typeof(entries.value)<>'string')
 OR EXISTS (SELECT 1 FROM jsonb_array_elements(coalesce(p_payload->'related_case_refs','[]'::jsonb)) AS entries(value) WHERE jsonb_typeof(entries.value)<>'string')
 THEN RAISE EXCEPTION 'BP15 reference arrays must contain strings'; END IF;
 IF EXISTS (SELECT 1 FROM (VALUES
  ('party_refs'),('document_refs'),('referrals'),('reviews'),('handovers')
 ) AS a(key) WHERE p_payload ? a.key AND jsonb_typeof(p_payload->a.key)<>'array')
 THEN RAISE EXCEPTION 'BP15 structured collections must be arrays'; END IF;
 IF EXISTS (SELECT 1 FROM jsonb_array_elements(coalesce(p_payload->'party_refs','[]'::jsonb)) AS entries(value) WHERE jsonb_typeof(entries.value)<>'object')
 OR EXISTS (SELECT 1 FROM jsonb_array_elements(coalesce(p_payload->'document_refs','[]'::jsonb)) AS entries(value) WHERE jsonb_typeof(entries.value)<>'object')
 OR EXISTS (SELECT 1 FROM jsonb_array_elements(coalesce(p_payload->'referrals','[]'::jsonb)) AS entries(value) WHERE jsonb_typeof(entries.value)<>'object')
 OR EXISTS (SELECT 1 FROM jsonb_array_elements(coalesce(p_payload->'reviews','[]'::jsonb)) AS entries(value) WHERE jsonb_typeof(entries.value)<>'object')
 OR EXISTS (SELECT 1 FROM jsonb_array_elements(coalesce(p_payload->'handovers','[]'::jsonb)) AS entries(value) WHERE jsonb_typeof(entries.value)<>'object')
 THEN RAISE EXCEPTION 'BP15 structured collections must contain objects'; END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('BP15:CASE:'||p_case_id,0));
 SELECT * INTO v_case FROM sw_police.case_record WHERE case_record.case_id=p_case_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'BP15 case not found'; END IF;

 SELECT * INTO v_prior FROM sw_police.case_event WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_prior.case_id<>p_case_id OR v_prior.event_kind<>'CASE_ADMINISTRATION_UPDATED'
   OR v_prior.case_admin_payload IS DISTINCT FROM p_payload
   OR v_prior.actor_ref<>p_actor_ref OR v_prior.effective_tick<>p_tick
   OR v_prior.reason<>p_reason OR v_prior.source_ref<>p_source_ref
  THEN RAISE EXCEPTION 'BP15 case administration idempotency conflict'; END IF;
  RETURN QUERY SELECT p_case_id,v_case.case_admin_version,true; RETURN;
 END IF;

 IF v_case.case_admin_version<>p_expected_version THEN
  RAISE EXCEPTION 'BP15 case administration version conflict';
 END IF;
 IF p_tick<v_case.last_event_tick THEN RAISE EXCEPTION 'BP15 case event tick must be monotonic'; END IF;

 UPDATE sw_police.case_record AS case_row
 SET case_admin_payload=p_payload,
     case_admin_version=case_row.case_admin_version+1,
     last_event_tick=p_tick
 WHERE case_row.case_id=p_case_id
 RETURNING case_row.* INTO v_case;

 INSERT INTO sw_police.case_event(
  case_id,event_kind,actor_ref,effective_tick,reason,source_ref,idempotency_key,case_admin_payload
 ) VALUES (
  p_case_id,'CASE_ADMINISTRATION_UPDATED',p_actor_ref,p_tick,p_reason,p_source_ref,
  p_idempotency_key,p_payload
 );
 RETURN QUERY SELECT p_case_id,v_case.case_admin_version,false;
END
$bp15_admin$;

REVOKE ALL ON FUNCTION sw_police.update_case_administration(text,integer,jsonb,text,bigint,text,text,text)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.update_case_administration(text,integer,jsonb,text,bigint,text,text,text)
 TO sw_game_command;

COMMIT;
