-- BP31 downstream read grant to BP07 career eligibility owner.
BEGIN;
GRANT USAGE ON SCHEMA sw_professional_standards TO sw_police_career_owner;
GRANT SELECT ON sw_professional_standards.bp31_downstream_finding_reference
  TO sw_police_career_owner;
COMMIT;
