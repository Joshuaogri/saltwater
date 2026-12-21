-- BP05 Chief suitability is governed by the canonical Chief selection rules.
-- The Chief post has no separate BP32 qualification requirement; this does not
-- waive service, rank-range, retirement, shortlist, or interview eligibility.
BEGIN;

INSERT INTO sw_police.position_qualification_policy(
  position_id,policy_status,effective_from_tick,authority_ref,source_ref,reason
)
VALUES (
  'SWPS-POS-CHIEF',
  'not_required',
  0,
  'BP05:CHIEF-SERVICE-YEAR-SELECTION',
  'BP05:QUAL-POLICY:CHIEF:OPENING',
  'Chief appointment suitability is determined by BP05 verified service-year selection, rank compatibility, retirement boundary, shortlist and interview rules. No additional BP32 qualification is defined for the canonical Chief position; this policy does not grant ordinary operational deployment capability.'
)
ON CONFLICT DO NOTHING;

DO $bp05_chief_policy$
BEGIN
  IF NOT EXISTS(
    SELECT 1 FROM sw_police.position_qualification_policy
    WHERE position_id='SWPS-POS-CHIEF'
      AND policy_status='not_required'
      AND effective_from_tick=0
      AND effective_to_tick IS NULL
      AND authority_ref='BP05:CHIEF-SERVICE-YEAR-SELECTION'
      AND source_ref='BP05:QUAL-POLICY:CHIEF:OPENING'
  ) THEN
    RAISE EXCEPTION 'canonical Chief position requires an explicit BP05-backed qualification policy';
  END IF;
END
$bp05_chief_policy$;

COMMIT;
