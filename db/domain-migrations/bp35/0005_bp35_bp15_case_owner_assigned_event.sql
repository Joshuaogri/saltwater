-- BP35-owned registration of the BP15 case-owner assignment event.
-- Required by the BP15/PostgresCasePort assignment + BP35 notification bridge.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description)
VALUES (
  'CASE_OWNER_ASSIGNED',
  'A police case owner was assigned or changed in BP15'
)
ON CONFLICT (event_code) DO NOTHING;

DO $verify$
DECLARE event_description text;
BEGIN
  SELECT description INTO event_description
  FROM sw_core.event_type WHERE event_code='CASE_OWNER_ASSIGNED';
  IF event_description IS DISTINCT FROM
     'A police case owner was assigned or changed in BP15' THEN
    RAISE EXCEPTION 'BP15 case-owner event type conflicts with the BP35 event catalogue';
  END IF;
END
$verify$;

COMMIT;
