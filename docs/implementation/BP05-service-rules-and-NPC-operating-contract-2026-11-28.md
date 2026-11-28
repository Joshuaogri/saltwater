# BP05 — Police Service Rules and NPC Operating Contract

**Project:** Saltwater  
**Blueprint:** BP05 — Police Architecture  
**Status:** Binding user-directed canon  
**Applies to:** BP05, BP06, BP07 and BP32  
**Implementation location:** GitHub `main`; production Neon unchanged

## Player model

- There is exactly one player: the user.
- Every other person is an NPC, including every police officer, recruit, commander, civilian employee and Police Chief.
- NPCs perform ordinary police and institutional activity autonomously.
- Routine NPC staffing, appointments, succession, recruitment administration and Chief selection do not require user approval.
- Do not create artificial challenges, approval gates or unnecessary administrative complexity. Ask the player only when a genuine player-controlled decision is required.

## Police service and retirement

- Compulsory retirement occurs on completion of **35 years of police service**.
- This applies to every police officer, regardless of rank, command position or appointment, including the Police Chief.
- A Chief appointment does not extend service or create a retirement exemption.
- BP06 owns the authoritative police service-start date and service history. BP07 calculates career/service-year progression and applies the retirement transition.
- Retirement must happen once, on the exact 35-year service anniversary; it must not be triggered early or delayed by a title, promotion, leave, absence or command appointment.

## Academy admission age

- Maximum age at academy admission: **35 years inclusive**.
- An applicant aged 35 on the admission date may join.
- An applicant older than 35 on the admission date must be rejected.
- Calculate age from the canonical date of birth and admission date; do not use rounded age or a later training completion date.
- BP32 owns academy admission and must enforce this rule at the admission boundary.

## Police Chief selection

The Chief of Police is an NPC office selected by this ordered procedure:

1. Check active, serving officers in the 35th service-year cohort.
2. If empty, check the 34th cohort, then 33rd, 32nd, 31st and 30th, in that order.
3. Stop at the first cohort containing eligible serving officers.
4. From that cohort, shortlist the **three highest substantive-ranked officers**, ordered by the canonical BP05 rank order. Performance scores must never displace a higher-ranked officer from the shortlist.
5. Interview the shortlisted officers using six equally weighted dimensions: leadership and command; operational performance; integrity and professional conduct; decision-making; staff development and welfare; strategic and administrative performance. If fewer than three officers are available in the selected cohort, interview all available candidates. Do not supplement from a lower cohort.
6. Appoint the strongest interview performer. Resolve an interview-score tie by higher substantive rank, then stable personnel identity.
7. If no eligible serving officer exists in any cohort from the 35th through 30th service year, appoint the highest-ranked serving officer. If tied at that rank, use stable personnel identity.

The 35th service-year cohort means officers in their final service year before the mandatory retirement transition on completion of 35 years. The Chief selection process does not change the retirement date. BP05 owns this selection rule; BP06/BP07 supply service and substantive-rank records plus the interview assessments and the command appointment is recorded against the existing Chief of Police post.

## Required boundary tests

- Age 35 admission: allowed.
- Age 36 admission: rejected.
- Retirement immediately before the 35-year anniversary: not yet due.
- Retirement on the 35-year anniversary: due and mandatory.
- Chief cohort fallback: 35 → 34 → 33 → 32 → 31 → 30.
- Empty 35th cohort with candidates in 34th: use 34th, not a mixed pool.
- Fewer than three candidates in the selected cohort: interview all available candidates.
- Candidates in a lower cohort are not added when a higher-priority cohort is non-empty.
- No candidates in all six cohorts: choose the highest-ranked serving officer.
- Chief appointment never postpones retirement.
- All non-player personnel remain NPCs and ordinary NPC decisions proceed without player approval.

## Implementation ownership

| Rule | Authoritative owner |
|---|---|
| Police organisational structure and Chief selection procedure | BP05 |
| Police person identity, service-start date and service history | BP06 |
| Service-year calculation, career history and compulsory retirement | BP07 |
| Academy admission and age check | BP32 |

This addendum records policy and ownership. It does not claim that the BP06/BP07/BP32 runtime enforcement has already been implemented or tested. No production Neon write is authorised or performed by this document.


## BP05 Police Chief selection runtime

The pure decision module is `runtime/police_chief_selection.py`. It accepts a caller-supplied, consistent snapshot of serving officers and their BP06/BP07 service-year and substantive-rank records, plus interview assessments for shortlisted officers. It returns the selected candidate, selected cohort, shortlist and interview-score ordering. It does not write to the database or appoint anyone by itself.

The six interview dimensions are equally weighted on a 0–100 scale: leadership and command; operational performance; integrity and professional conduct; decision-making; staff development and welfare; strategic and administrative performance. Equal weighting is explicit so no hidden weighting is introduced. The three-person shortlist is selected strictly by substantive rank, never by performance. The six interview dimensions determine the appointment from that shortlist. Substantive rank and stable identity resolve interview ties reproducibly.

The selector is NPC decision logic. It is not yet connected to an authoritative database snapshot or to the Chief post appointment writer. BP06/BP07 data integration and persistent appointment are separate remaining steps.
