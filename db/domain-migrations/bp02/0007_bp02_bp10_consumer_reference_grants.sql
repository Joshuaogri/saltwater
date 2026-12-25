BEGIN;
GRANT SELECT,REFERENCES ON TABLE
  sw_geo.bp02_release,
  sw_geo.bp02_node,
  sw_geo.bp02_segment,
  sw_geo.bp02_access_point
TO sw_police_owner;

DO $bp02_bp10_consumer_grants$
BEGIN
  IF NOT has_table_privilege('sw_police_owner','sw_geo.bp02_release','SELECT')
     OR NOT has_table_privilege('sw_police_owner','sw_geo.bp02_release','REFERENCES')
     OR NOT has_table_privilege('sw_police_owner','sw_geo.bp02_release','REFERENCES')
     OR NOT has_table_privilege('sw_police_owner','sw_geo.bp02_node','SELECT')
     OR NOT has_table_privilege('sw_police_owner','sw_geo.bp02_segment','SELECT')
     OR NOT has_table_privilege('sw_police_owner','sw_geo.bp02_access_point','SELECT')
     OR NOT has_table_privilege('sw_police_owner','sw_geo.bp02_access_point','REFERENCES')
     OR NOT has_table_privilege('sw_police_owner','sw_geo.bp02_node','REFERENCES')
     OR NOT has_table_privilege('sw_police_owner','sw_geo.bp02_segment','REFERENCES') THEN
    RAISE EXCEPTION 'BP02 BP10 consumer grants are incomplete';
  END IF;
END
$bp02_bp10_consumer_grants$;
COMMIT;
