BEGIN;
SET LOCAL ROLE sw_core_owner;
INSERT INTO sw_core.event_type(event_code,description)
VALUES ('DISPATCH_ROUTE_UPDATE_ACKNOWLEDGED',
        'An assigned deployment crew member acknowledged a corrected destination and route.')
ON CONFLICT(event_code) DO NOTHING;
COMMIT;
