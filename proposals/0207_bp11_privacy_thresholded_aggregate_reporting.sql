-- BP11 privacy-thresholded aggregate reporting; no caller text or identity is returned.
BEGIN;

ALTER TABLE sw_comms.contact_access_event
  DROP CONSTRAINT contact_access_event_action_code_check;
ALTER TABLE sw_comms.contact_access_event
  ADD CONSTRAINT contact_access_event_action_code_check
  CHECK (action_code IN ('read','queue_read','aggregate_read'));

CREATE FUNCTION sw_comms.read_contact_aggregate_report(
  p_actor_ref text,p_purpose text,p_from_tick bigint,p_to_tick bigint,
  p_effective_tick bigint,p_idempotency_key text
) RETURNS TABLE(
  channel_code text,category_code text,priority smallint,contact_count bigint
)
LANGUAGE SQL SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS '
WITH valid_input AS (
  SELECT 1
  WHERE session_user IN (''postgres'',''saltwater_test'',''sw_game_command'')
    AND p_actor_ref IS NOT NULL
    AND left(p_actor_ref,15)=''officer-person:''
    AND length(p_actor_ref)>15
    AND left(substring(p_actor_ref from 16),1)<>''0''
    AND translate(substring(p_actor_ref from 16),''0123456789'','''')=''''
    AND p_purpose IS NOT NULL AND length(btrim(p_purpose)) BETWEEN 1 AND 300
    AND p_from_tick IS NOT NULL AND p_from_tick>=0
    AND p_to_tick IS NOT NULL AND p_to_tick>=p_from_tick
    AND p_effective_tick IS NOT NULL AND p_effective_tick>=0
    AND p_to_tick<=p_effective_tick
    AND p_idempotency_key IS NOT NULL
    AND length(p_idempotency_key) BETWEEN 1 AND 128
    AND left(p_idempotency_key,1) ~ ''[A-Za-z0-9]''
    AND p_idempotency_key !~ ''[^A-Za-z0-9:._/-]''
), audit AS (
  INSERT INTO sw_comms.contact_access_event(
    contact_id,resource_ref,action_code,actor_ref,purpose,effective_tick,idempotency_key
  )
  SELECT NULL,
    ''contact-aggregate:'' || p_from_tick::text || '':'' || p_to_tick::text,
    ''aggregate_read'',p_actor_ref,p_purpose,p_effective_tick,p_idempotency_key
  FROM valid_input
  ON CONFLICT(idempotency_key) DO NOTHING
  RETURNING idempotency_key
), valid_audit AS (
  SELECT idempotency_key FROM audit
  UNION
  SELECT e.idempotency_key
  FROM sw_comms.contact_access_event e CROSS JOIN valid_input
  WHERE e.idempotency_key=p_idempotency_key
    AND e.contact_id IS NULL
    AND e.resource_ref=''contact-aggregate:'' || p_from_tick::text || '':'' || p_to_tick::text
    AND e.action_code=''aggregate_read''
    AND e.actor_ref=p_actor_ref
    AND e.purpose=p_purpose
    AND e.effective_tick=p_effective_tick
)
SELECT c.channel_code,coalesce(c.category_code,''unclassified''),
       coalesce(c.priority,0)::smallint,count(*)::bigint
FROM sw_comms.contact c CROSS JOIN valid_audit
WHERE c.received_tick BETWEEN p_from_tick AND p_to_tick
GROUP BY c.channel_code,coalesce(c.category_code,''unclassified''),
         coalesce(c.priority,0)
HAVING count(*)>=5
ORDER BY c.channel_code,coalesce(c.category_code,''unclassified''),
         coalesce(c.priority,0)
';

REVOKE ALL ON FUNCTION sw_comms.read_contact_aggregate_report(
  text,text,bigint,bigint,bigint,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.read_contact_aggregate_report(
  text,text,bigint,bigint,bigint,text
) TO sw_game_command;
COMMENT ON FUNCTION sw_comms.read_contact_aggregate_report(text,text,bigint,bigint,bigint,text) IS
  'Audited, idempotent aggregate contact report; suppresses groups below five and returns no personal or free-text fields.';

COMMIT;