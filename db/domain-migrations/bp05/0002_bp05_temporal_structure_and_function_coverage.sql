-- BP05 architecture completion: temporal relationships, accountable function coverage,
-- and immutable structure-change provenance. Depends only on proposal 0023.
BEGIN;

ALTER TABLE sw_police.reporting_relationship
  ADD COLUMN effective_to_tick bigint,
  ADD COLUMN relationship_scope text NOT NULL DEFAULT 'SALTWATER_CITY_STATE',
  ADD COLUMN authority_ref text NOT NULL DEFAULT 'SWPS-ORG-V1',
  ADD COLUMN actor_ref text NOT NULL DEFAULT 'system:structure-seed',
  ADD COLUMN reason text NOT NULL DEFAULT 'Initial parent relationship';

ALTER TABLE sw_police.reporting_relationship
  DROP CONSTRAINT reporting_relationship_relationship_type_check,
  ADD CONSTRAINT reporting_relationship_relationship_type_check
    CHECK (relationship_type IN (
      'administrative','command','operational','functional_support',
      'direct_line_management','operational_command','professional_supervision',
      'administrative_support','functional_coordination','temporary_attachment',
      'incident_command','acting_succession','independent_oversight'
    )),
  ADD CONSTRAINT reporting_relationship_effective_interval_check
    CHECK (effective_to_tick IS NULL OR effective_to_tick>=effective_from_tick),
  ADD CONSTRAINT reporting_relationship_scope_check
    CHECK (relationship_scope IN ('SALTWATER_CITY_STATE','SERVICE_WIDE','COMPONENT','INCIDENT','TASK'));

ALTER TABLE sw_police.reporting_relationship
  ADD CONSTRAINT reporting_relationship_provenance_check
    CHECK (length(trim(authority_ref))>0 AND length(trim(actor_ref))>0 AND length(trim(reason))>0);

CREATE FUNCTION sw_police.reject_reporting_relationship_conflict()
RETURNS trigger
LANGUAGE plpgsql
AS $bp05$
DECLARE
  v_cycle boolean;
BEGIN
  IF NEW.relationship_type IN ('administrative','command','direct_line_management') THEN
    WITH RECURSIVE ancestors(component_id,path,cycle_found) AS (
      SELECT NEW.to_component_id,ARRAY[NEW.to_component_id]::text[],false
      UNION ALL
      SELECT r.to_component_id,a.path||r.to_component_id,
             r.to_component_id=NEW.from_component_id
      FROM ancestors a
      JOIN sw_police.reporting_relationship r
        ON r.from_component_id=a.component_id
       AND r.relationship_type IN ('administrative','command','direct_line_management')
       AND r.effective_from_tick<=coalesce(NEW.effective_to_tick,9223372036854775807)
       AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=NEW.effective_from_tick)
       AND (TG_OP<>'UPDATE' OR r.relationship_id<>NEW.relationship_id)
      WHERE NOT a.cycle_found
        AND NOT r.to_component_id=ANY(a.path)
    )
    SELECT coalesce(bool_or(cycle_found OR component_id=NEW.from_component_id),false)
      INTO v_cycle FROM ancestors;
    IF v_cycle THEN
      RAISE EXCEPTION 'reporting relationship would create a circular command hierarchy';
    END IF;
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.reporting_relationship r
    WHERE r.from_component_id=NEW.from_component_id
      AND r.to_component_id=NEW.to_component_id
      AND r.relationship_type=NEW.relationship_type
      AND (TG_OP<>'UPDATE' OR r.relationship_id<>NEW.relationship_id)
      AND r.effective_from_tick<=coalesce(NEW.effective_to_tick,9223372036854775807)
      AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=NEW.effective_from_tick)
  ) THEN
    RAISE EXCEPTION 'overlapping duplicate reporting relationship is not permitted';
  END IF;
  RETURN NEW;
END
$bp05$;

CREATE TRIGGER reporting_relationship_integrity
BEFORE INSERT OR UPDATE ON sw_police.reporting_relationship
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_reporting_relationship_conflict();

CREATE FUNCTION sw_police.organisation_component_at_tick(p_tick bigint)
RETURNS TABLE (
  component_id text, component_code text, component_type text, version_no integer,
  parent_component_id text, official_name text, abbreviation text, mission text,
  functional_remit text, geographic_scope text, activation_status text,
  effective_from_tick bigint, source_ref text
)
LANGUAGE sql STABLE
AS $bp05$
  SELECT DISTINCT ON (c.component_id)
    c.component_id,c.component_code,c.component_type,v.version_no,
    v.parent_component_id,v.official_name,v.abbreviation,v.mission,
    v.functional_remit,v.geographic_scope,v.activation_status,
    v.effective_from_tick,v.source_ref
  FROM sw_police.organisation_component c
  JOIN sw_police.organisation_component_version v USING(component_id)
  WHERE p_tick>=0 AND v.effective_from_tick<=p_tick
  ORDER BY c.component_id,v.effective_from_tick DESC,v.version_no DESC
$bp05$;

CREATE FUNCTION sw_police.organisation_reporting_at_tick(p_tick bigint)
RETURNS SETOF sw_police.reporting_relationship
LANGUAGE sql STABLE
AS $bp05$
  SELECT r.*
  FROM sw_police.reporting_relationship r
  WHERE p_tick>=0
    AND r.effective_from_tick<=p_tick
    AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=p_tick)
  ORDER BY r.relationship_id
$bp05$;

CREATE TABLE sw_police.structure_change_event (
  structure_change_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  structure_version_id text NOT NULL REFERENCES sw_police.structure_version(structure_version_id),
  change_kind text NOT NULL CHECK(change_kind IN
    ('initial_establishment','component_created','component_renamed','component_reparented',
     'component_suspended','component_reactivated','component_merged','component_split',
     'component_closed','responsibility_transferred','structure_reorganised')),
  affected_component_id text REFERENCES sw_police.organisation_component(component_id),
  prior_component_version integer,
  resulting_component_version integer,
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  impact_manifest jsonb NOT NULL CHECK(jsonb_typeof(impact_manifest)='object'),
  source_ref text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK(prior_component_version IS NULL OR prior_component_version>0),
  CHECK(resulting_component_version IS NULL OR resulting_component_version>0),
  CHECK(length(trim(actor_ref))>0 AND length(trim(authority_ref))>0
        AND length(trim(reason))>0 AND length(trim(source_ref))>0)
);
CREATE INDEX structure_change_event_history_idx
  ON sw_police.structure_change_event(effective_tick,structure_change_event_id);
CREATE FUNCTION sw_police.reject_structure_change_mutation()
RETURNS trigger LANGUAGE plpgsql AS $bp05$
BEGIN
  RAISE EXCEPTION '% is append-only; record a new structure change event',TG_TABLE_NAME;
END
$bp05$;
CREATE TRIGGER structure_change_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.structure_change_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_structure_change_mutation();
CREATE TRIGGER structure_change_event_no_truncate
BEFORE TRUNCATE ON sw_police.structure_change_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_structure_change_mutation();

INSERT INTO sw_police.structure_change_event(
  structure_version_id,change_kind,effective_tick,actor_ref,authority_ref,
  reason,impact_manifest,source_ref
) VALUES (
  'SWPS-ORG-V1','initial_establishment',0,'system:structure-seed','SWPS-ORG-V1',
  'Record the approved initial Saltwater Police Service organisational establishment',
  jsonb_build_object('components',48,'commands',4,'divisions',12,'units',31,
                     'reporting_relationships',47,'ranks',9,'positions',24,'authorised_posts',500),
  'BP05:initial-establishment'
);

CREATE TABLE sw_police.police_function_definition (
  function_code text PRIMARY KEY,
  function_name text NOT NULL UNIQUE,
  description text NOT NULL,
  critical boolean NOT NULL DEFAULT true,
  source_ref text NOT NULL
);
CREATE TRIGGER police_function_definition_immutable
BEFORE UPDATE OR DELETE ON sw_police.police_function_definition
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_structure_change_mutation();
CREATE TRIGGER police_function_definition_no_truncate
BEFORE TRUNCATE ON sw_police.police_function_definition
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_structure_change_mutation();

CREATE TABLE sw_police.police_function_coverage (
  coverage_id text PRIMARY KEY,
  function_code text NOT NULL REFERENCES sw_police.police_function_definition(function_code),
  version_no integer NOT NULL CHECK(version_no>0),
  accountable_owner_component_id text NOT NULL REFERENCES sw_police.organisation_component(component_id),
  operational_performer_component_id text NOT NULL REFERENCES sw_police.organisation_component(component_id),
  supervisor_component_id text NOT NULL REFERENCES sw_police.organisation_component(component_id),
  service_coverage text NOT NULL,
  escalation_route text NOT NULL,
  continuity_plan text NOT NULL,
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  source_ref text NOT NULL,
  UNIQUE(function_code,version_no),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>=effective_from_tick),
  CHECK(length(trim(service_coverage))>0 AND length(trim(escalation_route))>0
        AND length(trim(continuity_plan))>0 AND length(trim(source_ref))>0)
);
CREATE INDEX police_function_coverage_current_idx
  ON sw_police.police_function_coverage(function_code,effective_from_tick DESC,version_no DESC);
CREATE TABLE sw_police.police_function_support (
  coverage_id text NOT NULL REFERENCES sw_police.police_function_coverage(coverage_id),
  support_component_id text NOT NULL REFERENCES sw_police.organisation_component(component_id),
  support_role text NOT NULL,
  source_ref text NOT NULL,
  PRIMARY KEY(coverage_id,support_component_id),
  CHECK(length(trim(support_role))>0 AND length(trim(source_ref))>0)
);
CREATE TRIGGER police_function_coverage_immutable
BEFORE UPDATE OR DELETE ON sw_police.police_function_coverage
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_structure_change_mutation();
CREATE TRIGGER police_function_coverage_no_truncate
BEFORE TRUNCATE ON sw_police.police_function_coverage
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_structure_change_mutation();
CREATE TRIGGER police_function_support_immutable
BEFORE UPDATE OR DELETE ON sw_police.police_function_support
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_structure_change_mutation();
CREATE TRIGGER police_function_support_no_truncate
BEFORE TRUNCATE ON sw_police.police_function_support
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_structure_change_mutation();

INSERT INTO sw_police.police_function_definition(function_code,function_name,description,critical,source_ref) VALUES
('EXECUTIVE_STRATEGY','Executive command and strategic management','Service leadership, strategy, command coordination and institutional continuity.',true,'BP05:7.1'),
('LOCAL_POLICING','Uniformed and local policing','Frontline patrol, local response and visible policing.',true,'BP05:7.1'),
('EMERGENCY_COMMUNICATIONS','Emergency communications and dispatch','Public contact intake, CAD dispatch and operational radio coordination.',true,'BP05:7.1'),
('INVESTIGATIONS','Criminal investigations and specialist crime','General and specialist criminal investigation and case supervision interfaces.',true,'BP05:7.1'),
('INTELLIGENCE_ANALYSIS','Intelligence and analytical support','Intelligence development, threat assessment and crime analysis.',true,'BP05:7.1'),
('SCENES_FORENSICS','Crime scenes, evidence and forensic liaison','Scene and forensic coordination; evidence custody remains with its owning operational blueprint.',true,'BP05:7.1'),
('CUSTODY','Custody and prisoner handling interfaces','Custody management and detainee-handling interfaces.',true,'BP05:7.1'),
('TRAFFIC_EVENTS','Roads, traffic and public-event operations','Traffic policing, road safety and public-event policing.',true,'BP05:7.1'),
('PUBLIC_PROTECTION','Public protection and vulnerable-person response','Safeguarding, missing-person and vulnerable-person response.',true,'BP05:7.1'),
('PROFESSIONAL_STANDARDS','Professional standards and complaints','Complaint intake, internal investigations and integrity/anti-corruption interfaces.',true,'BP05:7.1'),
('TRAINING_DEVELOPMENT','Learning, training and development','Academy delivery, learning and professional development interfaces.',true,'BP05:7.1'),
('RECRUITMENT_PERSONNEL','Recruitment, personnel and workforce support','Recruitment and personnel administration interfaces; personnel records remain BP06-owned.',true,'BP05:7.1'),
('FINANCE_PROCUREMENT','Finance, procurement and administration','Structural ownership for finance/procurement coordination; financial posting authority remains with BP34.',true,'BP05:7.1'),
('FLEET_LOGISTICS','Fleet, facilities, equipment and logistics','Fleet, equipment, stores, facilities and logistics coordination.',true,'BP05:7.1'),
('INFORMATION_RECORDS','Information technology, records and communications','IT, records and communications support; access control remains BP42-owned.',true,'BP05:7.1'),
('PERFORMANCE_ASSURANCE','Planning, performance, inspection and organisational assurance','Performance monitoring, inspection and institutional assurance.',true,'BP05:7.1');

INSERT INTO sw_police.police_function_coverage(
  coverage_id,function_code,version_no,accountable_owner_component_id,
  operational_performer_component_id,supervisor_component_id,service_coverage,
  escalation_route,continuity_plan,effective_from_tick,source_ref
) VALUES
('SWPS-FC-001','EXECUTIVE_STRATEGY',1,'SWPS-DIV-EXEC','SWPS-DIV-EXEC','SWPS-CMD-EXEC','Executive leadership coverage; availability follows the NPC command roster.','Executive Office -> Executive Command -> Chief of Police position.','If the assigned post is vacant or its holder unavailable, use the separately authorised command-succession and acting-appointment process; do not infer a replacement.',0,'BP05:7.1'),
('SWPS-FC-002','LOCAL_POLICING',1,'SWPS-DIV-UNIFORM','SWPS-UNIT-PATROL','SWPS-CMD-OPS','Frontline patrol coverage is rostered by BP08; actual deployability is not inferred from authorised posts.','General Patrol supervisor -> Uniformed Operations Director -> Operations Command.','If patrol capacity is unavailable, the Operations Command coordinates available authorised units under BP08; do not fabricate staffing.',0,'BP05:7.1'),
('SWPS-FC-003','EMERGENCY_COMMUNICATIONS',1,'SWPS-DIV-COMMS','SWPS-UNIT-CALLTAKE','SWPS-CMD-OPS','Call-taking, dispatch and radio coverage is scheduled and measured by BP08/BP11.','Communications supervisor -> Emergency Communications Director -> Operations Command.','If one communications function is unavailable, record the service limitation and use the authorised cross-unit contingency; do not assume systems or staff are available.',0,'BP05:7.1'),
('SWPS-FC-004','INVESTIGATIONS',1,'SWPS-DIV-INV','SWPS-UNIT-GENINV','SWPS-CMD-INV','Investigation coverage follows recorded unit staffing and case allocation.','General Investigations supervisor -> Criminal Investigations Director -> Investigations Command.','Cases remain with an accountable investigator or are explicitly transferred/suspended under the owning case workflow.',0,'BP05:7.1'),
('SWPS-FC-005','INTELLIGENCE_ANALYSIS',1,'SWPS-DIV-INTEL','SWPS-UNIT-CRIMEAN','SWPS-CMD-INV','Analytical and intelligence coverage follows recorded staffing and authorised tasking.','Crime Analysis supervisor -> Intelligence and Analysis Director -> Investigations Command.','If the primary analytical unit is unavailable, the accountable division records a constrained service state and arranges authorised support.',0,'BP05:7.1'),
('SWPS-FC-006','SCENES_FORENSICS',1,'SWPS-DIV-SPEC','SWPS-UNIT-SCENES','SWPS-CMD-OPS','Scene/forensic liaison is provided when qualified personnel and resources are available.','Scenes and Forensic Liaison supervisor -> Specialist Operations Director -> Operations Command.','Unattended specialist demand is recorded and escalated; evidence custody and forensic findings remain with their authoritative workflows.',0,'BP05:7.1'),
('SWPS-FC-007','CUSTODY',1,'SWPS-DIV-LEGAL','SWPS-UNIT-CUSTODY','SWPS-CMD-CORP','Custody service coverage follows the recorded custody roster and facility readiness.','Custody Management supervisor -> Legal and Custody Liaison Director -> Corporate Services Command.','If custody capacity is unavailable, record the constraint and follow the authorised custody transfer/continuity workflow.',0,'BP05:7.1'),
('SWPS-FC-008','TRAFFIC_EVENTS',1,'SWPS-DIV-UNIFORM','SWPS-UNIT-TRAFFIC','SWPS-CMD-OPS','Traffic and event coverage is planned through BP08 and event operations.','Traffic supervisor -> Uniformed Operations Director -> Operations Command.','Traffic/event demand is reprioritised through the authorised operations process; no unstaffed unit is treated as available.',0,'BP05:7.1'),
('SWPS-FC-009','PUBLIC_PROTECTION',1,'SWPS-DIV-PROTECT','SWPS-UNIT-SAFE','SWPS-CMD-OPS','Safeguarding and missing-person coverage follows recorded staffing and specialist availability.','Safeguarding supervisor -> Public Protection Director -> Operations Command.','Urgent cases remain owned and are explicitly transferred to an authorised available team; unavailable capacity is surfaced.',0,'BP05:7.1'),
('SWPS-FC-010','PROFESSIONAL_STANDARDS',1,'SWPS-DIV-PS','SWPS-UNIT-COMPLAINTS','SWPS-CMD-CORP','Complaint intake and standards oversight follows the approved standards workflow.','Complaints supervisor -> Professional Standards Director -> Corporate Services Command.','Conflict or unavailable investigator is referred through the independent standards/oversight route; no self-review is inferred.',0,'BP05:7.1'),
('SWPS-FC-011','TRAINING_DEVELOPMENT',1,'SWPS-DIV-PEOPLE','SWPS-UNIT-ACADEMY','SWPS-CMD-CORP','Training delivery follows BP32 programmes, qualified instructors and recorded availability.','Academy supervisor -> People and Training Director -> Corporate Services Command.','If a course or instructor is unavailable, record rescheduling and preserve qualification validity; do not award unearned competence.',0,'BP05:7.1'),
('SWPS-FC-012','RECRUITMENT_PERSONNEL',1,'SWPS-DIV-PEOPLE','SWPS-UNIT-RECRUIT','SWPS-CMD-CORP','Recruitment and personnel service follows BP06/BP33 records and processing capacity.','Recruitment supervisor -> People and Training Director -> Corporate Services Command.','Personnel records remain with BP06/BP33; unavailable processing is queued without fabricating a person or appointment.',0,'BP05:7.1'),
('SWPS-FC-013','FINANCE_PROCUREMENT',1,'SWPS-CMD-CORP','SWPS-UNIT-LOGISTICS','SWPS-CMD-CORP','Finance/procurement coordination follows approved budgets and procurement workflows; postings remain BP34-owned.','Logistics supervisor -> Corporate Services Command.','Unapproved or unavailable procurement is held for the proper authority; no financial posting or spend is inferred from this structural assignment.',0,'BP05:7.1'),
('SWPS-FC-014','FLEET_LOGISTICS',1,'SWPS-DIV-RES','SWPS-UNIT-FLEET','SWPS-CMD-CORP','Fleet/equipment readiness is measured by BP09; logistics support follows recorded inventory and capacity.','Fleet and Equipment supervisor -> Resources and Technology Director -> Corporate Services Command.','Unavailable equipment or logistics capacity is recorded as a constraint; deployment eligibility is decided by BP08/BP09.',0,'BP05:7.1'),
('SWPS-FC-015','INFORMATION_RECORDS',1,'SWPS-DIV-RES','SWPS-UNIT-IT','SWPS-CMD-CORP','IT and communications support follows service availability; police records remain under BP05/BP38/BP42 interfaces.','IT and Communications supervisor -> Resources and Technology Director -> Corporate Services Command.','System outage is surfaced and escalated; authorised continuity and recovery processes are used without bypassing access controls.',0,'BP05:7.1'),
('SWPS-FC-016','PERFORMANCE_ASSURANCE',1,'SWPS-DIV-RECORDS','SWPS-UNIT-PERF','SWPS-CMD-CORP','Performance and assurance coverage follows the approved reporting and inspection schedule.','Performance and Assurance supervisor -> Records and Performance Director -> Corporate Services Command.','If assurance capacity is unavailable, the obligation remains open and is assigned through an authorised continuity decision.',0,'BP05:7.1');

INSERT INTO sw_police.police_function_support(coverage_id,support_component_id,support_role,source_ref) VALUES
('SWPS-FC-002','SWPS-UNIT-TRAFFIC','Traffic response and road policing','BP05:7.1'),
('SWPS-FC-002','SWPS-UNIT-PORT','Port and maritime frontline policing','BP05:7.1'),
('SWPS-FC-002','SWPS-UNIT-PUBLICORDER','Public order and event support','BP05:7.1'),
('SWPS-FC-003','SWPS-UNIT-DISPATCH','CAD and dispatch coordination','BP05:7.1'),
('SWPS-FC-003','SWPS-UNIT-RADIO','Radio operations','BP05:7.1'),
('SWPS-FC-004','SWPS-UNIT-MAJOR','Major crime investigation','BP05:7.1'),
('SWPS-FC-004','SWPS-UNIT-FINCRIME','Financial and economic crime','BP05:7.1'),
('SWPS-FC-004','SWPS-UNIT-CYBER','Cybercrime investigation','BP05:7.1'),
('SWPS-FC-004','SWPS-UNIT-MARITIME','Maritime and cargo crime','BP05:7.1'),
('SWPS-FC-005','SWPS-UNIT-INTELDEV','Intelligence development','BP05:7.1'),
('SWPS-FC-005','SWPS-UNIT-THREAT','Threat assessment','BP05:7.1'),
('SWPS-FC-006','SWPS-UNIT-MAJOR','Major crime scene liaison','BP05:7.1'),
('SWPS-FC-007','SWPS-UNIT-LEGAL','Legal process and court liaison','BP05:7.1'),
('SWPS-FC-009','SWPS-UNIT-MISSING','Missing persons response','BP05:7.1'),
('SWPS-FC-010','SWPS-UNIT-INTERNAL','Internal investigations','BP05:7.1'),
('SWPS-FC-010','SWPS-UNIT-INTEGRITY','Integrity and anti-corruption','BP05:7.1'),
('SWPS-FC-011','SWPS-UNIT-RECRUIT','Recruitment and personnel coordination','BP05:7.1'),
('SWPS-FC-013','SWPS-DIV-RES','Resources and Technology support','BP05:7.1'),
('SWPS-FC-014','SWPS-UNIT-LOGISTICS','Stores, facilities and logistics','BP05:7.1'),
('SWPS-FC-015','SWPS-UNIT-RECORDS','Records management','BP05:7.1'),
('SWPS-FC-015','SWPS-DIV-COMMS','Emergency communications interface','BP05:7.1'),
('SWPS-FC-016','SWPS-DIV-EXEC','Executive planning and review','BP05:7.1');


-- Every authorised post receives a structural line-management supervisor.
-- This describes post-to-post accountability only; BP07 still owns the person
-- occupying a post, and operational command remains separately scoped.
CREATE TABLE sw_police.position_reporting_relationship (
  relationship_id text PRIMARY KEY,
  subordinate_post_id text NOT NULL REFERENCES sw_police.authorised_post(post_id),
  supervisor_post_id text NOT NULL REFERENCES sw_police.authorised_post(post_id),
  relationship_type text NOT NULL CHECK(relationship_type IN
    ('direct_line_management','professional_supervision','administrative_support',
     'operational_command','functional_coordination','temporary_attachment',
     'incident_command','acting_succession','independent_oversight')),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  relationship_scope text NOT NULL CHECK(relationship_scope IN
    ('SALTWATER_CITY_STATE','SERVICE_WIDE','COMPONENT','INCIDENT','TASK')),
  authority_ref text NOT NULL,
  actor_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL,
  CHECK(subordinate_post_id<>supervisor_post_id),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>=effective_from_tick),
  CHECK(length(trim(authority_ref))>0 AND length(trim(actor_ref))>0
        AND length(trim(reason))>0 AND length(trim(source_ref))>0)
);
CREATE UNIQUE INDEX position_one_current_line_supervisor
  ON sw_police.position_reporting_relationship(subordinate_post_id)
  WHERE relationship_type='direct_line_management' AND effective_to_tick IS NULL;
CREATE INDEX position_reporting_supervisor_history_idx
  ON sw_police.position_reporting_relationship(supervisor_post_id,effective_from_tick DESC);

CREATE FUNCTION sw_police.reject_post_reporting_conflict()
RETURNS trigger
LANGUAGE plpgsql
AS $bp05$
DECLARE
  v_cycle boolean;
BEGIN
  IF NEW.relationship_type='direct_line_management' THEN
    WITH RECURSIVE chain(post_id,path,cycle_found) AS (
      SELECT NEW.supervisor_post_id,ARRAY[NEW.supervisor_post_id]::text[],false
      UNION ALL
      SELECT r.supervisor_post_id,c.path||r.supervisor_post_id,
             r.supervisor_post_id=NEW.subordinate_post_id
      FROM chain c
      JOIN sw_police.position_reporting_relationship r
        ON r.subordinate_post_id=c.post_id
       AND r.relationship_type='direct_line_management'
       AND r.effective_from_tick<=coalesce(NEW.effective_to_tick,9223372036854775807)
       AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=NEW.effective_from_tick)
       AND (TG_OP<>'UPDATE' OR r.relationship_id<>NEW.relationship_id)
      WHERE NOT c.cycle_found
        AND NOT r.supervisor_post_id=ANY(c.path)
    )
    SELECT coalesce(bool_or(cycle_found OR post_id=NEW.subordinate_post_id),false)
      INTO v_cycle FROM chain;
    IF v_cycle THEN
      RAISE EXCEPTION 'post reporting relationship would create a circular line-management chain';
    END IF;
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.position_reporting_relationship r
    WHERE r.subordinate_post_id=NEW.subordinate_post_id
      AND r.relationship_type=NEW.relationship_type
      AND (TG_OP<>'UPDATE' OR r.relationship_id<>NEW.relationship_id)
      AND r.effective_from_tick<=coalesce(NEW.effective_to_tick,9223372036854775807)
      AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=NEW.effective_from_tick)
  ) THEN
    RAISE EXCEPTION 'overlapping post reporting relationship is not permitted';
  END IF;
  RETURN NEW;
END
$bp05$;
CREATE TRIGGER position_reporting_relationship_integrity
BEFORE INSERT OR UPDATE ON sw_police.position_reporting_relationship
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_post_reporting_conflict();

WITH chief AS (
  SELECT p.post_id
  FROM sw_police.authorised_post p
  JOIN sw_police.position_definition d USING(position_id)
  WHERE d.position_code='CHIEF_OF_POLICE'
),
targets AS (
  SELECT p.post_id,p.position_id,p.component_id,d.position_code,
         c.component_type,c.parent_component_id,p.slot_no
  FROM sw_police.authorised_post p
  JOIN sw_police.position_definition d USING(position_id)
  JOIN sw_police.current_organisation_component c ON c.component_id=p.component_id
),
supervisors AS (
  SELECT t.post_id AS subordinate_post_id,
    CASE
      WHEN t.position_code='CHIEF_OF_POLICE' THEN NULL
      WHEN t.position_code IN ('DEPUTY_CHIEF','ASSISTANT_CHIEF','COMMANDER')
        THEN (SELECT post_id FROM chief)
      WHEN t.position_code='DIVISION_DIRECTOR' THEN (
        SELECT p.post_id FROM sw_police.authorised_post p
        JOIN sw_police.position_definition d USING(position_id)
        WHERE d.position_code='COMMANDER' AND p.component_id=t.parent_component_id
        ORDER BY p.slot_no,p.post_id LIMIT 1
      )
      WHEN t.position_code='BRANCH_HEAD' THEN (
        SELECT p.post_id FROM sw_police.authorised_post p
        JOIN sw_police.position_definition d USING(position_id)
        WHERE d.position_code='DIVISION_DIRECTOR' AND p.component_id=t.parent_component_id
        ORDER BY p.slot_no,p.post_id LIMIT 1
      )
      WHEN t.position_code='UNIT_SUPERVISOR' THEN coalesce(
        (SELECT p.post_id FROM sw_police.authorised_post p
         JOIN sw_police.position_definition d USING(position_id)
         WHERE d.position_code='BRANCH_HEAD' AND p.component_id=t.component_id
         ORDER BY p.slot_no,p.post_id LIMIT 1),
        (SELECT p.post_id FROM sw_police.authorised_post p
         JOIN sw_police.position_definition d USING(position_id)
         WHERE d.position_code='DIVISION_DIRECTOR' AND p.component_id=t.parent_component_id
         ORDER BY p.slot_no,p.post_id LIMIT 1)
      )
      WHEN t.component_type='unit' THEN coalesce(
        (SELECT p.post_id FROM sw_police.authorised_post p
         JOIN sw_police.position_definition d USING(position_id)
         WHERE d.position_code='UNIT_SUPERVISOR' AND p.component_id=t.component_id
         ORDER BY p.slot_no,p.post_id LIMIT 1),
        (SELECT p.post_id FROM sw_police.authorised_post p
         JOIN sw_police.position_definition d USING(position_id)
         WHERE d.position_code='BRANCH_HEAD' AND p.component_id=t.component_id
         ORDER BY p.slot_no,p.post_id LIMIT 1),
        (SELECT p.post_id FROM sw_police.authorised_post p
         JOIN sw_police.position_definition d USING(position_id)
         WHERE d.position_code='DIVISION_DIRECTOR' AND p.component_id=t.parent_component_id
         ORDER BY p.slot_no,p.post_id LIMIT 1)
      )
      ELSE (SELECT post_id FROM chief)
    END AS supervisor_post_id
  FROM targets t
)
INSERT INTO sw_police.position_reporting_relationship(
  relationship_id,subordinate_post_id,supervisor_post_id,relationship_type,
  effective_from_tick,relationship_scope,authority_ref,actor_ref,reason,source_ref
)
SELECT 'SWPS-POST-REL-'||s.subordinate_post_id,s.subordinate_post_id,s.supervisor_post_id,
       'direct_line_management',0,'COMPONENT','SWPS-ORG-V1','system:structure-seed',
       'Initial authorised-post line-management hierarchy','BP05:initial-post-reporting'
FROM supervisors s
WHERE s.supervisor_post_id IS NOT NULL
  AND s.supervisor_post_id<>s.subordinate_post_id;

COMMIT;
