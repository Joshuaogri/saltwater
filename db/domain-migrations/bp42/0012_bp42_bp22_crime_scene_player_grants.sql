BEGIN;

-- BP42 grants the standalone player BP22 scene gameplay and the narrowly
-- scoped BP38 record-store operations needed to save and restore BP22 scenes.
WITH grants(action,resource_pattern,purpose) AS (
 VALUES
 ('player.command.scene','player:*','gameplay'),
 ('list','scene:register','bp22_scene:list'),
 ('read','scene:*','bp22_scene:list:record'),
 ('read','location:*','bp22_scene:list:location'),
 ('bp22.scene.create','scene:register','bp22_scene:create'),
 ('read','location:*','bp22_scene:create:location'),
 ('read','authority:*','bp22_scene:create:authority'),
 ('read','scene:*','bp22_scene:show'),
 ('bp22.scene.state','scene:*','bp22_scene:state'),
 ('bp22.scene.access','scene:*','bp22_scene:access'),
 ('bp22.scene.area','scene:*','bp22_scene:area'),
 ('bp22.scene.area-status','scene:*','bp22_scene:area-status'),
 ('bp22.scene.note','scene:*','bp22_scene:note'),
 ('bp22.scene.recovery','scene:*','bp22_scene:recovery'),
 ('read','location:*','bp22_scene:show:location'),
 ('read','authority:*','bp22_scene:show:authority'),
 ('read','location:*','bp22_scene:state:location'),
 ('read','authority:*','bp22_scene:state:authority'),
 ('read','location:*','bp22_scene:access:location'),
 ('read','authority:*','bp22_scene:access:authority'),
 ('read','person:*','bp22_scene:access:person'),
 ('read','zone:*','bp22_scene:access:zone'),
 ('read','location:*','bp22_scene:area:location'),
 ('read','authority:*','bp22_scene:area:authority'),
 ('read','location:*','bp22_scene:area-status:location'),
 ('read','authority:*','bp22_scene:area-status:authority'),
 ('read','location:*','bp22_scene:note:location'),
 ('read','authority:*','bp22_scene:note:authority'),
 ('read','source:*','bp22_scene:note'),
 ('read','location:*','bp22_scene:recovery:location'),
 ('read','authority:*','bp22_scene:recovery:authority'),
 ('read','recovery:*','bp22_scene:recovery:reference'),
 ('read','case:*','bp22_scene:show:case'),
 ('read','incident:*','bp22_scene:show:incident'),
 ('read','person:*','bp22_scene:show:access_person'),
 ('read','source:*','bp22_scene:show:note'),
 ('read','recovery:*','bp22_scene:show:recovery'),

 -- BP38 canonical append-only record operations for BP22's one record type.
 ('create','record-set:investigations:crime_scene.record','canonical_record_create'),
 ('correct','record:investigations:crime_scene.record:*','canonical_record_correct'),
 ('find','reference:bp22:scene:*','canonical_record_lookup'),
 ('list','record-set:investigations:crime_scene.record','canonical_record_list'),
 ('read','record:investigations:crime_scene.record:*','canonical_record_read'),
 ('read','source:bp22:scene:*','canonical_record_source'),
 ('read','reference:bp22:scene:*','canonical_record_reference'),
 ('read_field','record:investigations:crime_scene.record:*','canonical_record_field'),
 ('bp22.scene.boundary','scene:*','bp22_scene:boundary'),
 ('read','access_point:*','bp22_scene:boundary:access_point'),
 ('bp22.scene.boundary-status','scene:*','bp22_scene:boundary-status'),
 ('read','access_point:*','bp22_scene:show:boundary'),
 ('bp22.scene.hazard','scene:*','bp22_scene:hazard'),
 ('read','source:*','bp22_scene:hazard:escalation'),
 ('bp22.scene.hazard-status','scene:*','bp22_scene:hazard-status'),
 ('read','source:*','bp22_scene:show:hazard'),
 ('bp22.scene.search','scene:*','bp22_scene:search'),
 ('read','person:*','bp22_scene:search:person'),
 ('read','person:*','bp22_scene:show:search'),
 ('bp22.scene.handover','scene:*','bp22_scene:handover'),
 ('read','actor:*','bp22_scene:handover:recipient'),
 ('bp22.scene.recovery-detail','scene:*','bp22_scene:recovery-detail'),
 ('read','source:*','bp22_scene:recovery-detail:source'),
 ('read','person:*','bp22_scene:recovery-detail:collector'),
 ('read','source:*','bp22_scene:show:recovery_detail'),
 ('read','person:*','bp22_scene:show:recovery_detail')
)
INSERT INTO sw_auth.permission_grant(
 action,resource_pattern,purpose,effect,principal_kind,policy_version,valid_from
)
SELECT g.action,g.resource_pattern,g.purpose,'allow','player',
       'BP42-PLAYER-BASELINE-V1',clock_timestamp()
FROM grants g
WHERE EXISTS (
  SELECT 1 FROM sw_auth.policy_version
  WHERE policy_version='BP42-PLAYER-BASELINE-V1' AND active
)
AND NOT EXISTS (
  SELECT 1 FROM sw_auth.permission_grant existing
  WHERE existing.action=g.action
    AND existing.resource_pattern=g.resource_pattern
    AND existing.purpose=g.purpose
    AND existing.effect='allow'
    AND existing.principal_kind='player'
    AND existing.policy_version='BP42-PLAYER-BASELINE-V1'
    AND existing.revoked_at IS NULL
);

DO $verify$
DECLARE
  expected_count integer := 63;
  actual_count integer;
BEGIN
  SELECT count(*) INTO actual_count
  FROM sw_auth.permission_grant
  WHERE policy_version='BP42-PLAYER-BASELINE-V1'
    AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
    AND (
      purpose LIKE 'bp22_scene:%'
      OR purpose LIKE 'canonical_record_%'
      OR (action='player.command.scene' AND purpose='gameplay')
    );
  IF actual_count < expected_count THEN
    RAISE EXCEPTION 'BP22 player permission inventory incomplete: expected at least %, found %',
      expected_count, actual_count;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_auth.permission_grant
    WHERE action='player.command.scene' AND resource_pattern='player:*'
      AND purpose='gameplay' AND policy_version='BP42-PLAYER-BASELINE-V1'
      AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
  ) THEN RAISE EXCEPTION 'BP22 player command grant is missing'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_auth.permission_grant
    WHERE action='create' AND resource_pattern='record-set:investigations:crime_scene.record'
      AND purpose='canonical_record_create' AND policy_version='BP42-PLAYER-BASELINE-V1'
      AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
  ) THEN RAISE EXCEPTION 'BP22 BP38 canonical record create grant is missing'; END IF;
END
$verify$;

COMMIT;
