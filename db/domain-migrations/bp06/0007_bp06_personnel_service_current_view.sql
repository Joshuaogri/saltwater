-- BP06 migration 0007: current personnel service projection for downstream owners.
-- BP06 remains the sole owner of personnel and authoritative service engagement facts.
BEGIN;

CREATE OR REPLACE VIEW sw_police.personnel_service_current
WITH (security_barrier=true) AS
SELECT
  p.personnel_id,
  p.person_id,
  p.service_number,
  p.service_classification,
  p.dossier_state,
  p.identity_link_state,
  e.appointment_id,
  e.personnel_category,
  e.appointment_type,
  e.service_state,
  e.effective_from_tick,
  e.effective_to_tick,
  e.is_primary,
  runtime.world_tick AS current_tick,
  pop.life_status,
  pop.scope_status,
  pop.usual_resident,
  pop.physically_present,
  pop.active_police_service
FROM sw_police.personnel p
JOIN sw_police.personnel_service_engagement e
  ON e.personnel_id=p.personnel_id AND e.is_primary
JOIN sw_people.population_state pop ON pop.person_id=p.person_id
CROSS JOIN sw_runtime.state runtime
WHERE runtime.singleton=1
  AND e.effective_from_tick<=runtime.world_tick
  AND (e.effective_to_tick IS NULL OR e.effective_to_tick>=runtime.world_tick)
  AND e.service_state IN
    ('pending_start','probationary','active','leave','suspended',
     'secondment_out','secondment_in','notice');

REVOKE ALL ON sw_police.personnel_service_current FROM PUBLIC;
GRANT SELECT ON sw_police.personnel_service_current
  TO sw_game_command,sw_game_readonly,sw_police_career_owner;

COMMIT;
