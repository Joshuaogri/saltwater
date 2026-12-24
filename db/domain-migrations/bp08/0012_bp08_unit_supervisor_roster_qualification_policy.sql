-- BP08 0012: treat the canonical Unit Supervisor post as rank-gated, not qualification-gated.
-- Rank fit and substantive appointment remain mandatory; operational capabilities are
-- separately controlled by unit readiness and deployment authority.

INSERT INTO sw_police.position_qualification_policy
(position_id,policy_status,effective_from_tick,authority_ref,source_ref,reason)
VALUES
  ('SWPS-POS-UNITSUP','not_required',0,
   'BP08:OPENING-UNIT-SUPERVISOR-QUALIFICATION-BASELINE',
   'BP08:QUAL-POLICY:SWORN:UNIT-SUPERVISOR',
   'A substantive Unit Supervisor appointment at the required Sergeant rank is the opening command suitability gate. No additional BP32 qualification is required for roster coverage; operational capability and deployment authority remain separately controlled.'),
  ('SWPS-POS-CUSTODY','not_required',0,
   'BP08:OPENING-MIXED-POST-QUALIFICATION-BASELINE',
   'BP08:QUAL-POLICY:SWORN:CUSTODY',
   'For sworn custody officers, rank fit and substantive appointment are the opening suitability gates. Civilian custody appointments remain subject to their separate approved civilian classification requirements.'),
  ('SWPS-POS-SAFEGUARD','not_required',0,
   'BP08:OPENING-MIXED-POST-QUALIFICATION-BASELINE',
   'BP08:QUAL-POLICY:SWORN:SAFEGUARD',
   'For sworn safeguarding officers, rank fit and substantive appointment are the opening suitability gates. Civilian safeguarding appointments remain subject to their separate approved civilian classification requirements.'),
  ('SWPS-POS-TRAINING','not_required',0,
   'BP08:OPENING-MIXED-POST-QUALIFICATION-BASELINE',
   'BP08:QUAL-POLICY:SWORN:TRAINING',
   'For sworn training officers, rank fit and substantive appointment are the opening suitability gates. Civilian training appointments remain subject to their separate approved civilian classification requirements.');

