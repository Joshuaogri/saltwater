-- Allow only the BP06 controlled opening rank reconciliation update.
-- All later assignment mutations remain append-only effective_to_tick closures.
BEGIN;
CREATE OR REPLACE FUNCTION sw_police.close_career_assignment_once()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION '% is append-only; delete is prohibited',TG_TABLE_NAME;
  END IF;

  IF TG_TABLE_NAME='career_rank_assignment'
     AND OLD.effective_to_tick IS NULL
     AND NEW.effective_to_tick IS NULL
     AND OLD.effective_from_tick=0
     AND NEW.effective_from_tick=0
     AND OLD.rank_code='CONSTABLE'
     AND OLD.assignment_type='substantive'
     AND OLD.idempotency_key LIKE 'BP06:OPENING-CONSTABLE:%'
     AND OLD.source_ref LIKE 'BP06:OPENING-POLICE-500:INITIAL-CONSTABLE-RANK-V1:%'
     AND NEW.assignment_type='substantive'
     AND NEW.rank_code IN (
       'SERGEANT','INSPECTOR','CHIEF_INSPECTOR','SUPERINTENDENT',
       'CHIEF_SUPERINTENDENT','ASSISTANT_CHIEF','DEPUTY_CHIEF'
     )
     AND NEW.authority_ref='BP06:OPENING-RANK-PROGRESSION-POLICY-V1'
     AND NEW.decision_ref LIKE 'BP30:OPENING:DECISION:RANK_PROGRESSION:%'
     AND NEW.source_ref LIKE 'BP06:OPENING-RANK-PROGRESSION:%'
     AND NEW.idempotency_key LIKE 'BP06:OPENING-RANK-PROGRESSION:%'
     AND (to_jsonb(NEW)-ARRAY['rank_code','source_ref','authority_ref','decision_ref','idempotency_key'])
         IS NOT DISTINCT FROM
         (to_jsonb(OLD)-ARRAY['rank_code','source_ref','authority_ref','decision_ref','idempotency_key']) THEN
    RETURN NEW;
  END IF;

  IF OLD.effective_to_tick IS NOT NULL OR NEW.effective_to_tick IS NULL
     OR NEW.effective_to_tick < OLD.effective_from_tick
     OR (to_jsonb(NEW)-'effective_to_tick') IS DISTINCT FROM (to_jsonb(OLD)-'effective_to_tick') THEN
    RAISE EXCEPTION '% permits only one effective_to_tick closure',TG_TABLE_NAME;
  END IF;
  RETURN NEW;
END
$function$;
COMMIT;
