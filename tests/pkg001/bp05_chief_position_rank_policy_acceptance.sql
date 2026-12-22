\set ON_ERROR_STOP on
DO $bp05_chief_rank_policy$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM sw_police.position_definition
    WHERE position_id='SWPS-POS-CHIEF'
      AND minimum_rank_order=6
      AND maximum_rank_order=8
      AND source_ref='BP05:CHIEF-ELIGIBILITY:RANK-6-TO-8'
  ) THEN
    RAISE EXCEPTION 'Chief position does not enforce the approved rank 6–8 eligibility band';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM sw_police.position_definition
    WHERE position_id='SWPS-POS-CHIEF'
      AND (minimum_rank_order<>6 OR maximum_rank_order<>8)
  ) THEN
    RAISE EXCEPTION 'Chief position rank band is inconsistent';
  END IF;
END
$bp05_chief_rank_policy$;
SELECT 'BP05 Chief rank eligibility 6–8: PASS' AS result;
