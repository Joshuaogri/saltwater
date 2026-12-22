-- BP05 approved Chief eligibility: substantive ranks 6, 7 and 8 only.
-- Rank 9 is the incumbent rank, not an ordinary selection candidate.
-- This canonical position band is also enforced by the BP07 appointment writer.
BEGIN;
SET LOCAL ROLE sw_police_owner;

DO $bp05_chief_rank_preflight$
DECLARE v_min smallint; v_max smallint;
BEGIN
  SELECT minimum_rank_order,maximum_rank_order
    INTO STRICT v_min,v_max
  FROM sw_police.position_definition
  WHERE position_id='SWPS-POS-CHIEF';
  IF (v_min,v_max) NOT IN ((1,9),(6,8)) THEN
    RAISE EXCEPTION 'unexpected Chief position rank band: %–%',v_min,v_max;
  END IF;
END
$bp05_chief_rank_preflight$;

UPDATE sw_police.position_definition
SET minimum_rank_order=6,
    maximum_rank_order=8,
    source_ref='BP05:CHIEF-ELIGIBILITY:RANK-6-TO-8'
WHERE position_id='SWPS-POS-CHIEF'
  AND (minimum_rank_order,maximum_rank_order)=(1,9);

DO $bp05_chief_rank_assert$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.position_definition
    WHERE position_id='SWPS-POS-CHIEF'
      AND minimum_rank_order=6
      AND maximum_rank_order=8
      AND source_ref='BP05:CHIEF-ELIGIBILITY:RANK-6-TO-8'
  ) THEN
    RAISE EXCEPTION 'Chief position must admit only rank orders 6 through 8';
  END IF;
END
$bp05_chief_rank_assert$;

RESET ROLE;
COMMIT;
