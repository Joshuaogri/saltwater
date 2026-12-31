\set ON_ERROR_STOP on
INSERT INTO sw_people.person(person_id)
SELECT 10000+g FROM generate_series(1,9000) g;
INSERT INTO sw_people.population_state(
 person_id,life_status,scope_status,effective_tick,usual_resident,
 physically_present,active_police_service
)
SELECT 10000+g,1,1,68,true,true,false FROM generate_series(1,9000) g;

CREATE TEMP TABLE bp03_bulk_size_before AS
SELECT pg_database_size(current_database())::bigint AS bytes;

INSERT INTO sw_core.event_type(event_code,description)
VALUES ('PERSON_ROUTINE_RECORDED','Disposable BP03 routine storage sizing event')
ON CONFLICT(event_code) DO NOTHING;

WITH routine_events AS (
 INSERT INTO sw_core.simulation_event(
  event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,
  attributes,idempotency_key
 )
 SELECT et.event_type_id,transaction_timestamp(),68,'person',10000+g,
        'BP03-BULK-STORAGE:'||(10000+g),
        jsonb_build_object(
          'routine_code','sleep_period',
          'location_ref','SWN-01-01',
          'schedule_spec',jsonb_build_object(
            'timezone','simulation','days',jsonb_build_array('mon','tue','wed','thu','fri','sat','sun'),
            'start','22:00','end','23:00'
          ),
          'valid_from_tick',68,
          'actor_ref','npc-director'
        ),
        'bp03:bulk:routine:'||(10000+g)
 FROM generate_series(1,9000) g
 CROSS JOIN sw_core.event_type et
 WHERE et.event_code='PERSON_ROUTINE_RECORDED'
 RETURNING event_id,subject_id
)
INSERT INTO sw_people.person_routine(
 routine_id,person_id,routine_code,location_ref,schedule_spec,valid_from_tick,
 valid_to_tick,supersedes_routine_id,source_ref,actor_ref,reason,event_id,recorded_tick
)
SELECT 10000+row_number() OVER (ORDER BY subject_id),subject_id,'sleep_period',
       'SWN-01-01',
       '{"timezone":"simulation","days":["mon","tue","wed","thu","fri","sat","sun"],"start":"22:00","end":"23:00"}'::jsonb,
       68,NULL,NULL,'BP03-BULK-STORAGE:'||subject_id,'npc-director',
       'disposable BP03 9000-resident storage sizing run',event_id,68
FROM routine_events;

SELECT
 (SELECT bytes FROM bp03_bulk_size_before) AS before_bytes,
 pg_database_size(current_database())::bigint AS after_bytes,
 pg_database_size(current_database())::bigint-(SELECT bytes FROM bp03_bulk_size_before) AS growth_bytes,
 pg_size_pretty(pg_database_size(current_database())-(SELECT bytes FROM bp03_bulk_size_before)) AS growth_pretty,
 (SELECT count(*) FROM sw_people.person_routine WHERE source_ref LIKE 'BP03-BULK-STORAGE:%') AS routines_created,
 (SELECT count(*) FROM sw_core.simulation_event WHERE source_ref LIKE 'BP03-BULK-STORAGE:%') AS audit_events_created,
 (SELECT count(*) FROM sw_people.person_routine_spatial_identity WHERE routine_id BETWEEN 10001 AND 19000) AS spatial_sidecars_created;
