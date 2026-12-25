-- Record the user-approved BP37-04 Gregorian UTC calendar authority for
-- one-time BP08 opening initialisation at stopped tick zero.
-- This is a narrowly scoped BP30 grant/decision pair; no general temporal
-- configuration authority is created.
BEGIN;
INSERT INTO sw_governance.authority_grant(
  authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
  scope_kind,scope_ref,effective_from_tick,effective_to_tick,
  subdelegation_allowed,source_decision_ref,source_ref
) VALUES
(
  'BP30:OPENING:GRANT:REGISTER_TEMPORAL_CONFIGURATION:SALTWATER-GREGORIAN-V1',
  'player:world-creator','domain:opening-establishment',
  'OPENING_TEMPORAL_CONFIGURATION_REGISTRATION',
  'register_temporal_configuration','temporal_configuration',
  'saltwater-gregorian:1',0,NULL,false,
  'BP37-04-USER-APPROVED-2026-12-04',
  'docs/implementation/design-decisions/BP37-04-gregorian-calendar-and-utc.md'
),
(
  'BP30:OPENING:GRANT:ACTIVATE_TEMPORAL_CONFIGURATION:SALTWATER-GREGORIAN-V1',
  'player:world-creator','domain:opening-establishment',
  'OPENING_TEMPORAL_CONFIGURATION_ACTIVATION',
  'activate_temporal_configuration','temporal_configuration',
  'saltwater-gregorian:1',0,NULL,false,
  'BP37-04-USER-APPROVED-2026-12-04',
  'docs/implementation/design-decisions/BP37-04-gregorian-calendar-and-utc.md'
)
ON CONFLICT(authority_grant_id) DO NOTHING;

INSERT INTO sw_governance.governance_decision(
  decision_id,decision_class,decision_status,proposer_ref,approver_ref,
  authority_grant_id,scope_kind,scope_ref,effective_tick,expires_tick,
  rationale,conditions,source_ref,idempotency_key
) VALUES
(
  'BP30:OPENING:DECISION:REGISTER_TEMPORAL_CONFIGURATION:SALTWATER-GREGORIAN-V1',
  'register_temporal_configuration','approved',
  'player:world-creator','domain:opening-establishment',
  'BP30:OPENING:GRANT:REGISTER_TEMPORAL_CONFIGURATION:SALTWATER-GREGORIAN-V1',
  'temporal_configuration','saltwater-gregorian:1',0,NULL,
  'Player-approved BP37-04 Gregorian UTC calendar registration for BP08 opening initialisation. The configuration is fixed to the approved 2026-01-01 tick-zero epoch, 1,440 ticks per day and UTC+0.',
  jsonb_build_object('opening_only',true,'world_tick',0,'calendar','proleptic_gregorian','epoch','2026-01-01T00:00:00Z','ticks_per_day',1440,'timezone','UTC+0','no_dst',true),
  'docs/implementation/design-decisions/BP37-04-gregorian-calendar-and-utc.md',
  'BP30:IDEM:REGISTER:SALTWATER-GREGORIAN-V1'
),
(
  'BP30:OPENING:DECISION:ACTIVATE_TEMPORAL_CONFIGURATION:SALTWATER-GREGORIAN-V1',
  'activate_temporal_configuration','approved',
  'player:world-creator','domain:opening-establishment',
  'BP30:OPENING:GRANT:ACTIVATE_TEMPORAL_CONFIGURATION:SALTWATER-GREGORIAN-V1',
  'temporal_configuration','saltwater-gregorian:1',0,NULL,
  'Player-approved BP37-04 Gregorian UTC calendar activation for BP08 opening initialisation. Activation is permitted only while stopped, player-absent, bootstrap-closed and at tick zero.',
  jsonb_build_object('opening_only',true,'world_tick',0,'runtime_state','stopped','player_present',false,'bootstrap_open',false),
  'docs/implementation/design-decisions/BP37-04-gregorian-calendar-and-utc.md',
  'BP30:IDEM:ACTIVATE:SALTWATER-GREGORIAN-V1'
)
ON CONFLICT(decision_id) DO NOTHING;

DO $verify$
BEGIN
  IF NOT sw_governance.decision_authorises(
    'BP30:OPENING:DECISION:REGISTER_TEMPORAL_CONFIGURATION:SALTWATER-GREGORIAN-V1',
    'domain:opening-establishment','register_temporal_configuration',
    'temporal_configuration','saltwater-gregorian:1',0
  ) OR NOT sw_governance.decision_authorises(
    'BP30:OPENING:DECISION:ACTIVATE_TEMPORAL_CONFIGURATION:SALTWATER-GREGORIAN-V1',
    'domain:opening-establishment','activate_temporal_configuration',
    'temporal_configuration','saltwater-gregorian:1',0
  ) THEN
    RAISE EXCEPTION 'BP37-04 opening calendar BP30 authority did not verify';
  END IF;
END
$verify$;
COMMIT;
