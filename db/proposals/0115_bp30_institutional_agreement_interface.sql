-- BP30 minimum inter-institution agreement interface for AC-E05.
-- Additive proposal only; disposable acceptance uses fictional test fixtures.
BEGIN;

CREATE TABLE sw_governance.institutional_agreement (
  agreement_id text PRIMARY KEY,
  purpose text NOT NULL CHECK(length(trim(purpose))>0),
  permitted_services text[] NOT NULL CHECK(cardinality(permitted_services)>0),
  exclusions text[] NOT NULL CHECK(cardinality(exclusions)>0),
  responsibilities jsonb NOT NULL CHECK(jsonb_typeof(responsibilities)='object'),
  contact_route text NOT NULL CHECK(length(trim(contact_route))>0),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  review_tick bigint,
  idempotency_key text NOT NULL UNIQUE,
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick),
  CHECK(review_tick IS NULL OR review_tick>=effective_from_tick),
  CHECK(length(trim(agreement_id))>0 AND length(trim(idempotency_key))>=8
    AND length(trim(source_ref))>0)
);

CREATE TABLE sw_governance.institutional_agreement_party (
  agreement_id text NOT NULL REFERENCES sw_governance.institutional_agreement(agreement_id),
  organisation_id text NOT NULL REFERENCES sw_property.organisation(organisation_id),
  signatory_ref text NOT NULL,
  authority_grant_id text NOT NULL REFERENCES sw_governance.authority_grant(authority_grant_id),
  responsibility text NOT NULL CHECK(length(trim(responsibility))>0),
  PRIMARY KEY(agreement_id,organisation_id),
  UNIQUE(agreement_id,authority_grant_id),
  CHECK(length(trim(signatory_ref))>0)
);

CREATE TABLE sw_governance.institutional_agreement_event (
  agreement_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  agreement_id text NOT NULL REFERENCES sw_governance.institutional_agreement(agreement_id),
  event_kind text NOT NULL CHECK(event_kind IN ('terminated')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(agreement_id,effective_tick),
  CHECK(length(trim(actor_ref))>0 AND length(trim(authority_ref))>0
    AND length(trim(reason))>0 AND length(trim(source_ref))>0)
);

CREATE FUNCTION sw_governance.institutional_agreement_grant_active(
  p_grant_id text, p_organisation_id text, p_signatory_ref text, p_tick bigint
)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_governance
AS $bp30$
  SELECT COALESCE((
    SELECT g.recipient_ref=p_signatory_ref
      AND g.permitted_action='interagency_agreement_sign'
      AND g.scope_kind='organisation'
      AND g.scope_ref=p_organisation_id
      AND g.effective_from_tick<=p_tick
      AND (g.effective_to_tick IS NULL OR p_tick<g.effective_to_tick)
      AND NOT EXISTS (
        SELECT 1 FROM sw_governance.authority_grant_event e
        WHERE e.authority_grant_id=g.authority_grant_id
          AND e.effective_tick<=p_tick
          AND e.event_kind IN ('suspended','revoked')
          AND NOT EXISTS (
            SELECT 1 FROM sw_governance.authority_grant_event r
            WHERE r.authority_grant_id=e.authority_grant_id
              AND r.effective_tick>e.effective_tick
              AND r.effective_tick<=p_tick
              AND r.event_kind='reactivated'
          )
      )
    FROM sw_governance.authority_grant g
    WHERE g.authority_grant_id=p_grant_id
  ),false)
$bp30$;

CREATE FUNCTION sw_governance.record_institutional_agreement(
  p_agreement_id text,
  p_purpose text,
  p_permitted_services text[],
  p_exclusions text[],
  p_responsibilities jsonb,
  p_contact_route text,
  p_effective_from_tick bigint,
  p_effective_to_tick bigint,
  p_review_tick bigint,
  p_parties jsonb,
  p_idempotency_key text,
  p_source_ref text
)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_governance,sw_property
AS $bp30$
DECLARE
  v_party jsonb;
  v_org text;
  v_signatory text;
  v_grant text;
  v_count integer := 0;
  v_existing sw_governance.institutional_agreement%ROWTYPE;
BEGIN
  IF p_agreement_id IS NULL OR length(trim(p_agreement_id))=0
     OR p_purpose IS NULL OR length(trim(p_purpose))=0
     OR COALESCE(cardinality(p_permitted_services),0)=0
     OR COALESCE(cardinality(p_exclusions),0)=0
     OR p_responsibilities IS NULL OR jsonb_typeof(p_responsibilities)<>'object'
     OR p_contact_route IS NULL OR length(trim(p_contact_route))=0
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR (p_effective_to_tick IS NOT NULL AND p_effective_to_tick<=p_effective_from_tick)
     OR (p_review_tick IS NOT NULL AND p_review_tick<p_effective_from_tick)
     OR p_parties IS NULL OR jsonb_typeof(p_parties)<>'array'
     OR jsonb_array_length(p_parties)<2
     OR p_idempotency_key IS NULL OR length(trim(p_idempotency_key))<8
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 THEN
    RAISE EXCEPTION 'invalid institutional agreement contract';
  END IF;

  FOR v_party IN SELECT value FROM jsonb_array_elements(p_parties)
  LOOP
    v_org := v_party->>'organisation_id';
    v_signatory := v_party->>'signatory_ref';
    v_grant := v_party->>'authority_grant_id';
    IF v_org IS NULL OR v_signatory IS NULL OR v_grant IS NULL
       OR v_party->>'responsibility' IS NULL
       OR length(trim(v_party->>'responsibility'))=0 THEN
      RAISE EXCEPTION 'agreement party is missing required fields';
    END IF;
    PERFORM 1 FROM sw_property.organisation WHERE organisation_id=v_org FOR KEY SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'agreement party is not a canonical BP04 organisation'; END IF;
    IF NOT sw_governance.institutional_agreement_grant_active(
      v_grant,v_org,v_signatory,p_effective_from_tick
    ) THEN
      RAISE EXCEPTION 'agreement party lacks active signing authority';
    END IF;
    v_count := v_count+1;
  END LOOP;
  IF v_count<>(SELECT count(DISTINCT value->>'organisation_id') FROM jsonb_array_elements(p_parties)) THEN
    RAISE EXCEPTION 'agreement contains duplicate institutional parties';
  END IF;

  INSERT INTO sw_governance.institutional_agreement(
    agreement_id,purpose,permitted_services,exclusions,responsibilities,contact_route,
    effective_from_tick,effective_to_tick,review_tick,idempotency_key,source_ref
  ) VALUES (
    p_agreement_id,p_purpose,p_permitted_services,p_exclusions,p_responsibilities,p_contact_route,
    p_effective_from_tick,p_effective_to_tick,p_review_tick,p_idempotency_key,p_source_ref
  ) ON CONFLICT(idempotency_key) DO NOTHING;

  IF NOT FOUND THEN
    SELECT * INTO v_existing FROM sw_governance.institutional_agreement
    WHERE idempotency_key=p_idempotency_key;
    IF v_existing.agreement_id IS DISTINCT FROM p_agreement_id
       OR v_existing.purpose IS DISTINCT FROM p_purpose
       OR v_existing.permitted_services IS DISTINCT FROM p_permitted_services
       OR v_existing.exclusions IS DISTINCT FROM p_exclusions
       OR v_existing.responsibilities IS DISTINCT FROM p_responsibilities
       OR v_existing.contact_route IS DISTINCT FROM p_contact_route
       OR v_existing.effective_from_tick IS DISTINCT FROM p_effective_from_tick
       OR v_existing.effective_to_tick IS DISTINCT FROM p_effective_to_tick
       OR v_existing.review_tick IS DISTINCT FROM p_review_tick THEN
      RAISE EXCEPTION 'idempotency key reused with different agreement payload';
    END IF;
    IF (SELECT count(*) FROM sw_governance.institutional_agreement_party
        WHERE agreement_id=v_existing.agreement_id)<>jsonb_array_length(p_parties)
       OR EXISTS (
         SELECT 1 FROM jsonb_array_elements(p_parties) x
         WHERE NOT EXISTS (
           SELECT 1 FROM sw_governance.institutional_agreement_party p
           WHERE p.agreement_id=v_existing.agreement_id
             AND p.organisation_id=x.value->>'organisation_id'
             AND p.signatory_ref=x.value->>'signatory_ref'
             AND p.authority_grant_id=x.value->>'authority_grant_id'
             AND p.responsibility=x.value->>'responsibility'
         )
       ) THEN
      RAISE EXCEPTION 'idempotent agreement replay has different parties';
    END IF;
    RETURN v_existing.agreement_id;
  END IF;

  FOR v_party IN SELECT value FROM jsonb_array_elements(p_parties)
  LOOP
    INSERT INTO sw_governance.institutional_agreement_party(
      agreement_id,organisation_id,signatory_ref,authority_grant_id,responsibility
    ) VALUES (
      p_agreement_id,v_party->>'organisation_id',v_party->>'signatory_ref',
      v_party->>'authority_grant_id',v_party->>'responsibility'
    );
  END LOOP;
  RETURN p_agreement_id;
END
$bp30$;

CREATE FUNCTION sw_governance.terminate_institutional_agreement(
  p_agreement_id text,p_effective_tick bigint,p_actor_ref text,
  p_authority_ref text,p_reason text,p_source_ref text
)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_governance
AS $bp30$
DECLARE v_last_tick bigint;
BEGIN
  SELECT max(effective_tick) INTO v_last_tick
  FROM sw_governance.institutional_agreement_event
  WHERE agreement_id=p_agreement_id;
  IF NOT EXISTS (SELECT 1 FROM sw_governance.institutional_agreement
                 WHERE agreement_id=p_agreement_id) THEN
    RAISE EXCEPTION 'unknown institutional agreement';
  END IF;
  IF p_effective_tick IS NULL OR p_effective_tick<0
     OR (v_last_tick IS NOT NULL AND p_effective_tick<=v_last_tick)
     OR p_actor_ref IS NULL OR length(trim(p_actor_ref))=0
     OR p_authority_ref IS NULL OR length(trim(p_authority_ref))=0
     OR p_reason IS NULL OR length(trim(p_reason))=0
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 THEN
    RAISE EXCEPTION 'invalid agreement termination event';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_governance.authority_grant g
    WHERE g.authority_grant_id=p_authority_ref
      AND g.recipient_ref=p_actor_ref
      AND g.permitted_action='interagency_agreement_terminate'
      AND g.scope_kind='agreement' AND g.scope_ref=p_agreement_id
      AND g.effective_from_tick<=p_effective_tick
      AND (g.effective_to_tick IS NULL OR p_effective_tick<g.effective_to_tick)
      AND NOT EXISTS (
        SELECT 1 FROM sw_governance.authority_grant_event e
        WHERE e.authority_grant_id=g.authority_grant_id
          AND e.effective_tick<=p_effective_tick
          AND e.event_kind IN ('suspended','revoked')
          AND NOT EXISTS (
            SELECT 1 FROM sw_governance.authority_grant_event r
            WHERE r.authority_grant_id=e.authority_grant_id
              AND r.effective_tick>e.effective_tick
              AND r.effective_tick<=p_effective_tick
              AND r.event_kind='reactivated'
          )
      )
  ) THEN
    RAISE EXCEPTION 'agreement termination lacks active authority';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_governance.institutional_agreement_event
            WHERE agreement_id=p_agreement_id AND event_kind='terminated') THEN
    RAISE EXCEPTION 'institutional agreement is already terminated';
  END IF;
  INSERT INTO sw_governance.institutional_agreement_event(
    agreement_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES(p_agreement_id,'terminated',p_effective_tick,p_actor_ref,p_authority_ref,p_reason,p_source_ref);
END
$bp30$;

CREATE FUNCTION sw_governance.reject_institutional_agreement_mutation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_governance
AS $bp30$
BEGIN
  RAISE EXCEPTION '% is append-only; record a new event',TG_TABLE_NAME;
END
$bp30$;

CREATE TRIGGER institutional_agreement_immutable
BEFORE UPDATE OR DELETE ON sw_governance.institutional_agreement
FOR EACH ROW EXECUTE FUNCTION sw_governance.reject_institutional_agreement_mutation();
CREATE TRIGGER institutional_agreement_party_immutable
BEFORE UPDATE OR DELETE ON sw_governance.institutional_agreement_party
FOR EACH ROW EXECUTE FUNCTION sw_governance.reject_institutional_agreement_mutation();
CREATE TRIGGER institutional_agreement_event_immutable
BEFORE UPDATE OR DELETE ON sw_governance.institutional_agreement_event
FOR EACH ROW EXECUTE FUNCTION sw_governance.reject_institutional_agreement_mutation();

REVOKE ALL ON sw_governance.institutional_agreement,
  sw_governance.institutional_agreement_party,
  sw_governance.institutional_agreement_event FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_governance.institutional_agreement_grant_active(text,text,text,bigint),
  sw_governance.record_institutional_agreement(text,text,text[],text[],jsonb,text,bigint,bigint,bigint,jsonb,text,text),
  sw_governance.terminate_institutional_agreement(text,bigint,text,text,text,text),
  sw_governance.reject_institutional_agreement_mutation()
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_governance.record_institutional_agreement(
  text,text,text[],text[],jsonb,text,bigint,bigint,bigint,jsonb,text,text
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_governance.terminate_institutional_agreement(
  text,bigint,text,text,text,text
) TO sw_game_command;

COMMIT;
