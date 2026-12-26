BEGIN;
SET LOCAL ROLE sw_geo_owner;
GRANT SELECT ON TABLE sw_geo.bp02_address TO sw_police_owner;
COMMIT;
