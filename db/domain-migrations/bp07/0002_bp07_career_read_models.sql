-- BP07 career profile and timeline read models.
BEGIN;

CREATE VIEW sw_police.v_career_profile WITH (security_barrier=true) AS
SELECT p.personnel_id,p.person_id,p.personnel_category,p.service_classification,p.service_number,
  c.career_episode_id,c.career_track,c.career_state,c.effective_from_tick AS career_start_tick,
  e.appointment_id AS active_appointment_id,e.appointment_type AS active_appointment_type,
  r.rank_code AS current_rank_code,r.rank_title AS current_rank_title,r.rank_order AS current_rank_order,
  pa.post_id AS current_post_id,ap.post_code AS current_post_code,ap.component_id AS current_component_id
FROM sw_police.personnel p
JOIN sw_police.career_episode c ON c.personnel_id=p.personnel_id
LEFT JOIN sw_police.personnel_service_engagement e
  ON e.personnel_id=p.personnel_id AND e.is_primary AND e.service_state='active' AND e.effective_to_tick IS NULL
LEFT JOIN sw_police.career_rank_assignment cra
  ON cra.career_episode_id=c.career_episode_id AND cra.effective_to_tick IS NULL
LEFT JOIN sw_police.rank_definition r ON r.rank_code=cra.rank_code
LEFT JOIN sw_police.career_post_appointment pa
  ON pa.career_episode_id=c.career_episode_id AND pa.effective_to_tick IS NULL
LEFT JOIN sw_police.authorised_post ap ON ap.post_id=pa.post_id;

CREATE VIEW sw_police.v_career_timeline WITH (security_barrier=true) AS
SELECT p.personnel_id,p.person_id,c.career_episode_id,ev.career_event_id,ev.event_kind,
  ev.effective_tick,ev.source_ref,ev.actor_ref,ev.authority_ref,ev.reason,ev.created_at
FROM sw_police.career_event ev
JOIN sw_police.career_episode c ON c.career_episode_id=ev.career_episode_id
JOIN sw_police.personnel p ON p.personnel_id=c.personnel_id;

REVOKE ALL ON sw_police.v_career_profile,sw_police.v_career_timeline FROM PUBLIC;
GRANT SELECT ON sw_police.v_career_profile,sw_police.v_career_timeline TO sw_game_readonly,sw_game_command;

COMMIT;
