-- Disposable acceptance for the guarded BP02 game-runtime compatibility path.
DO $acceptance$
DECLARE
  v_count bigint;
  v_location integer;
BEGIN
  IF (SELECT count(*) FROM sw_geo.bp02_schema_migration) <> 11
     OR (SELECT max(version) FROM sw_geo.bp02_schema_migration) <> 11 THEN
    RAISE EXCEPTION 'BP02 independent migration ledger is not complete through v11';
  END IF;
  IF (SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_geo') <> 'sw_geo_owner' THEN
    RAISE EXCEPTION 'BP02 schema owner was not reconciled';
  END IF;
  IF NOT has_schema_privilege('sw_schema_verifier','sw_geo','USAGE') THEN
    RAISE EXCEPTION 'BP02 restricted schema-verifier role lacks its expected schema usage';
  END IF;
  IF (SELECT count(*) FROM sw_geo.bp02_parcel) <> 420
     OR (SELECT count(*) FROM sw_geo.bp02_address) <> 420
     OR (SELECT count(*) FROM sw_geo.bp02_road) <> 42
     OR (SELECT count(*) FROM sw_geo.bp02_node) <> 367
     OR (SELECT count(*) FROM sw_geo.bp02_segment) <> 685
     OR (SELECT count(*) FROM sw_geo.bp02_route) <> 5 THEN
    RAISE EXCEPTION 'BP02 source record counts changed during compatibility repair';
  END IF;
  IF EXISTS (SELECT 1 FROM sw_geo.bp02_parcel WHERE recorded_at IS NULL)
     OR EXISTS (SELECT 1 FROM sw_geo.bp02_address WHERE recorded_at IS NULL) THEN
    RAISE EXCEPTION 'BP02 parcel/address recorded_at compatibility was not completed';
  END IF;
  IF (SELECT count(*) FROM sw_geo.bp02_parcel WHERE spatial_id IS NOT NULL) <> 0
     OR (SELECT count(*) FROM sw_geo.bp02_address WHERE spatial_id IS NOT NULL) <> 0 THEN
    RAISE EXCEPTION 'BP02 repair fabricated spatial IDs instead of preserving the unmaterialised state';
  END IF;
  IF (SELECT count(*) FROM sw_geo.bp02_segment s
      LEFT JOIN sw_geo.bp02_node f ON f.source_id=s.from_node_source_id
      LEFT JOIN sw_geo.bp02_node t ON t.source_id=s.to_node_source_id
      WHERE f.source_id IS NULL OR t.source_id IS NULL) <> 0 THEN
    RAISE EXCEPTION 'BP02 road graph endpoint integrity failed';
  END IF;
  IF NOT has_table_privilege('sw_game_command','sw_geo.bp02_segment','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_geo.bp02_segment','SELECT')
     OR NOT has_function_privilege('sw_game_command','sw_geo.resolve_bp02_location(text)','EXECUTE')
     OR NOT has_function_privilege('sw_game_readonly','sw_geo.resolve_bp02_location(text)','EXECUTE')
     OR has_function_privilege('public','sw_geo.resolve_bp02_location(text)','EXECUTE') THEN
    RAISE EXCEPTION 'BP02 graph-reader or resolver least-privilege ACL failed';
  END IF;
  IF NOT has_table_privilege('sw_police_owner','sw_geo.bp02_address','SELECT')
     OR has_table_privilege('sw_police_owner','sw_geo.bp02_address','INSERT')
     OR has_table_privilege('sw_police_owner','sw_geo.bp02_address','UPDATE')
     OR has_table_privilege('sw_police_owner','sw_geo.bp02_address','DELETE') THEN
    RAISE EXCEPTION 'BP02 police address reader grant is not least privilege';
  END IF;
  IF NOT has_schema_privilege('sw_people_owner','sw_geo','USAGE')
     OR NOT has_function_privilege('sw_people_owner','sw_geo.resolve_bp02_location(text)','EXECUTE')
     OR has_table_privilege('sw_people_owner','sw_geo.bp02_feature','SELECT')
     OR has_table_privilege('sw_people_owner','sw_geo.entity','SELECT') THEN
    RAISE EXCEPTION 'BP02 BP03 resolver-only interface failed';
  END IF;
  v_location := sw_geo.resolve_bp02_location('bp02:bp02_district:SW-D01');
  IF v_location IS NULL OR v_location <= 0 THEN
    RAISE EXCEPTION 'BP02 representative district did not resolve to a stable spatial identity';
  END IF;
  IF (SELECT world_tick FROM sw_runtime.state WHERE singleton=1) <> 68
     OR (SELECT player_present FROM sw_runtime.state WHERE singleton=1) IS NOT TRUE THEN
    RAISE EXCEPTION 'BP02 compatibility test changed or lost the player runtime state';
  END IF;
END
$acceptance$;

SET ROLE sw_game_command;
SELECT count(*) AS graph_segments FROM sw_geo.bp02_segment;
SELECT sw_geo.resolve_bp02_location('bp02:bp02_district:SW-D01') AS district_spatial_id;
RESET ROLE;

SET ROLE sw_game_readonly;
SELECT sw_geo.resolve_bp02_location('bp02:bp02_district:SW-D01') AS readonly_district_spatial_id;
RESET ROLE;

SET ROLE sw_police_owner;
SELECT count(*) AS police_readable_addresses FROM sw_geo.bp02_address;
RESET ROLE;
