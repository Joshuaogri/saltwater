-- BP11 referral closure and NPC-to-NPC handover must resolve to BP04/BP09 owners.
-- No receiving agency, NPC, console or availability is invented.
BEGIN;

CREATE OR REPLACE FUNCTION sw_comms.guard_bp11_referral_owner()
RETURNS trigger
LANGUAGE plpgsql
SET search_path=pg_catalog,sw_comms,sw_police
AS $referral$
DECLARE
  v_service_ref text;
  v_recipient_ref text;
  v_primary_console_ref text;
  v_fallback_console_ref text;
BEGIN
  IF NEW.event_type='ContactTransferRequested' THEN
    v_recipient_ref:=nullif(btrim(NEW.payload->>'recipient_ref'),'');
    IF v_recipient_ref IS NULL
       OR v_recipient_ref !~ '^officer-person:[1-9][0-9]*$'
       OR NEW.payload->>'responsibility_retained_until_acknowledged' IS DISTINCT FROM 'true'
       OR NOT EXISTS (
         SELECT 1 FROM sw_police.bp09_communications_recipient r
         WHERE r.recipient_ref=v_recipient_ref
           AND r.recipient_kind='person'
           AND r.operational_state='enabled'
           AND r.valid_from_tick<=NEW.effective_tick
           AND (r.valid_until_tick IS NULL OR r.valid_until_tick>NEW.effective_tick)
       )
       OR NOT sw_police.bp11_channel_recipient_configured(v_recipient_ref,NEW.effective_tick) THEN
      RAISE EXCEPTION 'BP11 contact transfer requires an enabled BP09-registered NPC recipient and retained responsibility until acknowledgement';
    END IF;
    v_primary_console_ref:=nullif(btrim(NEW.payload->>'primary_console_ref'),'');
    v_fallback_console_ref:=nullif(btrim(NEW.payload->>'fallback_console_ref'),'');
    IF (v_primary_console_ref IS NOT NULL OR v_fallback_console_ref IS NOT NULL)
       AND (
         v_primary_console_ref IS NULL OR v_fallback_console_ref IS NULL
         OR NOT sw_police.bp11_fallback_console_mapping_ready(
           v_primary_console_ref,v_fallback_console_ref,NEW.effective_tick
         )
       ) THEN
      RAISE EXCEPTION 'BP11 fallback transfer requires the exact BP09 same-centre fallback console to be ready';
    END IF;
  ELSIF NEW.event_type='ContactTransferAcknowledged' THEN
    SELECT e.payload->>'recipient_ref',
           e.payload->>'primary_console_ref',
           e.payload->>'fallback_console_ref'
    INTO v_recipient_ref,v_primary_console_ref,v_fallback_console_ref
    FROM sw_comms.contact_event e
    WHERE e.contact_id=NEW.contact_id
      AND e.event_type='ContactTransferRequested'
    ORDER BY e.contact_event_id DESC
    LIMIT 1;
    IF v_recipient_ref IS NULL
       OR NEW.actor_ref<>v_recipient_ref
       OR NOT EXISTS (
         SELECT 1 FROM sw_comms.operator_console_session session
         WHERE session.actor_ref=NEW.actor_ref AND session.state='open'
           AND (v_fallback_console_ref IS NULL OR session.console_ref=v_fallback_console_ref)
       )
       OR NOT sw_police.bp11_channel_recipient_configured(v_recipient_ref,NEW.effective_tick)
       OR (
         v_fallback_console_ref IS NOT NULL
         AND (
           NOT EXISTS (
             SELECT 1 FROM sw_police.bp09_communications_fallback f
             WHERE f.primary_console_ref=v_primary_console_ref
               AND f.fallback_console_ref=v_fallback_console_ref
               AND f.operational_state='enabled'
               AND f.valid_from_tick<=NEW.effective_tick
               AND (f.valid_until_tick IS NULL OR f.valid_until_tick>NEW.effective_tick)
           )
           OR NOT sw_police.bp11_console_ready(v_fallback_console_ref,NEW.effective_tick)
         )
       ) THEN
      RAISE EXCEPTION 'BP11 contact transfer acknowledgement must come from the registered receiving NPC with an open operator session';
    END IF;
  END IF;

  IF NEW.event_type='ContactClosed'
     AND NEW.payload->>'disposition_code'='referred' THEN
    v_service_ref:=nullif(btrim(NEW.payload->>'referral_owner_ref'),'');
    IF v_service_ref IS NULL
       OR NOT sw_comms.bp11_interagency_service_available(v_service_ref,NEW.effective_tick) THEN
      RAISE EXCEPTION 'BP11 referral requires an available BP04-registered service at the contact tick';
    END IF;
  END IF;
  RETURN NEW;
END
$referral$;

DROP TRIGGER IF EXISTS contact_referral_requires_bp04_service ON sw_comms.contact_event;
CREATE TRIGGER contact_referral_requires_bp04_service
BEFORE INSERT ON sw_comms.contact_event
FOR EACH ROW
EXECUTE FUNCTION sw_comms.guard_bp11_referral_owner();

REVOKE ALL ON FUNCTION sw_comms.guard_bp11_referral_owner() FROM PUBLIC;

COMMENT ON FUNCTION sw_comms.guard_bp11_referral_owner() IS
 'A referred BP11 contact may close only against a registered, tick-valid, available BP04 service not disabled by an open BP11 outage. NPC transfer requests retain responsibility until a registered receiving NPC acknowledges on a configured BP09 channel; fallback transfers additionally require the exact BP09 alternate console to be ready inside the single centre.';

COMMIT;
