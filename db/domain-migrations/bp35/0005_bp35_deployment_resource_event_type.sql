BEGIN;
-- BP35-owned event catalogue entry required by BP08 deployment resource reservations.
BEGIN;
SET LOCAL ROLE sw_core_owner;
INSERT INTO sw_core.event_type(event_code,description)
VALUES (
  'UNIT_DEPLOYMENT_RESOURCE_ASSIGNED',
  'A vehicle or other police resource was reserved to an authorised unit deployment.'
)
ON CONFLICT(event_code) DO NOTHING;
COMMIT;
