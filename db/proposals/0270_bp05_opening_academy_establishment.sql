-- BP05 opening Academy establishment extension.
-- Adds 24 posts alongside the 10 existing mixed Training Officer posts.
-- All 34 opening incumbents are initially civilian employees; mixed post
-- type does not confer sworn status.
BEGIN;
WITH positions(position_id,position_code,position_title,position_type,purpose,command_scope,min_rank,max_rank) AS (
 VALUES
 ('SWPS-POS-ACADEMY-COMMANDANT','ACADEMY_COMMANDANT','Academy Commandant','civilian','Lead Academy governance, delivery and standards.','Academy leadership',NULL::smallint,NULL::smallint),
 ('SWPS-POS-ACADEMY-DEPUTY','ACADEMY_DEPUTY_COMMANDANT','Deputy Commandant','civilian','Coordinate Academy operations and act for the Commandant.','Academy leadership',NULL::smallint,NULL::smallint),
 ('SWPS-POS-ACADEMY-RECRUIT-DIRECTOR','ACADEMY_RECRUIT_EDUCATION_DIRECTOR','Director of Recruit Education','civilian','Lead recruit curriculum and delivery.','Recruit education',NULL::smallint,NULL::smallint),
 ('SWPS-POS-ACADEMY-CPD-DIRECTOR','ACADEMY_CPD_DIRECTOR','Director of Continuing Professional Development','civilian','Lead continuing professional development.','Professional development',NULL::smallint,NULL::smallint),
 ('SWPS-POS-ACADEMY-SPECIALIST-DIRECTOR','ACADEMY_SPECIALIST_EDUCATION_DIRECTOR','Director of Specialist Education','civilian','Coordinate specialist education programmes.','Specialist education',NULL::smallint,NULL::smallint),
 ('SWPS-POS-ACADEMY-COMMAND-DIRECTOR','ACADEMY-COMMAND-EDUCATION-DIRECTOR','Director of Leadership and Command Education','civilian','Lead leadership and command education.','Command education',NULL::smallint,NULL::smallint),
 ('SWPS-POS-ACADEMY-ASSESSMENT-DIRECTOR','ACADEMY-ASSESSMENT-DIRECTOR','Director of Assessment and Standards','civilian','Govern assessment quality and standards.','Assessment governance',NULL::smallint,NULL::smallint),
 ('SWPS-POS-ACADEMY-REGISTRAR','ACADEMY-REGISTRAR','Academy Registrar','civilian','Maintain enrolment, academic and personnel records.','Academic registry',NULL::smallint,NULL::smallint),
 ('SWPS-POS-ACADEMY-CHIEF-INSTRUCTOR','ACADEMY-CHIEF-INSTRUCTOR','Chief Instructor','civilian','Coordinate instructor standards and delivery.','Instruction',NULL::smallint,NULL::smallint),
 ('SWPS-POS-ACADEMY-HONOURS-DIRECTOR','ACADEMY-HONOURS-DIRECTOR','Director of Honours and Decorations','civilian','Administer academic honours and decorations.','Honours administration',NULL::smallint,NULL::smallint),
 ('SWPS-POS-ACADEMY-SPECIALIST-OPS-INSTRUCTOR','ACADEMY-SPECIALIST-OPS-INSTRUCTOR','Specialist Operations Instructor','mixed','Deliver specialist operations instruction.','Specialist instruction',1,5),
 ('SWPS-POS-ACADEMY-EXCELLENCE-INSTRUCTOR','ACADEMY-EXCELLENCE-INSTRUCTOR','Academic Excellence Instructor','mixed','Deliver academic excellence and honours instruction.','Specialist instruction',1,5),
 ('SWPS-POS-ACADEMY-FLIGHT-INSTRUCTOR-01','ACADEMY-FLIGHT-INSTRUCTOR-01','Flight Theory Instructor','mixed','Deliver initial aviation and flight theory instruction.','Aviation instruction',1,5),
 ('SWPS-POS-ACADEMY-FLIGHT-INSTRUCTOR-02','ACADEMY-FLIGHT-INSTRUCTOR-02','Navigation and Crew Resource Instructor','mixed','Deliver navigation, weather and crew resource instruction.','Aviation instruction',1,5),
 ('SWPS-POS-ACADEMY-FLIGHT-INSTRUCTOR-03','ACADEMY-FLIGHT-INSTRUCTOR-03','Advanced Simulator Instructor','mixed','Deliver advanced simulator and recurrent training.','Aviation instruction',1,5),
 ('SWPS-POS-ACADEMY-FLIGHT-INSTRUCTOR-04','ACADEMY-FLIGHT-INSTRUCTOR-04','Flight Instructor Mentor','mixed','Mentor flight instructors and prepare assessments.','Aviation instruction',1,5),
 ('SWPS-POS-ACADEMY-ASSESSOR-01','ACADEMY-ASSESSOR-01','Recruit Knowledge Assessor','civilian','Assess recruit knowledge examinations.','Assessment',NULL::smallint,NULL::smallint),
 ('SWPS-POS-ACADEMY-ASSESSOR-02','ACADEMY-ASSESSOR-02','Recruit Practical Assessor','civilian','Assess recruit practical and scenario performance.','Assessment',NULL::smallint,NULL::smallint),
 ('SWPS-POS-ACADEMY-ASSESSOR-03','ACADEMY-ASSESSOR-03','Community Policing Assessor','civilian','Assess general policing and community engagement.','Assessment',NULL::smallint,NULL::smallint),
 ('SWPS-POS-ACADEMY-ASSESSOR-04','ACADEMY-ASSESSOR-04','Investigations Assessor','civilian','Assess investigations, intelligence and evidence.','Assessment',NULL::smallint,NULL::smallint),
 ('SWPS-POS-ACADEMY-ASSESSOR-05','ACADEMY-ASSESSOR-05','Leadership Programme Assessor','civilian','Assess supervisory and leadership programmes.','Assessment',NULL::smallint,NULL::smallint),
 ('SWPS-POS-ACADEMY-ASSESSOR-06','ACADEMY-ASSESSOR-06','Specialist Practical Assessor','civilian','Assess traffic, public order and specialist practical skills.','Assessment',NULL::smallint,NULL::smallint),
 ('SWPS-POS-ACADEMY-ASSESSOR-07','ACADEMY-ASSESSOR-07','Portfolio and Academic Review Assessor','civilian','Review portfolios, written submissions and academic work.','Assessment',NULL::smallint,NULL::smallint),
 ('SWPS-POS-ACADEMY-ASSESSOR-08','ACADEMY-ASSESSOR-08','Independent Assessment Quality Assessor','civilian','Provide independent second marking and quality assurance.','Assessment',NULL::smallint,NULL::smallint)
)
INSERT INTO sw_police.position_definition(position_id,position_code,component_id,position_title,position_type,purpose,command_scope,minimum_rank_order,maximum_rank_order,source_ref)
SELECT position_id,position_code,'SWPS-UNIT-ACADEMY',position_title,position_type,purpose,command_scope,min_rank,max_rank,'BP05:OPENING-ACADEMY-ESTABLISHMENT-V1'
FROM positions ON CONFLICT(position_id) DO NOTHING;

WITH positions(position_id) AS (
 VALUES
 ('SWPS-POS-ACADEMY-COMMANDANT'),('SWPS-POS-ACADEMY-DEPUTY'),
 ('SWPS-POS-ACADEMY-RECRUIT-DIRECTOR'),('SWPS-POS-ACADEMY-CPD-DIRECTOR'),
 ('SWPS-POS-ACADEMY-SPECIALIST-DIRECTOR'),('SWPS-POS-ACADEMY-COMMAND-DIRECTOR'),
 ('SWPS-POS-ACADEMY-ASSESSMENT-DIRECTOR'),('SWPS-POS-ACADEMY-REGISTRAR'),
 ('SWPS-POS-ACADEMY-CHIEF-INSTRUCTOR'),('SWPS-POS-ACADEMY-HONOURS-DIRECTOR'),
 ('SWPS-POS-ACADEMY-SPECIALIST-OPS-INSTRUCTOR'),('SWPS-POS-ACADEMY-EXCELLENCE-INSTRUCTOR'),
 ('SWPS-POS-ACADEMY-FLIGHT-INSTRUCTOR-01'),('SWPS-POS-ACADEMY-FLIGHT-INSTRUCTOR-02'),
 ('SWPS-POS-ACADEMY-FLIGHT-INSTRUCTOR-03'),('SWPS-POS-ACADEMY-FLIGHT-INSTRUCTOR-04'),
 ('SWPS-POS-ACADEMY-ASSESSOR-01'),('SWPS-POS-ACADEMY-ASSESSOR-02'),
 ('SWPS-POS-ACADEMY-ASSESSOR-03'),('SWPS-POS-ACADEMY-ASSESSOR-04'),
 ('SWPS-POS-ACADEMY-ASSESSOR-05'),('SWPS-POS-ACADEMY-ASSESSOR-06'),
 ('SWPS-POS-ACADEMY-ASSESSOR-07'),('SWPS-POS-ACADEMY-ASSESSOR-08')
), inserted AS (
 INSERT INTO sw_police.authorised_post(post_id,post_code,position_id,component_id,slot_no,post_status,authorised_tick,source_ref)
 SELECT 'SWPS-POST-SWPS-UNIT-ACADEMY-'||p.position_id||'-001',
        'POST-SWPS-UNIT-ACADEMY-'||p.position_id||'-001',
        p.position_id,'SWPS-UNIT-ACADEMY',1,'vacant',0,'BP05:OPENING-ACADEMY-ESTABLISHMENT-V1'
 FROM positions p ON CONFLICT(post_code) DO NOTHING RETURNING post_id
)
INSERT INTO sw_police.authorised_post_event(post_id,event_code,prior_status,new_status,effective_tick,source_ref,actor_ref,reason)
SELECT post_id,'authorised',NULL,'vacant',0,'BP05:OPENING-ACADEMY-ESTABLISHMENT-V1',
 'system:opening-academy-establishment','Opening Academy post initially vacant.'
FROM inserted;

-- Give every added Academy post an explicit structural line supervisor.
-- The civilian Commandant reports through the existing Academy Branch Head;
-- the remaining Academy appointments report to the Commandant post.
WITH academy_posts AS (
  SELECT p.post_id,p.position_id,d.position_code
  FROM sw_police.authorised_post p
  JOIN sw_police.position_definition d USING(position_id)
  WHERE p.source_ref='BP05:OPENING-ACADEMY-ESTABLISHMENT-V1'
), supervisors AS (
  SELECT a.post_id,
         CASE WHEN a.position_code='ACADEMY_COMMANDANT'
           THEN 'SWPS-POST-SWPS-UNIT-ACADEMY-SWPS-POS-BRANCHHEAD-001'
           ELSE 'SWPS-POST-SWPS-UNIT-ACADEMY-SWPS-POS-ACADEMY-COMMANDANT-001'
         END AS supervisor_post_id
  FROM academy_posts a
)
INSERT INTO sw_police.position_reporting_relationship(
 relationship_id,subordinate_post_id,supervisor_post_id,relationship_type,
 effective_from_tick,relationship_scope,authority_ref,actor_ref,reason,source_ref
)
SELECT 'SWPS-POST-REL-'||s.post_id,s.post_id,s.supervisor_post_id,
 'direct_line_management',0,'COMPONENT','BP05:OPENING-ACADEMY-ESTABLISHMENT-V1',
 'system:opening-academy-establishment',
 'Initial Academy post line-management hierarchy',
 'BP05:OPENING-ACADEMY-ESTABLISHMENT-V1'
FROM supervisors s
WHERE NOT EXISTS (
 SELECT 1 FROM sw_police.position_reporting_relationship r
 WHERE r.subordinate_post_id=s.post_id
   AND r.relationship_type='direct_line_management'
   AND r.effective_to_tick IS NULL
);

COMMIT;
