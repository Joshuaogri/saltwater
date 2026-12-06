-- BP10 append-only field reports, controlled amendments and independent review.
-- Proposal for disposable acceptance; never applied to production Neon here.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('FIELD_ACTIVITY_REPORT_SUBMITTED','Field activity report submitted by its accountable officer'),
 ('FIELD_ACTIVITY_REPORT_ACCEPTED','Field activity report accepted by an independent reviewer'),
 ('FIELD_ACTIVITY_REPORT_RETURNED','Field activity report returned for correction by an independent reviewer')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.field_activity_report (
  report_id uuid PRIMARY KEY,
  field_activity_id uuid NOT NULL REFERENCES sw_police.field_activity(field_activity_id),
  report_version integer NOT NULL CHECK(report_version>0),
  supersedes_report_id uuid REFERENCES sw_police.field_activity_report(report_id),
  narrative text NOT NULL CHECK(length(btrim(narrative)) BETWEEN 20 AND 10000),
  activity_end_tick bigint NOT NULL CHECK(activity_end_tick>=0),
  submitted_tick bigint NOT NULL CHECK(submitted_tick>=activity_end_tick),
  author_actor_ref text NOT NULL CHECK(author_actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 1 AND 200),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 10 AND 1000),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 8 AND 128),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  UNIQUE(field_activity_id,report_version),
  CHECK((report_version=1 AND supersedes_report_id IS NULL)
     OR (report_version>1 AND supersedes_report_id IS NOT NULL))
);
CREATE INDEX field_activity_report_history_idx
  ON sw_police.field_activity_report(field_activity_id,report_version DESC);

CREATE TABLE sw_police.field_activity_report_review (
  review_id uuid PRIMARY KEY,
  report_id uuid NOT NULL UNIQUE REFERENCES sw_police.field_activity_report(report_id),
  decision text NOT NULL CHECK(decision IN ('accepted','returned')),
  reviewer_actor_ref text NOT NULL CHECK(reviewer_actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  reviewed_tick bigint NOT NULL CHECK(reviewed_tick>=0),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 10 AND 1000),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 8 AND 128),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);

CREATE FUNCTION sw_police.reject_field_activity_report_mutation()
RETURNS trigger LANGUAGE plpgsql AS $bp10_report$
BEGIN
  RAISE EXCEPTION '% is append-only; submit a new report version or review record',TG_TABLE_NAME;
END
$bp10_report$;
CREATE TRIGGER field_activity_report_immutable
BEFORE UPDATE OR DELETE ON sw_police.field_activity_report
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_field_activity_report_mutation();
CREATE TRIGGER field_activity_report_review_immutable
BEFORE UPDATE OR DELETE ON sw_police.field_activity_report_review
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_field_activity_report_mutation();

CREATE FUNCTION sw_police.submit_field_activity_report(
  p_report_id uuid,p_field_activity_id uuid,p_report_version integer,
  p_supersedes_report_id uuid,p_narrative text,p_actor_ref text,
  p_reason text,p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(report_id uuid,report_version integer,activity_end_tick bigint,
                submitted_tick bigint,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $submit_report$
DECLARE
  v_activity sw_police.field_activity%ROWTYPE;
  v_existing sw_police.field_activity_report%ROWTYPE;
  v_latest sw_police.field_activity_report%ROWTYPE;
  v_tick bigint;
  v_event_id bigint;
BEGIN
  IF p_report_id IS NULL OR p_field_activity_id IS NULL
     OR p_report_version IS NULL OR p_report_version<1
     OR length(btrim(coalesce(p_narrative,''))) NOT BETWEEN 20 AND 10000
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 128
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'field report requires a completed activity, accountable officer, narrative and provenance';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('BP10:FIELD_REPORT:'||p_field_activity_id::text,10194));
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  IF p_effective_tick<>v_tick THEN
    RAISE EXCEPTION 'field report submission must use the current committed simulation tick';
  END IF;

  SELECT * INTO v_existing FROM sw_police.field_activity_report
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.report_id<>p_report_id
       OR v_existing.field_activity_id<>p_field_activity_id
       OR v_existing.report_version<>p_report_version
       OR v_existing.supersedes_report_id IS DISTINCT FROM p_supersedes_report_id
       OR v_existing.narrative<>p_narrative
       OR v_existing.author_actor_ref<>p_actor_ref
       OR v_existing.reason<>p_reason
       OR v_existing.source_ref<>p_source_ref
       OR v_existing.submitted_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'field report idempotency key conflicts with the original payload';
    END IF;
    RETURN QUERY SELECT v_existing.report_id,v_existing.report_version,
      v_existing.activity_end_tick,v_existing.submitted_tick,v_existing.source_event_id;
    RETURN;
  END IF;

  SELECT * INTO STRICT v_activity FROM sw_police.field_activity
  WHERE field_activity_id=p_field_activity_id FOR UPDATE;
  IF v_activity.status NOT IN ('completed','cancelled','handed_over','unable')
     OR v_activity.completed_tick IS NULL THEN
    RAISE EXCEPTION 'field report can only be submitted after a terminal activity outcome';
  END IF;
  IF v_activity.actor_ref<>p_actor_ref THEN
    RAISE EXCEPTION 'field report author must be the accountable officer recorded on the activity';
  END IF;
  SELECT * INTO v_latest FROM sw_police.field_activity_report
  WHERE field_activity_id=p_field_activity_id
  ORDER BY report_version DESC LIMIT 1;
  IF NOT FOUND THEN
    IF p_report_version<>1 OR p_supersedes_report_id IS NOT NULL THEN
      RAISE EXCEPTION 'first field report must be version 1 without a superseded report';
    END IF;
  ELSE
    IF p_report_version<>v_latest.report_version+1
       OR p_supersedes_report_id IS DISTINCT FROM v_latest.report_id
       OR NOT EXISTS (
         SELECT 1 FROM sw_police.field_activity_report_review r
         WHERE r.report_id=v_latest.report_id AND r.decision='returned'
       ) THEN
      RAISE EXCEPTION 'a new report version must supersede the latest returned report';
    END IF;
  END IF;

  v_event_id:=sw_runtime.submit_event_work(
    'FIELD_ACTIVITY_REPORT_SUBMITTED','police','bp10:field-activity:report',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
    p_source_ref,NULL,p_field_activity_id,'police_operational',5
  );
  INSERT INTO sw_police.field_activity_report(
    report_id,field_activity_id,report_version,supersedes_report_id,narrative,
    activity_end_tick,submitted_tick,author_actor_ref,authority_ref,reason,
    source_ref,source_event_id,idempotency_key
  ) VALUES (
    p_report_id,p_field_activity_id,p_report_version,p_supersedes_report_id,p_narrative,
    v_activity.completed_tick,p_effective_tick,p_actor_ref,v_activity.authority_ref,
    p_reason,p_source_ref,v_event_id,p_idempotency_key
  );
  RETURN QUERY SELECT p_report_id,p_report_version,v_activity.completed_tick,p_effective_tick,v_event_id;
END
$submit_report$;

CREATE FUNCTION sw_police.review_field_activity_report(
  p_review_id uuid,p_report_id uuid,p_decision text,p_reviewer_actor_ref text,
  p_reason text,p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(review_id uuid,report_id uuid,decision text,reviewed_tick bigint,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $review_report$
DECLARE
  v_report sw_police.field_activity_report%ROWTYPE;
  v_activity sw_police.field_activity%ROWTYPE;
  v_existing sw_police.field_activity_report_review%ROWTYPE;
  v_tick bigint;
  v_event_id bigint;
  v_event_code text;
BEGIN
  IF p_review_id IS NULL OR p_report_id IS NULL
     OR p_decision IS NULL OR p_decision NOT IN ('accepted','returned')
     OR p_reviewer_actor_ref IS NULL OR p_reviewer_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 128
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'field report review requires a distinct authorised reviewer and decision provenance';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('BP10:FIELD_REPORT_REVIEW:'||p_report_id::text,10195));
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  IF p_effective_tick<>v_tick THEN
    RAISE EXCEPTION 'field report review must use the current committed simulation tick';
  END IF;
  SELECT * INTO v_existing FROM sw_police.field_activity_report_review
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.review_id<>p_review_id OR v_existing.report_id<>p_report_id
       OR v_existing.decision<>p_decision
       OR v_existing.reviewer_actor_ref<>p_reviewer_actor_ref
       OR v_existing.reason<>p_reason OR v_existing.source_ref<>p_source_ref
       OR v_existing.reviewed_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'field report review idempotency key conflicts with the original payload';
    END IF;
    RETURN QUERY SELECT v_existing.review_id,v_existing.report_id,
      v_existing.decision,v_existing.reviewed_tick,v_existing.source_event_id;
    RETURN;
  END IF;
  SELECT * INTO STRICT v_report FROM sw_police.field_activity_report
  WHERE report_id=p_report_id FOR UPDATE;
  SELECT * INTO STRICT v_activity FROM sw_police.field_activity
  WHERE field_activity_id=v_report.field_activity_id;
  IF p_reviewer_actor_ref=v_report.author_actor_ref THEN
    RAISE EXCEPTION 'field report must be reviewed by an officer other than its author';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM sw_police.unit_deployment_member dm
    JOIN sw_police.unit_membership m USING(membership_id)
    JOIN sw_police.personnel_service_current p USING(personnel_id)
    WHERE dm.deployment_id=v_activity.deployment_id
      AND dm.assigned_tick<=p_effective_tick
      AND (dm.released_tick IS NULL OR dm.released_tick>p_effective_tick)
      AND m.effective_from_tick<=p_effective_tick
      AND (m.actual_end_tick IS NULL OR m.actual_end_tick>p_effective_tick)
      AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
      AND p.service_state IN ('active','probationary')
      AND p.person_id=substring(p_reviewer_actor_ref from 16)::integer
  ) THEN
    RAISE EXCEPTION 'field report reviewer must be an active member of the originating deployment';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.field_activity_report_review WHERE report_id=p_report_id) THEN
    RAISE EXCEPTION 'field report already has a final review; amendments require a new report version';
  END IF;
  v_event_code:=CASE p_decision
    WHEN 'accepted' THEN 'FIELD_ACTIVITY_REPORT_ACCEPTED'
    ELSE 'FIELD_ACTIVITY_REPORT_RETURNED' END;
  v_event_id:=sw_runtime.submit_event_work(
    v_event_code,'police','bp10:field-activity:report-review',1,1,
    p_effective_tick,0,p_idempotency_key,p_reviewer_actor_ref,'bp10',
    p_source_ref,NULL,p_report_id,'police_operational',5
  );
  INSERT INTO sw_police.field_activity_report_review(
    review_id,report_id,decision,reviewer_actor_ref,reviewed_tick,
    reason,source_ref,source_event_id,idempotency_key
  ) VALUES (
    p_review_id,p_report_id,p_decision,p_reviewer_actor_ref,p_effective_tick,
    p_reason,p_source_ref,v_event_id,p_idempotency_key
  );
  RETURN QUERY SELECT p_review_id,p_report_id,p_decision,p_effective_tick,v_event_id;
END
$review_report$;

CREATE FUNCTION sw_police.field_activity_report_history(
  p_field_activity_id uuid,p_limit integer DEFAULT 20
) RETURNS TABLE(
  report_id uuid,report_version integer,supersedes_report_id uuid,narrative text,
  activity_end_tick bigint,submitted_tick bigint,author_actor_ref text,
  review_state text,reviewer_actor_ref text,reviewed_tick bigint,review_reason text
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $report_history$
  SELECT r.report_id,r.report_version,r.supersedes_report_id,r.narrative,
         r.activity_end_tick,r.submitted_tick,r.author_actor_ref,
         coalesce(rv.decision,'pending'),rv.reviewer_actor_ref,rv.reviewed_tick,rv.reason
  FROM sw_police.field_activity_report r
  LEFT JOIN sw_police.field_activity_report_review rv USING(report_id)
  WHERE r.field_activity_id=p_field_activity_id
  ORDER BY r.report_version DESC
  LIMIT greatest(1,least(coalesce(p_limit,20),100))
$report_history$;

REVOKE ALL ON TABLE sw_police.field_activity_report,
  sw_police.field_activity_report_review FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.submit_field_activity_report(
  uuid,uuid,integer,uuid,text,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.review_field_activity_report(
  uuid,uuid,text,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.field_activity_report_history(uuid,integer)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.submit_field_activity_report(
  uuid,uuid,integer,uuid,text,text,text,text,text,bigint
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.review_field_activity_report(
  uuid,uuid,text,text,text,text,text,bigint
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.field_activity_report_history(uuid,integer)
  TO sw_game_readonly,sw_game_command;

COMMIT;

     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 128
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'field report requires a completed activity, accountable officer, narrative and provenance';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('BP10:FIELD_REPORT:'||p_field_activity_id::text,10194));
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  IF p_effective_tick<>v_tick THEN
    RAISE EXCEPTION 'field report submission must use the current committed simulation tick';
  END IF;

  SELECT * INTO v_existing FROM sw_police.field_activity_report
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.report_id<>p_report_id
       OR v_existing.field_activity_id<>p_field_activity_id
       OR v_existing.report_version<>p_report_version
       OR v_existing.supersedes_report_id IS DISTINCT FROM p_supersedes_report_id
       OR v_existing.narrative<>p_narrative
       OR v_existing.author_actor_ref<>p_actor_ref
       OR v_existing.reason<>p_reason
       OR v_existing.source_ref<>p_source_ref
       OR v_existing.submitted_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'field report idempotency key conflicts with the original payload';
    END IF;
    RETURN QUERY SELECT v_existing.report_id,v_existing.report_version,
      v_existing.activity_end_tick,v_existing.submitted_tick,v_existing.source_event_id;
    RETURN;
  END IF;

  SELECT * INTO STRICT v_activity FROM sw_police.field_activity
  WHERE field_activity_id=p_field_activity_id FOR UPDATE;
  IF v_activity.status NOT IN ('completed','cancelled','handed_over','unable')
     OR v_activity.completed_tick IS NULL THEN
    RAISE EXCEPTION 'field report can only be submitted after a terminal activity outcome';
  END IF;
  IF v_activity.actor_ref<>p_actor_ref THEN
    RAISE EXCEPTION 'field report author must be the accountable officer recorded on the activity';
  END IF;
  SELECT * INTO v_latest FROM sw_police.field_activity_report
  WHERE field_activity_id=p_field_activity_id
  ORDER BY report_version DESC LIMIT 1;
  IF NOT FOUND THEN
    IF p_report_version<>1 OR p_supersedes_report_id IS NOT NULL THEN
      RAISE EXCEPTION 'first field report must be version 1 without a superseded report';
    END IF;
  ELSE
    IF p_report_version<>v_latest.report_version+1
       OR p_supersedes_report_id IS DISTINCT FROM v_latest.report_id
       OR NOT EXISTS (
         SELECT 1 FROM sw_police.field_activity_report_review r
         WHERE r.report_id=v_latest.report_id AND r.decision='returned'
       ) THEN
      RAISE EXCEPTION 'a new report version must supersede the latest returned report';
    END IF;
  END IF;

  v_event_id:=sw_runtime.submit_event_work(
    'FIELD_ACTIVITY_REPORT_SUBMITTED','police','bp10:field-activity:report',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
    p_source_ref,NULL,p_field_activity_id,'police_operational',5
  );
  INSERT INTO sw_police.field_activity_report(
    report_id,field_activity_id,report_version,supersedes_report_id,narrative,
    activity_end_tick,submitted_tick,author_actor_ref,authority_ref,reason,
    source_ref,source_event_id,idempotency_key
  ) VALUES (
    p_report_id,p_field_activity_id,p_report_version,p_supersedes_report_id,p_narrative,
    v_activity.completed_tick,p_effective_tick,p_actor_ref,v_activity.authority_ref,
    p_reason,p_source_ref,v_event_id,p_idempotency_key
  );
  RETURN QUERY SELECT p_report_id,p_report_version,v_activity.completed_tick,p_effective_tick,v_event_id;
END
$submit_report$;

CREATE FUNCTION sw_police.review_field_activity_report(
  p_review_id uuid,p_report_id uuid,p_decision text,p_reviewer_actor_ref text,
  p_reason text,p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(review_id uuid,report_id uuid,decision text,reviewed_tick bigint,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $review_report$
DECLARE
  v_report sw_police.field_activity_report%ROWTYPE;
  v_activity sw_police.field_activity%ROWTYPE;
  v_existing sw_police.field_activity_report_review%ROWTYPE;
  v_tick bigint;
  v_event_id bigint;
  v_event_code text;
BEGIN
  IF p_review_id IS NULL OR p_report_id IS NULL
     OR p_decision NOT IN ('accepted','returned')
     OR p_reviewer_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 128
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'field report review requires a distinct authorised reviewer and decision provenance';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('BP10:FIELD_REPORT_REVIEW:'||p_report_id::text,10195));
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  IF p_effective_tick<>v_tick THEN
    RAISE EXCEPTION 'field report review must use the current committed simulation tick';
  END IF;
  SELECT * INTO v_existing FROM sw_police.field_activity_report_review
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.review_id<>p_review_id OR v_existing.report_id<>p_report_id
       OR v_existing.decision<>p_decision
       OR v_existing.reviewer_actor_ref<>p_reviewer_actor_ref
       OR v_existing.reason<>p_reason OR v_existing.source_ref<>p_source_ref
       OR v_existing.reviewed_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'field report review idempotency key conflicts with the original payload';
    END IF;
    RETURN QUERY SELECT v_existing.review_id,v_existing.report_id,
      v_existing.decision,v_existing.reviewed_tick,v_existing.source_event_id;
    RETURN;
  END IF;
  SELECT * INTO STRICT v_report FROM sw_police.field_activity_report
  WHERE report_id=p_report_id FOR UPDATE;
  SELECT * INTO STRICT v_activity FROM sw_police.field_activity
  WHERE field_activity_id=v_report.field_activity_id;
  IF p_reviewer_actor_ref=v_report.author_actor_ref THEN
    RAISE EXCEPTION 'field report must be reviewed by an officer other than its author';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM sw_police.unit_deployment_member dm
    JOIN sw_police.unit_membership m USING(membership_id)
    JOIN sw_police.personnel_service_current p USING(personnel_id)
    WHERE dm.deployment_id=v_activity.deployment_id
      AND dm.assigned_tick<=p_effective_tick
      AND (dm.released_tick IS NULL OR dm.released_tick>p_effective_tick)
      AND m.effective_from_tick<=p_effective_tick
      AND (m.actual_end_tick IS NULL OR m.actual_end_tick>p_effective_tick)
      AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
      AND p.service_state IN ('active','probationary')
      AND p.person_id=substring(p_reviewer_actor_ref from 16)::integer
  ) THEN
    RAISE EXCEPTION 'field report reviewer must be an active member of the originating deployment';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.field_activity_report_review WHERE report_id=p_report_id) THEN
    RAISE EXCEPTION 'field report already has a final review; amendments require a new report version';
  END IF;
  v_event_code:=CASE p_decision
    WHEN 'accepted' THEN 'FIELD_ACTIVITY_REPORT_ACCEPTED'
    ELSE 'FIELD_ACTIVITY_REPORT_RETURNED' END;
  v_event_id:=sw_runtime.submit_event_work(
    v_event_code,'police','bp10:field-activity:report-review',1,1,
    p_effective_tick,0,p_idempotency_key,p_reviewer_actor_ref,'bp10',
    p_source_ref,NULL,p_report_id,'police_operational',5
  );
  INSERT INTO sw_police.field_activity_report_review(
    review_id,report_id,decision,reviewer_actor_ref,reviewed_tick,
    reason,source_ref,source_event_id,idempotency_key
  ) VALUES (
    p_review_id,p_report_id,p_decision,p_reviewer_actor_ref,p_effective_tick,
    p_reason,p_source_ref,v_event_id,p_idempotency_key
  );
  RETURN QUERY SELECT p_review_id,p_report_id,p_decision,p_effective_tick,v_event_id;
END
$review_report$;

CREATE FUNCTION sw_police.field_activity_report_history(
  p_field_activity_id uuid,p_limit integer DEFAULT 20
) RETURNS TABLE(
  report_id uuid,report_version integer,supersedes_report_id uuid,narrative text,
  activity_end_tick bigint,submitted_tick bigint,author_actor_ref text,
  review_state text,reviewer_actor_ref text,reviewed_tick bigint,review_reason text
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $report_history$
  SELECT r.report_id,r.report_version,r.supersedes_report_id,r.narrative,
         r.activity_end_tick,r.submitted_tick,r.author_actor_ref,
         coalesce(rv.decision,'pending'),rv.reviewer_actor_ref,rv.reviewed_tick,rv.reason
  FROM sw_police.field_activity_report r
  LEFT JOIN sw_police.field_activity_report_review rv USING(report_id)
  WHERE r.field_activity_id=p_field_activity_id
  ORDER BY r.report_version DESC
  LIMIT greatest(1,least(coalesce(p_limit,20),100))
$report_history$;

REVOKE ALL ON TABLE sw_police.field_activity_report,
  sw_police.field_activity_report_review FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.submit_field_activity_report(
  uuid,uuid,integer,uuid,text,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.review_field_activity_report(
  uuid,uuid,text,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.field_activity_report_history(uuid,integer)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.submit_field_activity_report(
  uuid,uuid,integer,uuid,text,text,text,text,text,bigint
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.review_field_activity_report(
  uuid,uuid,text,text,text,text,text,bigint
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.field_activity_report_history(uuid,integer)
  TO sw_game_readonly,sw_game_command;

COMMIT;

     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 128
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'field report review requires a distinct authorised reviewer and decision provenance';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('BP10:FIELD_REPORT_REVIEW:'||p_report_id::text,10195));
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  IF p_effective_tick<>v_tick THEN
    RAISE EXCEPTION 'field report review must use the current committed simulation tick';
  END IF;
  SELECT * INTO v_existing FROM sw_police.field_activity_report_review
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.review_id<>p_review_id OR v_existing.report_id<>p_report_id
       OR v_existing.decision<>p_decision
       OR v_existing.reviewer_actor_ref<>p_reviewer_actor_ref
       OR v_existing.reason<>p_reason OR v_existing.source_ref<>p_source_ref
       OR v_existing.reviewed_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'field report review idempotency key conflicts with the original payload';
    END IF;
    RETURN QUERY SELECT v_existing.review_id,v_existing.report_id,
      v_existing.decision,v_existing.reviewed_tick,v_existing.source_event_id;
    RETURN;
  END IF;
  SELECT * INTO STRICT v_report FROM sw_police.field_activity_report
  WHERE report_id=p_report_id FOR UPDATE;
  SELECT * INTO STRICT v_activity FROM sw_police.field_activity
  WHERE field_activity_id=v_report.field_activity_id;
  IF p_reviewer_actor_ref=v_report.author_actor_ref THEN
    RAISE EXCEPTION 'field report must be reviewed by an officer other than its author';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM sw_police.unit_deployment_member dm
    JOIN sw_police.unit_membership m USING(membership_id)
    JOIN sw_police.personnel_service_current p USING(personnel_id)
    WHERE dm.deployment_id=v_activity.deployment_id
      AND dm.assigned_tick<=p_effective_tick
      AND (dm.released_tick IS NULL OR dm.released_tick>p_effective_tick)
      AND m.effective_from_tick<=p_effective_tick
      AND (m.actual_end_tick IS NULL OR m.actual_end_tick>p_effective_tick)
      AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
      AND p.service_state IN ('active','probationary')
      AND p.person_id=substring(p_reviewer_actor_ref from 16)::integer
  ) THEN
    RAISE EXCEPTION 'field report reviewer must be an active member of the originating deployment';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.field_activity_report_review WHERE report_id=p_report_id) THEN
    RAISE EXCEPTION 'field report already has a final review; amendments require a new report version';
  END IF;
  v_event_code:=CASE p_decision
    WHEN 'accepted' THEN 'FIELD_ACTIVITY_REPORT_ACCEPTED'
    ELSE 'FIELD_ACTIVITY_REPORT_RETURNED' END;
  v_event_id:=sw_runtime.submit_event_work(
    v_event_code,'police','bp10:field-activity:report-review',1,1,
    p_effective_tick,0,p_idempotency_key,p_reviewer_actor_ref,'bp10',
    p_source_ref,NULL,p_report_id,'police_operational',5
  );
  INSERT INTO sw_police.field_activity_report_review(
    review_id,report_id,decision,reviewer_actor_ref,reviewed_tick,
    reason,source_ref,source_event_id,idempotency_key
  ) VALUES (
    p_review_id,p_report_id,p_decision,p_reviewer_actor_ref,p_effective_tick,
    p_reason,p_source_ref,v_event_id,p_idempotency_key
  );
  RETURN QUERY SELECT p_review_id,p_report_id,p_decision,p_effective_tick,v_event_id;
END
$review_report$;

CREATE FUNCTION sw_police.field_activity_report_history(
  p_field_activity_id uuid,p_limit integer DEFAULT 20
) RETURNS TABLE(
  report_id uuid,report_version integer,supersedes_report_id uuid,narrative text,
  activity_end_tick bigint,submitted_tick bigint,author_actor_ref text,
  review_state text,reviewer_actor_ref text,reviewed_tick bigint,review_reason text
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $report_history$
  SELECT r.report_id,r.report_version,r.supersedes_report_id,r.narrative,
         r.activity_end_tick,r.submitted_tick,r.author_actor_ref,
         coalesce(rv.decision,'pending'),rv.reviewer_actor_ref,rv.reviewed_tick,rv.reason
  FROM sw_police.field_activity_report r
  LEFT JOIN sw_police.field_activity_report_review rv USING(report_id)
  WHERE r.field_activity_id=p_field_activity_id
  ORDER BY r.report_version DESC
  LIMIT greatest(1,least(coalesce(p_limit,20),100))
$report_history$;

REVOKE ALL ON TABLE sw_police.field_activity_report,
  sw_police.field_activity_report_review FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.submit_field_activity_report(
  uuid,uuid,integer,uuid,text,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.review_field_activity_report(
  uuid,uuid,text,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.field_activity_report_history(uuid,integer)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.submit_field_activity_report(
  uuid,uuid,integer,uuid,text,text,text,text,text,bigint
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.review_field_activity_report(
  uuid,uuid,text,text,text,text,text,bigint
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.field_activity_report_history(uuid,integer)
  TO sw_game_readonly,sw_game_command;

COMMIT;

     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 128
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'field report requires a completed activity, accountable officer, narrative and provenance';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('BP10:FIELD_REPORT:'||p_field_activity_id::text,10194));
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  IF p_effective_tick<>v_tick THEN
    RAISE EXCEPTION 'field report submission must use the current committed simulation tick';
  END IF;

  SELECT * INTO v_existing FROM sw_police.field_activity_report
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.report_id<>p_report_id
       OR v_existing.field_activity_id<>p_field_activity_id
       OR v_existing.report_version<>p_report_version
       OR v_existing.supersedes_report_id IS DISTINCT FROM p_supersedes_report_id
       OR v_existing.narrative<>p_narrative
       OR v_existing.author_actor_ref<>p_actor_ref
       OR v_existing.reason<>p_reason
       OR v_existing.source_ref<>p_source_ref
       OR v_existing.submitted_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'field report idempotency key conflicts with the original payload';
    END IF;
    RETURN QUERY SELECT v_existing.report_id,v_existing.report_version,
      v_existing.activity_end_tick,v_existing.submitted_tick,v_existing.source_event_id;
    RETURN;
  END IF;

  SELECT * INTO STRICT v_activity FROM sw_police.field_activity
  WHERE field_activity_id=p_field_activity_id FOR UPDATE;
  IF v_activity.status NOT IN ('completed','cancelled','handed_over','unable')
     OR v_activity.completed_tick IS NULL THEN
    RAISE EXCEPTION 'field report can only be submitted after a terminal activity outcome';
  END IF;
  IF v_activity.actor_ref<>p_actor_ref THEN
    RAISE EXCEPTION 'field report author must be the accountable officer recorded on the activity';
  END IF;
  SELECT * INTO v_latest FROM sw_police.field_activity_report
  WHERE field_activity_id=p_field_activity_id
  ORDER BY report_version DESC LIMIT 1;
  IF NOT FOUND THEN
    IF p_report_version<>1 OR p_supersedes_report_id IS NOT NULL THEN
      RAISE EXCEPTION 'first field report must be version 1 without a superseded report';
    END IF;
  ELSE
    IF p_report_version<>v_latest.report_version+1
       OR p_supersedes_report_id IS DISTINCT FROM v_latest.report_id
       OR NOT EXISTS (
         SELECT 1 FROM sw_police.field_activity_report_review r
         WHERE r.report_id=v_latest.report_id AND r.decision='returned'
       ) THEN
      RAISE EXCEPTION 'a new report version must supersede the latest returned report';
    END IF;
  END IF;

  v_event_id:=sw_runtime.submit_event_work(
    'FIELD_ACTIVITY_REPORT_SUBMITTED','police','bp10:field-activity:report',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
    p_source_ref,NULL,p_field_activity_id,'police_operational',5
  );
  INSERT INTO sw_police.field_activity_report(
    report_id,field_activity_id,report_version,supersedes_report_id,narrative,
    activity_end_tick,submitted_tick,author_actor_ref,authority_ref,reason,
    source_ref,source_event_id,idempotency_key
  ) VALUES (
    p_report_id,p_field_activity_id,p_report_version,p_supersedes_report_id,p_narrative,
    v_activity.completed_tick,p_effective_tick,p_actor_ref,v_activity.authority_ref,
    p_reason,p_source_ref,v_event_id,p_idempotency_key
  );
  RETURN QUERY SELECT p_report_id,p_report_version,v_activity.completed_tick,p_effective_tick,v_event_id;
END
$submit_report$;

CREATE FUNCTION sw_police.review_field_activity_report(
  p_review_id uuid,p_report_id uuid,p_decision text,p_reviewer_actor_ref text,
  p_reason text,p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(review_id uuid,report_id uuid,decision text,reviewed_tick bigint,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $review_report$
DECLARE
  v_report sw_police.field_activity_report%ROWTYPE;
  v_activity sw_police.field_activity%ROWTYPE;
  v_existing sw_police.field_activity_report_review%ROWTYPE;
  v_tick bigint;
  v_event_id bigint;
  v_event_code text;
BEGIN
  IF p_review_id IS NULL OR p_report_id IS NULL
     OR p_decision NOT IN ('accepted','returned')
     OR p_reviewer_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 128
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'field report review requires a distinct authorised reviewer and decision provenance';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('BP10:FIELD_REPORT_REVIEW:'||p_report_id::text,10195));
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  IF p_effective_tick<>v_tick THEN
    RAISE EXCEPTION 'field report review must use the current committed simulation tick';
  END IF;
  SELECT * INTO v_existing FROM sw_police.field_activity_report_review
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.review_id<>p_review_id OR v_existing.report_id<>p_report_id
       OR v_existing.decision<>p_decision
       OR v_existing.reviewer_actor_ref<>p_reviewer_actor_ref
       OR v_existing.reason<>p_reason OR v_existing.source_ref<>p_source_ref
       OR v_existing.reviewed_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'field report review idempotency key conflicts with the original payload';
    END IF;
    RETURN QUERY SELECT v_existing.review_id,v_existing.report_id,
      v_existing.decision,v_existing.reviewed_tick,v_existing.source_event_id;
    RETURN;
  END IF;
  SELECT * INTO STRICT v_report FROM sw_police.field_activity_report
  WHERE report_id=p_report_id FOR UPDATE;
  SELECT * INTO STRICT v_activity FROM sw_police.field_activity
  WHERE field_activity_id=v_report.field_activity_id;
  IF p_reviewer_actor_ref=v_report.author_actor_ref THEN
    RAISE EXCEPTION 'field report must be reviewed by an officer other than its author';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM sw_police.unit_deployment_member dm
    JOIN sw_police.unit_membership m USING(membership_id)
    JOIN sw_police.personnel_service_current p USING(personnel_id)
    WHERE dm.deployment_id=v_activity.deployment_id
      AND dm.assigned_tick<=p_effective_tick
      AND (dm.released_tick IS NULL OR dm.released_tick>p_effective_tick)
      AND m.effective_from_tick<=p_effective_tick
      AND (m.actual_end_tick IS NULL OR m.actual_end_tick>p_effective_tick)
      AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
      AND p.service_state IN ('active','probationary')
      AND p.person_id=substring(p_reviewer_actor_ref from 16)::integer
  ) THEN
    RAISE EXCEPTION 'field report reviewer must be an active member of the originating deployment';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.field_activity_report_review WHERE report_id=p_report_id) THEN
    RAISE EXCEPTION 'field report already has a final review; amendments require a new report version';
  END IF;
  v_event_code:=CASE p_decision
    WHEN 'accepted' THEN 'FIELD_ACTIVITY_REPORT_ACCEPTED'
    ELSE 'FIELD_ACTIVITY_REPORT_RETURNED' END;
  v_event_id:=sw_runtime.submit_event_work(
    v_event_code,'police','bp10:field-activity:report-review',1,1,
    p_effective_tick,0,p_idempotency_key,p_reviewer_actor_ref,'bp10',
    p_source_ref,NULL,p_report_id,'police_operational',5
  );
  INSERT INTO sw_police.field_activity_report_review(
    review_id,report_id,decision,reviewer_actor_ref,reviewed_tick,
    reason,source_ref,source_event_id,idempotency_key
  ) VALUES (
    p_review_id,p_report_id,p_decision,p_reviewer_actor_ref,p_effective_tick,
    p_reason,p_source_ref,v_event_id,p_idempotency_key
  );
  RETURN QUERY SELECT p_review_id,p_report_id,p_decision,p_effective_tick,v_event_id;
END
$review_report$;

CREATE FUNCTION sw_police.field_activity_report_history(
  p_field_activity_id uuid,p_limit integer DEFAULT 20
) RETURNS TABLE(
  report_id uuid,report_version integer,supersedes_report_id uuid,narrative text,
  activity_end_tick bigint,submitted_tick bigint,author_actor_ref text,
  review_state text,reviewer_actor_ref text,reviewed_tick bigint,review_reason text
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $report_history$
  SELECT r.report_id,r.report_version,r.supersedes_report_id,r.narrative,
         r.activity_end_tick,r.submitted_tick,r.author_actor_ref,
         coalesce(rv.decision,'pending'),rv.reviewer_actor_ref,rv.reviewed_tick,rv.reason
  FROM sw_police.field_activity_report r
  LEFT JOIN sw_police.field_activity_report_review rv USING(report_id)
  WHERE r.field_activity_id=p_field_activity_id
  ORDER BY r.report_version DESC
  LIMIT greatest(1,least(coalesce(p_limit,20),100))
$report_history$;

REVOKE ALL ON TABLE sw_police.field_activity_report,
  sw_police.field_activity_report_review FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.submit_field_activity_report(
  uuid,uuid,integer,uuid,text,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.review_field_activity_report(
  uuid,uuid,text,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.field_activity_report_history(uuid,integer)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.submit_field_activity_report(
  uuid,uuid,integer,uuid,text,text,text,text,text,bigint
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.review_field_activity_report(
  uuid,uuid,text,text,text,text,text,bigint
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.field_activity_report_history(uuid,integer)
  TO sw_game_readonly,sw_game_command;

COMMIT;
