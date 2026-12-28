-- BP30 delegates two narrowly-scoped BP26 custody decisions to the existing
-- Simulation Director actor. The player/world creator is the grantor.
-- Wildcard scope is permitted only for custody:<id> references and these
-- exact decision classes; no release, transfer or general governance power.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_governance.authority_grant') IS NULL
     OR to_regclass('sw_governance.governance_decision') IS NULL
     OR to_regclass('sw_governance.authority_grant_event') IS NULL
     OR to_regprocedure('sw_governance.decision_authorises(text,text,text,text,text,bigint)') IS NULL
     OR to_regrole('sw_governance_owner') IS NULL
     OR to_regrole('sw_game_command') IS NULL
     OR to_regrole('sw_game_readonly') IS NULL
     OR to_regrole('sw_runtime_owner') IS NULL
     OR to_regrole('sw_police_career_owner') IS NULL
     OR to_regrole('sw_training_owner') IS NULL
     OR to_regrole('sw_police_owner') IS NULL THEN
    RAISE EXCEPTION 'BP30 0008 prerequisites are missing';
  END IF;
END
$preflight$;

CREATE OR REPLACE FUNCTION sw_governance.decision_authorises(
  p_decision_id text,
  p_actor_ref text,
  p_action text,
  p_scope_kind text,
  p_scope_ref text,
  p_tick bigint
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog,sw_governance
AS $bp30$
  SELECT COALESCE((
    SELECT d.decision_status IN ('approved','approved_with_conditions')
       AND d.approver_ref=p_actor_ref
       AND d.decision_class=p_action
       AND d.scope_kind=p_scope_kind
       AND (
         d.scope_ref=p_scope_ref
         OR (p_scope_kind='custody' AND p_scope_ref LIKE 'custody:%' AND d.scope_ref='*')
       )
       AND d.effective_tick<=p_tick
       AND (d.expires_tick IS NULL OR p_tick<d.expires_tick)
       AND g.recipient_ref=d.approver_ref
       AND g.permitted_action=p_action
       AND g.scope_kind=p_scope_kind
       AND (
         g.scope_ref=p_scope_ref
         OR (p_scope_kind='custody' AND p_scope_ref LIKE 'custody:%' AND g.scope_ref='*')
       )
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
    FROM sw_governance.governance_decision d
    JOIN sw_governance.authority_grant g USING(authority_grant_id)
    WHERE d.decision_id=p_decision_id
      AND p_actor_ref IS NOT NULL AND length(trim(p_actor_ref))>0
      AND p_action IS NOT NULL AND length(trim(p_action))>0
      AND p_scope_kind IS NOT NULL AND length(trim(p_scope_kind))>0
      AND p_scope_ref IS NOT NULL AND length(trim(p_scope_ref))>0
      AND p_tick>=0
  ),false)
$bp30$;

ALTER FUNCTION sw_governance.decision_authorises(text,text,text,text,text,bigint)
  OWNER TO sw_governance_owner;
REVOKE ALL ON FUNCTION sw_governance.decision_authorises(text,text,text,text,text,bigint)
  FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_governance.decision_authorises(text,text,text,text,text,bigint)
  TO sw_game_command,sw_runtime_owner,sw_police_career_owner,sw_training_owner,sw_police_owner;

-- Opening-world delegation: the player/world creator grants the existing
-- Simulation Director authority to approve detention and booking correction
-- only. Runtime BP26 validators still enforce completed-arrest linkage,
-- same-person BP03 identity, existing booking snapshot, review and expiry.
INSERT INTO sw_governance.authority_grant(
  authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
  scope_kind,scope_ref,effective_from_tick,effective_to_tick,
  subdelegation_allowed,source_decision_ref,source_ref
) VALUES
(
  'BP30-GRANT-BP26-CUSTODY-DETENTION-V1',
  'player:world-creator','npc-director:main',
  'BP26_CUSTODY_DETENTION','custody_detention',
  'custody','*',0,NULL,false,
  'BP30-DECISION-BP26-CUSTODY-DETENTION-V1',
  'BP26:PLAYER-APPROVED:OPENING-CUSTODY-AUTHORITY'
),
(
  'BP30-GRANT-BP26-BOOKING-CORRECTION-V1',
  'player:world-creator','npc-director:main',
  'BP26_BOOKING_IDENTITY_CORRECTION','custody_booking_identity_correction',
  'custody','*',0,NULL,false,
  'BP30-DECISION-BP26-BOOKING-CORRECTION-V1',
  'BP26:PLAYER-APPROVED:OPENING-CUSTODY-AUTHORITY'
)
ON CONFLICT(authority_grant_id) DO NOTHING;

INSERT INTO sw_governance.governance_decision(
  decision_id,decision_class,decision_status,proposer_ref,approver_ref,
  authority_grant_id,scope_kind,scope_ref,effective_tick,expires_tick,
  rationale,conditions,source_ref,idempotency_key
) VALUES
(
  'BP30-DECISION-BP26-CUSTODY-DETENTION-V1',
  'custody_detention','approved',
  'player:world-creator','npc-director:main',
  'BP30-GRANT-BP26-CUSTODY-DETENTION-V1',
  'custody','*',0,NULL,
  'Player-authorized opening-world delegation: the Simulation Director may approve BP26 detention authority only for a custody:<id> episode linked to a completed BP25 arrest. This does not authorize release, transfer or subdelegation.',
  '{"scope_prefix":"custody:","requires_completed_bp25_arrest":true,"requires_bp26_authority_snapshot":true,"no_subdelegation":true}'::jsonb,
  'BP26:PLAYER-APPROVED:OPENING-CUSTODY-AUTHORITY',
  'bp26-opening-custody-detention-authority-v1'
),
(
  'BP30-DECISION-BP26-BOOKING-CORRECTION-V1',
  'custody_booking_identity_correction','approved',
  'player:world-creator','npc-director:main',
  'BP30-GRANT-BP26-BOOKING-CORRECTION-V1',
  'custody','*',0,NULL,
  'Player-authorized opening-world delegation: the Simulation Director may approve BP26 booking-belief corrections only when the canonical BP03 person is unchanged and the original booking snapshot exists. This does not authorize identity substitution, release or transfer.',
  '{"scope_prefix":"custody:","same_canonical_bp03_person":true,"requires_existing_booking_snapshot":true,"no_subdelegation":true}'::jsonb,
  'BP26:PLAYER-APPROVED:OPENING-CUSTODY-AUTHORITY',
  'bp26-opening-booking-correction-authority-v1'
)
ON CONFLICT(decision_id) DO NOTHING;

DO $verify$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_governance.authority_grant
    WHERE authority_grant_id='BP30-GRANT-BP26-CUSTODY-DETENTION-V1'
      AND grantor_ref='player:world-creator'
      AND recipient_ref='npc-director:main'
      AND permitted_action='custody_detention'
      AND scope_kind='custody' AND scope_ref='*'
      AND effective_from_tick=0 AND effective_to_tick IS NULL
      AND subdelegation_allowed=false
      AND source_decision_ref='BP30-DECISION-BP26-CUSTODY-DETENTION-V1'
      AND source_ref='BP26:PLAYER-APPROVED:OPENING-CUSTODY-AUTHORITY'
  ) OR NOT EXISTS (
    SELECT 1 FROM sw_governance.authority_grant
    WHERE authority_grant_id='BP30-GRANT-BP26-BOOKING-CORRECTION-V1'
      AND grantor_ref='player:world-creator'
      AND recipient_ref='npc-director:main'
      AND permitted_action='custody_booking_identity_correction'
      AND scope_kind='custody' AND scope_ref='*'
      AND effective_from_tick=0 AND effective_to_tick IS NULL
      AND subdelegation_allowed=false
      AND source_decision_ref='BP30-DECISION-BP26-BOOKING-CORRECTION-V1'
      AND source_ref='BP26:PLAYER-APPROVED:OPENING-CUSTODY-AUTHORITY'
  ) THEN
    RAISE EXCEPTION 'BP30 0008 custody authority grants do not match the approved policy';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_governance.governance_decision
    WHERE decision_id='BP30-DECISION-BP26-CUSTODY-DETENTION-V1'
      AND decision_class='custody_detention' AND decision_status='approved'
      AND approver_ref='npc-director:main'
      AND authority_grant_id='BP30-GRANT-BP26-CUSTODY-DETENTION-V1'
      AND scope_kind='custody' AND scope_ref='*'
      AND effective_tick=0 AND expires_tick IS NULL
      AND idempotency_key='bp26-opening-custody-detention-authority-v1'
  ) OR NOT EXISTS (
    SELECT 1 FROM sw_governance.governance_decision
    WHERE decision_id='BP30-DECISION-BP26-BOOKING-CORRECTION-V1'
      AND decision_class='custody_booking_identity_correction'
      AND decision_status='approved' AND approver_ref='npc-director:main'
      AND authority_grant_id='BP30-GRANT-BP26-BOOKING-CORRECTION-V1'
      AND scope_kind='custody' AND scope_ref='*'
      AND effective_tick=0 AND expires_tick IS NULL
      AND idempotency_key='bp26-opening-booking-correction-authority-v1'
  ) THEN
    RAISE EXCEPTION 'BP30 0008 custody governance decisions do not match the approved policy';
  END IF;

  IF has_table_privilege('sw_game_command','sw_governance.authority_grant','SELECT')
     OR has_table_privilege('sw_game_command','sw_governance.governance_decision','SELECT')
     OR has_table_privilege('sw_game_command','sw_governance.authority_grant','INSERT')
     OR has_table_privilege('sw_game_command','sw_governance.governance_decision','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_governance.authority_grant','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_governance.governance_decision','SELECT') THEN
    RAISE EXCEPTION 'BP30 0008 must not grant direct governance-table access';
  END IF;

  IF sw_governance.decision_authorises(
    'BP30-DECISION-BP26-CUSTODY-DETENTION-V1',
    'npc-director:main','custody_detention','custody','custody:BP26-SCOPE-CHECK',0
  ) IS NOT TRUE OR sw_governance.decision_authorises(
    'BP30-DECISION-BP26-BOOKING-CORRECTION-V1',
    'npc-director:main','custody_booking_identity_correction','custody','custody:BP26-SCOPE-CHECK',0
  ) IS NOT TRUE THEN
    RAISE EXCEPTION 'BP30 0008 custody wildcard decision verification failed';
  END IF;
END
$verify$;

COMMIT;
