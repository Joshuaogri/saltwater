# BP32 Expanded Academy — Acceptance Evidence

**Project:** Saltwater  
**Blueprint:** BP32 — Training and Development / Saltwater Police Academy  
**Branch:** \`main\`  
**Commit:** \`0ef2e2359c44262918fe25b47a6a841de91f7a43\`  
**GitHub Actions run:** [48592671251](https://github.com/Joshuaogri/saltwater/actions/runs/48592671251)  
**Result:** PASS

## Verification

- Python compile step: PASS.
- BP32 focused domain, player-interface, Academy catalogue, Recruit School, programme and formal acceptance suites: PASS.
- Total: **51 tests passed** in 0.027 seconds.
- Formal acceptance: **ACA-01 through ACA-14 — 14/14 PASS**.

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

## Academy catalogue totals

- **210 courses** across 14 schools/offices.
- **15 cadres**.
- Five course levels: Foundation, Practitioner, Advanced, Specialist and Leadership.
- Mandatory core, mandatory recurrent, leadership, specialist and elective categories.
- **100 range-simulator scenarios**.
- **100 drone-simulator scenarios**.
- 13 representative NPC learners in the monthly NPC Director training cycle.

## Scope boundaries

BP32 records remain in-session in the existing game runtime. No production Neon writes,
migrations, imports or seeds were performed. No Vercel deployment was used. Durable
restart persistence remains owned by the existing BP38/BP39 persistence work; the
Academy does not create a second database. The BP07 handoff is a recorded reference
for the existing career process, not a duplicate promotion or personnel decision.

**Conclusion:** The approved BP32 Academy scope and all 14 formal ACA acceptance
criteria are implemented and verified. BP32 may be recorded COMPLETE.
