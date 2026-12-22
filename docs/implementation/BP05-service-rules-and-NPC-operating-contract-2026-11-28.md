# BP05 — Police Service Rules and NPC Operating Contract

**Project:** Saltwater  
**Blueprint:** BP05 — Police Architecture  
**Status:** Binding user-directed canon  
**Applies to:** BP05, BP06, BP07 and BP32  
**Implementation location:** GitHub `main`; production Neon unchanged

## Player and character-control model

- There is exactly one human player: the user. The user may participate through a police character or another supported character.
- Character control is independent of a person's employment and eligibility. The user's police character may be directly player-controlled or may operate autonomously as an NPC when the user chooses that mode.
- All other people are NPCs. NPCs perform ordinary police and institutional activity autonomously.
- A user-associated police character is not excluded from NPC systems or privileged by player association. The same service record, substantive-rank rules, service-year cohort, top-three shortlist, interview assessment, appointment checks and retirement rules apply whether the character is player-controlled or NPC-controlled.
- Routine NPC staffing, appointments, succession, recruitment administration and Chief selection do not require user approval.
- A player-controlled Chief personally chooses whether to accept or reject the five-year renewal offer. An NPC-controlled Chief makes that decision through the simulation's NPC decision system.
- Do not create artificial challenges, approval gates or unnecessary administrative complexity. Ask the player only when a genuine player-controlled character decision is required.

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

The Chief of Police is an office selected by this ordered procedure. Any eligible officer may be considered, including a user-associated character; player-control mode does not alter the procedure:

1. Check active, serving officers in the 35th service-year cohort.
2. If empty, check the 34th cohort, then 33rd, 32nd, 31st and 30th, in that order.
3. Stop at the first cohort containing eligible serving officers.
4. From that cohort, shortlist the **three highest substantive-ranked officers**, ordered by the canonical BP05 rank order. Performance scores must never displace a higher-ranked officer from the shortlist.
5. Interview the shortlisted officers using six equally weighted dimensions: leadership and command; operational performance; integrity and professional conduct; decision-making; staff development and welfare; strategic and administrative performance. If fewer than three officers are available in the selected cohort, interview all available candidates. Do not supplement from a lower cohort.
6. Appoint the strongest interview performer. Resolve an interview-score tie by higher substantive rank, then stable personnel identity.
7. If no eligible serving officer exists in any cohort from the 35th through 30th service year, appoint the highest-ranked serving officer. If tied at that rank, use stable personnel identity.

The 35th service-year cohort means officers in their final service year before the mandatory retirement transition on completion of 35 years. The Chief selection process does not change the retirement date. BP05 owns this selection rule; BP06/BP07 supply service and substantive-rank records plus the interview assessments and the command appointment is recorded against the existing Chief of Police post.

## Police Chief tenure and renewal

- Every substantive Chief appointment lasts **five years**.
- On the final day of the term, the incumbent Chief is offered another renewable five-year term. A player-controlled incumbent chooses; an NPC-controlled incumbent decides through the NPC decision system.
- Acceptance starts the next five-year term immediately after the current term, with no gap or overlap.
- Rejection ends the incumbent's Chief appointment at the term boundary; the post becomes vacant and the normal BP05 selection process chooses the next Chief.
- The offer and accept/reject decision recur at the end of each accepted five-year term. There is no fixed renewal limit.
- Renewal is an in-world character decision, not a player approval of an NPC. The user is prompted only when controlling the incumbent Chief; otherwise the NPC decision system resolves it.
- The 35-year compulsory retirement rule always takes precedence. A five-year Chief term or renewal cannot extend police service beyond the 35-year retirement boundary; an earlier retirement or terminal service event ends the appointment.
- Term boundaries and renewal events use BP37's active temporal calendar and are recorded as effective-dated, attributable events. No fixed tick/year conversion is assumed.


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
- Each Chief term is five years; a renewable five-year offer is made on its final day, and the incumbent accepts or rejects according to character-control mode.
- Acceptance creates a consecutive term; rejection triggers the ordinary Chief selection process.
- Chief renewal never extends service beyond 35 years.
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

The selector is simulation decision logic; the selected officer may be player-controlled or NPC-controlled without changing the selection rules. A PostgreSQL candidate/assessment snapshot adapter and BP07 verified service-year bridge are now present, and interview assessments have an append-only persistence schema. The selection result still lacks a controlled writer that persists the Chief appointment and its five-year term, plus the term-end offer/accept/reject and renewal/vacancy lifecycle.
