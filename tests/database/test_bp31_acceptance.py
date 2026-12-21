from __future__ import annotations
import os
import psycopg

def main():
 dsn=os.environ["DATABASE_URL"]
 with psycopg.connect(dsn) as c:
  with c.transaction():
   original=c.execute("SELECT state,player_present,bootstrap_open,world_tick FROM sw_runtime.state WHERE singleton=1").fetchone()
   c.execute("SET ROLE sw_runtime_owner")
   c.execute("UPDATE sw_runtime.state SET state=2,player_present=true,bootstrap_open=false,world_tick=0 WHERE singleton=1")
   c.execute("RESET ROLE")
   c.execute("SET ROLE sw_game_command")
   matter=c.execute("""SELECT sw_professional_standards.record_matter(
    'PS-M-001','public_complaint','public_text',2,1,
    'A detailed public complaint account for the disposable professional standards test.',
    'BP31:TEST:MATTER:001')""").fetchone()[0]
   allegation=c.execute("""SELECT sw_professional_standards.record_allegation(
    'PS-A-001',%s,3,'MISCONDUCT','A sufficiently detailed allegation summary for test coverage.',
    1,'BP31:TEST:ALLEGATION:001')""",(matter,)).fetchone()[0]
   assignment=c.execute("""SELECT sw_professional_standards.assign_investigator(
    'PS-I-001',%s,4,5,'BP32:TEST-COMPETENCE','BP30:TEST-AUTHORITY',
    'An independent screener reviewed all participants and known conflicts.',
    'BP31:TEST:ASSIGNMENT:001')""",(matter,)).fetchone()[0]
   finding=c.execute("""SELECT sw_professional_standards.record_final_finding(
    'PS-F-001',%s,6,'BP30:TEST-AUTHORITY','BP31:TEST-STANDARD',
    'The allegation and the available facts were determined individually.',
    '["evidence:supporting:1"]'::jsonb,'["evidence:contradicting:1"]'::jsonb,
    'The reliability assessment compares the supporting and contradicting sources.',
    '["accepted fact"]'::jsonb,'["rejected fact"]'::jsonb,'[]'::jsonb,
    'The reasoned outcome follows from the evidence balance and the applicable standard.',
    'not_substantiated','Independent internal review route','BP31:TEST:FINDING:001')""",(allegation,)).fetchone()[0]
   assert (matter,allegation,assignment,finding)==('PS-M-001','PS-A-001','PS-I-001','PS-F-001')
   c.execute("RESET ROLE")
   c.execute("SET ROLE sw_police_career_owner")
   downstream=c.execute("SELECT matter_id,allegation_id,subject_person_id,finding_id,outcome FROM sw_professional_standards.bp31_downstream_finding_reference").fetchall()
   assert downstream==[('PS-M-001','PS-A-001',3,'PS-F-001','not_substantiated')],downstream
   try:
    with c.transaction(): c.execute("SELECT count(*) FROM sw_professional_standards.matter").fetchone()
   except psycopg.Error: pass
   else: raise AssertionError("BP07 career owner can directly read BP31 matter table")
   c.execute("RESET ROLE")
   c.execute("SET ROLE sw_game_readonly")
   assert c.execute("SELECT count(*) FROM sw_professional_standards.bp31_downstream_finding_reference").fetchone()[0]==1
   try:
    with c.transaction(): c.execute("SELECT count(*) FROM sw_professional_standards.matter").fetchone()
   except psycopg.Error: pass
   else: raise AssertionError("read-only role can directly read BP31 matter table")
   c.execute("RESET ROLE")
   c.execute("SET ROLE sw_police_personnel_owner")
   supervisor=c.execute("SELECT personnel_id FROM sw_police.personnel WHERE person_id=7").fetchone()[0]
   supervisee=c.execute("SELECT personnel_id FROM sw_police.personnel WHERE person_id=8").fetchone()[0]
   c.execute("""INSERT INTO sw_police.personnel_supervision_link(
    supervision_link_id,supervisor_personnel_id,supervisee_personnel_id,
    relationship_type,effective_from_tick,effective_to_tick,authority_source,
    authorised_by_ref,source_ref
   ) VALUES (gen_random_uuid(),%s,%s,'direct_supervisor',0,NULL,
    'BP06:TEST','BP06:TEST-AUTHORITY','BP31:TEST:SUPERVISION:001')""",(supervisor,supervisee))
   c.execute("RESET ROLE")
   c.execute("SET ROLE sw_game_command")
   matter2=c.execute("""SELECT sw_professional_standards.record_matter(
    'PS-M-002','internal_referral','internal_referral',10,11,
    'A separate internal referral for testing the supervision conflict screen.',
    'BP31:TEST:MATTER:002')""").fetchone()[0]
   allegation2=c.execute("""SELECT sw_professional_standards.record_allegation(
    'PS-A-002',%s,8,'CONFLICT_TEST','A second allegation involving a supervised subject.',
    11,'BP31:TEST:ALLEGATION:002')""",(matter2,)).fetchone()[0]
   try:
    with c.transaction():
     c.execute("""SELECT sw_professional_standards.assign_investigator(
      'PS-I-002',%s,7,9,'BP32:TEST-COMPETENCE','BP30:TEST-AUTHORITY',
      'The independent screener checked known supervision relationships.',
      'BP31:TEST:ASSIGNMENT:002')""",(matter2,)).fetchone()
   except psycopg.Error: pass
   else: raise AssertionError("BP31 assigned an investigator with an active supervision conflict")
   c.execute("RESET ROLE")
   c.execute("SET ROLE sw_professional_standards_owner")
   try:
    with c.transaction():
     c.execute("UPDATE sw_professional_standards.final_finding SET rationale='tampered' WHERE finding_id='PS-F-001'")
   except psycopg.Error: pass
   else: raise AssertionError("BP31 final finding accepted mutation")
   c.execute("RESET ROLE")
   c.execute("SET ROLE sw_runtime_owner")
   c.execute("UPDATE sw_runtime.state SET state=%s,player_present=%s,bootstrap_open=%s,world_tick=%s WHERE singleton=1",original)
   c.execute("RESET ROLE")
 with psycopg.connect(dsn) as c:
  with c.transaction():
   c.execute("SET TRANSACTION READ ONLY")
   row=c.execute("""SELECT
    (SELECT count(*) FROM sw_professional_standards.matter),
    (SELECT count(*) FROM sw_professional_standards.allegation),
    (SELECT count(*) FROM sw_professional_standards.investigator_assignment),
    (SELECT count(*) FROM sw_professional_standards.final_finding),
    (SELECT count(*) FROM sw_professional_standards.bp31_downstream_finding_reference),
    (SELECT state::text||':'||player_present::text||':'||bootstrap_open::text||':'||world_tick::text FROM sw_runtime.state WHERE singleton=1)""").fetchone()
   assert row==(2,2,1,1,1,'0:false:true:0'),row
 print("BP31 PASS: matter/allegation intake, investigator assignment, reasoned finding, downstream read, supervision conflict rejection, immutable records and runtime restoration.")
if __name__=="__main__": main()
