-- Production-derived canonical BP05 unit positions for BP08 full-scale disposable acceptance.
INSERT INTO sw_police.organisation_component(component_id,component_type,official_name)
VALUES('SWPS-DIV-INV','division','Investigations Division')
ON CONFLICT(component_id) DO NOTHING;
INSERT INTO sw_police.position_definition(
  position_id,position_title,position_type,component_id,
  minimum_rank_order,maximum_rank_order,position_code
) VALUES
('SWPS-POS-ACADEMY-ASSESSMENT-DIRECTOR','Director of Assessment and Standards','civilian','SWPS-UNIT-ACADEMY',NULL,NULL,'ACADEMY-ASSESSMENT-DIRECTOR'),
('SWPS-POS-ACADEMY-ASSESSOR-01','Recruit Knowledge Assessor','civilian','SWPS-UNIT-ACADEMY',NULL,NULL,'ACADEMY-ASSESSOR-01'),
('SWPS-POS-ACADEMY-ASSESSOR-02','Recruit Practical Assessor','civilian','SWPS-UNIT-ACADEMY',NULL,NULL,'ACADEMY-ASSESSOR-02'),
('SWPS-POS-ACADEMY-ASSESSOR-03','Community Policing Assessor','civilian','SWPS-UNIT-ACADEMY',NULL,NULL,'ACADEMY-ASSESSOR-03'),
('SWPS-POS-ACADEMY-ASSESSOR-04','Investigations Assessor','civilian','SWPS-UNIT-ACADEMY',NULL,NULL,'ACADEMY-ASSESSOR-04'),
('SWPS-POS-ACADEMY-ASSESSOR-05','Leadership Programme Assessor','civilian','SWPS-UNIT-ACADEMY',NULL,NULL,'ACADEMY-ASSESSOR-05'),
('SWPS-POS-ACADEMY-ASSESSOR-06','Specialist Practical Assessor','civilian','SWPS-UNIT-ACADEMY',NULL,NULL,'ACADEMY-ASSESSOR-06'),
('SWPS-POS-ACADEMY-ASSESSOR-07','Portfolio and Academic Review Assessor','civilian','SWPS-UNIT-ACADEMY',NULL,NULL,'ACADEMY-ASSESSOR-07'),
('SWPS-POS-ACADEMY-ASSESSOR-08','Independent Assessment Quality Assessor','civilian','SWPS-UNIT-ACADEMY',NULL,NULL,'ACADEMY-ASSESSOR-08'),
('SWPS-POS-ACADEMY-CHIEF-INSTRUCTOR','Chief Instructor','civilian','SWPS-UNIT-ACADEMY',NULL,NULL,'ACADEMY-CHIEF-INSTRUCTOR'),
('SWPS-POS-ACADEMY-COMMAND-DIRECTOR','Director of Leadership and Command Education','civilian','SWPS-UNIT-ACADEMY',NULL,NULL,'ACADEMY-COMMAND-EDUCATION-DIRECTOR'),
('SWPS-POS-ACADEMY-COMMANDANT','Academy Commandant','civilian','SWPS-UNIT-ACADEMY',NULL,NULL,'ACADEMY_COMMANDANT'),
('SWPS-POS-ACADEMY-CPD-DIRECTOR','Director of Continuing Professional Development','civilian','SWPS-UNIT-ACADEMY',NULL,NULL,'ACADEMY_CPD_DIRECTOR'),
('SWPS-POS-ACADEMY-DEPUTY','Deputy Commandant','civilian','SWPS-UNIT-ACADEMY',NULL,NULL,'ACADEMY_DEPUTY_COMMANDANT'),
('SWPS-POS-ACADEMY-EXCELLENCE-INSTRUCTOR','Academic Excellence Instructor','mixed','SWPS-UNIT-ACADEMY','1','5','ACADEMY-EXCELLENCE-INSTRUCTOR'),
('SWPS-POS-ACADEMY-FLIGHT-INSTRUCTOR-01','Flight Theory Instructor','mixed','SWPS-UNIT-ACADEMY','1','5','ACADEMY-FLIGHT-INSTRUCTOR-01'),
('SWPS-POS-ACADEMY-FLIGHT-INSTRUCTOR-02','Navigation and Crew Resource Instructor','mixed','SWPS-UNIT-ACADEMY','1','5','ACADEMY-FLIGHT-INSTRUCTOR-02'),
('SWPS-POS-ACADEMY-FLIGHT-INSTRUCTOR-03','Advanced Simulator Instructor','mixed','SWPS-UNIT-ACADEMY','1','5','ACADEMY-FLIGHT-INSTRUCTOR-03'),
('SWPS-POS-ACADEMY-FLIGHT-INSTRUCTOR-04','Flight Instructor Mentor','mixed','SWPS-UNIT-ACADEMY','1','5','ACADEMY-FLIGHT-INSTRUCTOR-04'),
('SWPS-POS-ACADEMY-HONOURS-DIRECTOR','Director of Honours and Decorations','civilian','SWPS-UNIT-ACADEMY',NULL,NULL,'ACADEMY-HONOURS-DIRECTOR'),
('SWPS-POS-ACADEMY-RECRUIT-DIRECTOR','Director of Recruit Education','civilian','SWPS-UNIT-ACADEMY',NULL,NULL,'ACADEMY_RECRUIT_EDUCATION_DIRECTOR'),
('SWPS-POS-ACADEMY-REGISTRAR','Academy Registrar','civilian','SWPS-UNIT-ACADEMY',NULL,NULL,'ACADEMY-REGISTRAR'),
('SWPS-POS-ACADEMY-SPECIALIST-DIRECTOR','Director of Specialist Education','civilian','SWPS-UNIT-ACADEMY',NULL,NULL,'ACADEMY_SPECIALIST_EDUCATION_DIRECTOR'),
('SWPS-POS-ACADEMY-SPECIALIST-OPS-INSTRUCTOR','Specialist Operations Instructor','mixed','SWPS-UNIT-ACADEMY','1','5','ACADEMY-SPECIALIST-OPS-INSTRUCTOR'),
('SWPS-POS-ANALYST','Intelligence Analyst','civilian','SWPS-UNIT-CRIMEAN',NULL,NULL,'INTELLIGENCE_ANALYST'),
('SWPS-POS-BRANCHHEAD','Branch Head','sworn','SWPS-DIV-INV','4','7','BRANCH_HEAD'),
('SWPS-POS-CALLHANDLER','Emergency Call Handler','civilian','SWPS-UNIT-CALLTAKE',NULL,NULL,'CALL_HANDLER'),
('SWPS-POS-CUSTODY','Custody Officer','mixed','SWPS-UNIT-CUSTODY','1','4','CUSTODY_OFFICER'),
('SWPS-POS-DISPATCHER','Dispatcher','civilian','SWPS-UNIT-DISPATCH',NULL,NULL,'DISPATCHER'),
('SWPS-POS-INVESTIGATOR','Investigator','sworn','SWPS-UNIT-GENINV','1','5','INVESTIGATOR'),
('SWPS-POS-PATROL','Patrol Officer','sworn','SWPS-UNIT-PATROL','1','4','PATROL_OFFICER'),
('SWPS-POS-PORT','Port and Maritime Officer','sworn','SWPS-UNIT-PORT','1','4','PORT_OFFICER'),
('SWPS-POS-PUBLICORDER','Public Order Officer','sworn','SWPS-UNIT-PUBLICORDER','1','4','PUBLIC_ORDER_OFFICER'),
('SWPS-POS-RECORDS','Records Officer','civilian','SWPS-UNIT-RECORDS',NULL,NULL,'RECORDS_OFFICER'),
('SWPS-POS-RECRUIT','Recruitment Officer','civilian','SWPS-UNIT-RECRUIT',NULL,NULL,'RECRUITMENT_OFFICER'),
('SWPS-POS-RESOURCE','Resource Officer','civilian','SWPS-UNIT-FLEET',NULL,NULL,'RESOURCE_OFFICER'),
('SWPS-POS-SAFEGUARD','Safeguarding Officer','mixed','SWPS-UNIT-SAFE','1','4','SAFEGUARDING_OFFICER'),
('SWPS-POS-SENIORINV','Senior Investigator','sworn','SWPS-UNIT-MAJOR','3','6','SENIOR_INVESTIGATOR'),
('SWPS-POS-SPECIALIST','Specialist Officer','sworn','SWPS-UNIT-TACTICAL','2','6','SPECIALIST_OFFICER'),
('SWPS-POS-STANDARDS','Professional Standards Officer','sworn','SWPS-UNIT-INTERNAL','2','6','PROFESSIONAL_STANDARDS_OFFICER'),
('SWPS-POS-TRAFFIC','Traffic Officer','sworn','SWPS-UNIT-TRAFFIC','1','4','TRAFFIC_OFFICER'),
('SWPS-POS-TRAINING','Training Officer','mixed','SWPS-UNIT-ACADEMY','1','5','TRAINING_OFFICER'),
('SWPS-POS-UNITSUP','Unit Supervisor','sworn','SWPS-UNIT-PATROL','2','6','UNIT_SUPERVISOR')
ON CONFLICT(position_id) DO UPDATE SET
  position_title=EXCLUDED.position_title,
  position_type=EXCLUDED.position_type,
  component_id=EXCLUDED.component_id,
  minimum_rank_order=EXCLUDED.minimum_rank_order,
  maximum_rank_order=EXCLUDED.maximum_rank_order,
  position_code=EXCLUDED.position_code;

INSERT INTO sw_police.organisation_component(component_id,component_type,official_name)
VALUES('SWPS-DIV-EXEC','division','Executive Command')
ON CONFLICT(component_id) DO NOTHING;

INSERT INTO sw_police.position_definition(
  position_id,position_title,position_type,component_id,
  minimum_rank_order,maximum_rank_order,position_code
) VALUES
('SWPS-POS-CHIEF','Chief of Police','sworn','SWPS-DIV-EXEC',6,8,'CHIEF_OF_POLICE'),
('SWPS-POS-DEPUTY','Deputy Chief','sworn','SWPS-DIV-EXEC',8,8,'DEPUTY_CHIEF'),
('SWPS-POS-ASSTCHIEF','Assistant Chief','sworn','SWPS-DIV-EXEC',7,7,'ASSISTANT_CHIEF')
ON CONFLICT(position_id) DO NOTHING;
