# BP32 Expanded Academy — Acceptance Evidence

**Project:** Saltwater  
**Blueprint:** BP32 — Training and Development / Saltwater Police Academy  
**Branch:** `main`  
**Commit:** `4764f1bcdeb4e55d679373e557e76b8ef8862b16`  
**GitHub Actions run:** [48598029124](https://github.com/Joshuaogri/saltwater/actions/runs/48598029124)  
**Result:** PASS

## Verification

The 14 scenario tests in test_bp32_acceptance.py map to the ten official BP32-AT criteria; they are not a new or expanded criterion catalogue.

- Python compile step: PASS.
- BP32 focused domain, player-interface, Academy catalogue, Recruit School, programme and formal acceptance suites: PASS.
- Total: **55 tests passed** in 0.078 seconds.
- Formal acceptance: **BP32-AT-01 through BP32-AT-10 — 10/10 PASS**. Fourteen additional scenario-level checks supplement the ten official criteria; they do not add acceptance criteria.

## Verified scope

1. Academy institution and all 14 schools/offices.
2. Recruit intake and 24 mandatory modules.
3. Twelve-month Recruit School plan: six Academy months and six supervised field months, seven practical gates, authorised graduation and BP07 handoff reference.
4. Catalogue enrolment using the existing shared BP32 training engine.
5. Mandatory recurrent learning across all ranks, including Chief, with due, overdue, booked, remedial, deferred and renewed states.
6. Supervisory Development School and Command College course pathways.
7. Five-level Intelligence College progression.
8. Investigations, Forensic, Traffic, Public Order and Specialist Operations schools.
9. Five-level Aviation and Flight School pathway.
10. Elective/advanced course credits and learner transcript.
11. Operation-linked individual honours referrals.
12. Individual contribution and award-criteria assessment; unsuccessful nominations cannot be issued.
13. Authorised decoration issue with individual citation and Academy notification.
14. NPC Director staff, timetables, monthly cycle and representative NPC learners progressing through the same course, attendance, assessment and qualification engine.

## Official BP32-AT criterion mapping

| Official criterion | Implemented coverage | Verification |
|---|---|---|
| BP32-AT-01 Catalogue | 210 versioned course refs; school ownership; stable competency refs; prerequisites; assessment rubrics and pass marks | Catalogue and metadata regression tests |
| BP32-AT-02 Eligibility | Recruit age 18–35 and zero-service gate; serving-officer service minimum; cadre and authority checks; course-level prerequisites | Eligibility and pathway tests |
| BP32-AT-03 Enrolment and attendance | Enrolment, attended/missed attendance, completion, withdrawal, actor and simulation-tick history | Shared-engine and withdrawal tests |
| BP32-AT-04 Assessment | Written/practical/observed assessment metadata, rubric refs, pass marks, assessor and evidence refs; scored simulator practicals | Assessment, practical and NPC assessment tests |
| BP32-AT-05 Qualification governance | Authorised award and expiry, suspension, reinstatement and revocation with evidence and reason | Qualification lifecycle tests |
| BP32-AT-06 Personnel links | BP06 qualification-register and BP08 authorised-post eligibility handoff refs; no automatic posting or invented unit assignment | Handoff creation and recovery tests |
| BP32-AT-07 Remediation and appeal | Failed/deferred course retake as a new record; appeal filing and UPHOLD/REASSESS/OVERTURN decisions preserve original result history | Remedial and appeal tests |
| BP32-AT-08 Delivery resources | Registered NPC instructor, course capacity, facility and equipment validation before enrolment | Resource metadata, timetable and capacity tests |
| BP32-AT-09 NPC learning | NPC learners receive eligibility records and use the same enrolment, attendance, assessment, evidence and award engine; failed work is retried | NPC Director cycle and remedial tests |
| BP32-AT-10 Persistence and evidence | BP32 course, learner, eligibility, recruit-cohort and NPC-cycle snapshots use the BP38 RecordStore interface and restore into a new game interface | BP38 recovery integration test; Postgres adapter remains available through the same injected interface |

## Academy catalogue totals

- **210 courses** across 14 schools/offices.
- **15 cadres**.
- Five course levels: Foundation, Practitioner, Advanced, Specialist and Leadership.
- Mandatory core, mandatory recurrent, leadership, specialist and elective categories.
- **100 range-simulator scenarios**.
- **100 drone-simulator scenarios**.
- 13 representative NPC learners in the monthly NPC Director training cycle.

## Scope boundaries

Training courses and learner snapshots are written through the existing BP38 record-store interface. The runtime defaults to the in-memory reference adapter; an existing BP38 PostgresRecordStore can be injected for durable game saves. No production Neon connection was used.

The default game runtime uses the in-memory BP38 reference adapter. The same interface accepts the existing BP38 PostgresRecordStore for durable saves and restores; the BP32 recovery test reuses the same record-store contract across a new game interface, while BP38's disposable-Postgres tests validate the Postgres adapter. No production Neon writes, migrations, imports or seeds were performed. No Vercel deployment was used; BP32 creates no second database. The BP07 handoff is a recorded reference
for the existing career process, not a duplicate promotion or personnel decision.

**Conclusion:** The approved BP32 Academy scope and all ten official BP32-AT acceptance
criteria are implemented and verified. BP32 may be recorded COMPLETE.
