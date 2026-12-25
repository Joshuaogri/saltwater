-- BP09 external-loan escalation history. Loan return and asset exception outcomes remain separate controlled transitions.
DO $preflight$
BEGIN
 IF to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
  OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL
  OR to_regclass('sw_police.resource_asset_external_loan') IS NULL THEN
  RAISE EXCEPTION 'BP09 loan escalation requires the external-loan foundation';
 END IF;
END
$preflight$;

CREATE TABLE sw_police.resource_asset_external_loan_escalation (
 escalation_id text PRIMARY KEY,
 loan_id text NOT NULL REFERENCES sw_police.resource_asset_external_loan(loan_id) ON DELETE RESTRICT,
 escalation_level text NOT NULL CHECK(escalation_level IN ('reminder','overdue_notice','final_notice','recovery_referral')),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 reason text NOT NULL,
 evidence_ref text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
 created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
 UNIQUE(loan_id,escalation_level)
);
CREATE INDEX resource_asset_external_loan_escalation_idx
 ON sw_police.resource_asset_external_loan_escalation(loan_id,effective_tick,escalation_id);

CREATE FUNCTION sw_police.reject_resource_external_loan_escalation_mutation()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
 RAISE EXCEPTION 'BP09 external-loan escalation history is append-only';
END
$guard$;
CREATE TRIGGER resource_external_loan_escalation_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_external_loan_escalation
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_external_loan_escalation_mutation();
CREATE TRIGGER resource_external_loan_escalation_no_truncate
BEFORE TRUNCATE ON sw_police.resource_asset_external_loan_escalation
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_ASSET_EXTERNAL_LOAN_ESCALATED','External police resource loan escalation recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_escalate_external_loan(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_escalation_id text,p_loan_id text,p_escalation_level text,p_reason text,
 p_evidence_ref text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $escalate_external_loan$
DECLARE actor text; loan sw_police.resource_asset_external_loan%ROWTYPE;
 event_id bigint; attrs jsonb; current_level text; current_order integer; next_order integer;
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','resource_asset_external_loan',p_loan_id,p_expected_tick);
 IF p_escalation_level NOT IN ('reminder','overdue_notice','final_notice','recovery_referral')
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000
  OR p_evidence_ref IS NULL THEN
  RAISE EXCEPTION 'BP09 loan escalation requires a valid level, reason and evidence';
 END IF;
 SELECT * INTO STRICT loan FROM sw_police.resource_asset_external_loan WHERE loan_id=p_loan_id FOR UPDATE;
 attrs:=jsonb_build_object('operation','external_loan_escalation','escalation_id',p_escalation_id,
  'loan_id',p_loan_id,'escalation_level',p_escalation_level,'due_tick',loan.due_tick,
  'decision_id',p_decision_id,'reason',p_reason,'evidence_ref',p_evidence_ref);
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
   AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
   AND e.attributes->>'escalation_id'=p_escalation_id AND e.attributes->>'loan_id'=p_loan_id
   AND e.attributes->>'escalation_level'=p_escalation_level AND e.attributes->>'actor_ref'=actor
   AND e.attributes->>'decision_id'=p_decision_id AND e.attributes->>'reason'=p_reason;
  IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 external-loan escalation idempotency conflict'; END IF;
  RETURN event_id;
 END IF;
 IF loan.loan_state<>'open' THEN RAISE EXCEPTION 'closed external loans cannot be escalated'; END IF;
 IF p_escalation_level IN ('overdue_notice','final_notice','recovery_referral')
  AND p_expected_tick<loan.due_tick THEN
  RAISE EXCEPTION 'overdue escalation cannot occur before the contractual due tick';
 END IF;
 current_order:=COALESCE((SELECT max(CASE escalation_level WHEN 'reminder' THEN 1
  WHEN 'overdue_notice' THEN 2 WHEN 'final_notice' THEN 3 ELSE 4 END)
  FROM sw_police.resource_asset_external_loan_escalation WHERE loan_id=p_loan_id),0);
 next_order:=CASE p_escalation_level WHEN 'reminder' THEN 1 WHEN 'overdue_notice' THEN 2
  WHEN 'final_notice' THEN 3 ELSE 4 END;
 IF next_order<>current_order+1 THEN
  RAISE EXCEPTION 'BP09 loan escalation must progress one level at a time without skipping or repeating';
 END IF;
 event_id:=sw_police.bp09_emit_event('RESOURCE_ASSET_EXTERNAL_LOAN_ESCALATED',p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
 INSERT INTO sw_police.resource_asset_external_loan_escalation(
  escalation_id,loan_id,escalation_level,effective_tick,actor_ref,decision_id,
  reason,evidence_ref,source_ref,source_event_id
 ) VALUES(p_escalation_id,p_loan_id,p_escalation_level,p_expected_tick,actor,p_decision_id,
  p_reason,p_evidence_ref,p_source_ref,event_id);
 RETURN event_id;
END
$escalate_external_loan$;

CREATE VIEW sw_police.resource_asset_external_loan_escalation_status AS
SELECT l.loan_id,l.asset_id,l.loan_state,l.due_tick,
 (l.loan_state='open' AND l.due_tick<=s.world_tick) AS overdue,
 e.escalation_level AS latest_escalation_level,e.effective_tick AS latest_escalation_tick
FROM sw_police.resource_asset_external_loan l
CROSS JOIN sw_runtime.state s
LEFT JOIN LATERAL (
 SELECT e0.* FROM sw_police.resource_asset_external_loan_escalation e0
 WHERE e0.loan_id=l.loan_id ORDER BY e0.effective_tick DESC,e0.escalation_id DESC LIMIT 1
) e ON true
WHERE s.singleton=1;

ALTER TABLE sw_police.resource_asset_external_loan_escalation OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.reject_resource_external_loan_escalation_mutation() OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_escalate_external_loan(uuid,uuid,text,bigint,text,text,text,text,text,text,text) OWNER TO sw_police_owner;
REVOKE ALL ON sw_police.resource_asset_external_loan_escalation,
 sw_police.resource_asset_external_loan_escalation_status
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.resource_asset_external_loan_escalation,
 sw_police.resource_asset_external_loan_escalation_status TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.reject_resource_external_loan_escalation_mutation(),
 sw_police.bp09_escalate_external_loan(uuid,uuid,text,bigint,text,text,text,text,text,text,text)
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_escalate_external_loan(uuid,uuid,text,bigint,text,text,text,text,text,text,text)
 TO sw_game_command;
