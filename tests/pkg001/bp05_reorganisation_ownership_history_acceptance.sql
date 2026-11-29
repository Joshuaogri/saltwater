\set ON_ERROR_STOP on
BEGIN;
DO $bp05$
DECLARE
  v_positions bigint;
  v_position_reads bigint;
  v_posts bigint;
  v_post_reads bigint;
  v_bad_positions bigint;
  v_bad_posts bigint;
BEGIN
  SELECT count(*) INTO v_positions FROM sw_police.position_definition;
  SELECT count(*) INTO v_position_reads
    FROM sw_police.position_definition p
    WHERE sw_police.position_component_owner_at(p.position_id,0)=p.component_id;
  SELECT count(*) INTO v_posts FROM sw_police.authorised_post;
  SELECT count(*) INTO v_post_reads
    FROM sw_police.authorised_post p
    WHERE sw_police.authorised_post_component_owner_at(p.post_id,0)=p.component_id;
  IF v_positions=0 OR v_position_reads<>v_positions THEN
    RAISE EXCEPTION 'position ownership baseline mismatch: % positions, % resolved',v_positions,v_position_reads;
  END IF;
  IF v_posts=0 OR v_post_reads<>v_posts THEN
    RAISE EXCEPTION 'post ownership baseline mismatch: % posts, % resolved',v_posts,v_post_reads;
  END IF;
  SELECT count(*) INTO v_bad_positions
    FROM sw_police.position_component_ownership_current v
    JOIN sw_police.position_definition p USING(position_id)
    WHERE v.component_id<>p.component_id;
  SELECT count(*) INTO v_bad_posts
    FROM sw_police.authorised_post_component_ownership_current v
    JOIN sw_police.authorised_post p USING(post_id)
    WHERE v.component_id<>p.component_id;
  IF v_bad_positions<>0 OR v_bad_posts<>0 THEN
    RAISE EXCEPTION 'current ownership view differs from baseline: positions %, posts %',
      v_bad_positions,v_bad_posts;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname='position_component_transfer_immutable' AND NOT tgisinternal
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname='authorised_post_component_transfer_immutable' AND NOT tgisinternal
  ) THEN
    RAISE EXCEPTION 'ownership transfer append-only protections are missing';
  END IF;
  IF has_table_privilege('sw_game_command','sw_police.position_component_transfer','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_police.position_component_transfer','INSERT') THEN
    RAISE EXCEPTION 'ownership transfer ledger exposes direct INSERT';
  END IF;
  IF NOT has_function_privilege('sw_game_readonly',
       'sw_police.position_component_owner_at(text,bigint)','EXECUTE')
     OR NOT has_function_privilege('sw_game_readonly',
       'sw_police.authorised_post_component_owner_at(text,bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'read-only ownership resolver grants are missing';
  END IF;
END
$bp05$;
ROLLBACK;
