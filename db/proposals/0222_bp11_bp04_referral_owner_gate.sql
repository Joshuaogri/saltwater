-- BP11 referral closure must resolve to an available BP04-owned service.
-- No receiving agency is invented; absent, unavailable or outage-affected
-- services block closure as a referral.
BEGIN;

CREATE FUNCTION sw_comms.guard_bp11_referral_owner()
RETURNS trigger
LANGUAGE plpgsql
SET search_path=pg_catalog,sw_comms
AS $referral$
DECLARE
  v_service_ref text;
BEGIN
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

CREATE TRIGGER contact_referral_requires_bp04_service
BEFORE INSERT ON sw_comms.contact_event
FOR EACH ROW
EXECUTE FUNCTION sw_comms.guard_bp11_referral_owner();

REVOKE ALL ON FUNCTION sw_comms.guard_bp11_referral_owner() FROM PUBLIC;

COMMENT ON FUNCTION sw_comms.guard_bp11_referral_owner() IS
 'A referred BP11 contact may close only against a registered, tick-valid, available BP04 service not disabled by an open BP11 outage.';

COMMIT;
