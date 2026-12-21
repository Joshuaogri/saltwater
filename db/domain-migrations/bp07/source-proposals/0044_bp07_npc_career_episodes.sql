-- BP07 NPC career episode support.
-- Player and NPC personnel use the same career, rank and appointment records.
-- NPC episodes have no player profile; their durable owner is BP06 personnel identity.
BEGIN;

ALTER TABLE sw_police.career_episode
  ALTER COLUMN player_id DROP NOT NULL;

ALTER TABLE sw_police.career_episode
  DROP CONSTRAINT career_episode_career_stage_check;

ALTER TABLE sw_police.career_episode
  ADD CONSTRAINT career_episode_career_stage_check
  CHECK (career_stage IN ('recruit','probationary','confirmed','established'));

-- Existing player uniqueness remains unchanged. NPC episode numbering is scoped
-- to the canonical personnel identity, and one active NPC episode is permitted.
CREATE UNIQUE INDEX career_one_active_npc_episode_idx
  ON sw_police.career_episode(personnel_id)
  WHERE player_id IS NULL AND career_status IN ('active','suspended');

CREATE VIEW sw_police.npc_career_episode AS
SELECT career_id,personnel_id,episode_no,career_stage,career_status,
       started_tick,start_event_id
FROM sw_police.career_episode
WHERE player_id IS NULL;

COMMENT ON COLUMN sw_police.career_episode.player_id IS
  'Nullable for NPC careers. Player and NPC careers share the same canonical career, rank, post and event records; NPC identity is anchored by personnel_id.';

COMMIT;
