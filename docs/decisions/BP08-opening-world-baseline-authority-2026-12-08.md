# BP08 opening-world baseline authority — 2026-12-08

**Status:** Approved fictional opening baseline, by the player's explicit instruction in the Saltwater project conversation: “create the missing initial conditions rather than leave the simulation permanently blocked” and “then do and complete”.

**Scope:** This decision supersedes the earlier BP08 policy decision's explicit non-action that no opening rank allocations, qualification definitions/awards, roster or geographic assignments may be created. It authorises those items as *fictional opening-state facts* for the one-time world initialisation only. It does not authorise a Neon production write or change the 500-person population, 480-post establishment, or one-city jurisdiction.

## 1. Opening personnel allocation

The opening police cohort remains exactly 500 NPCs: 418 sworn and 82 civilian.

- The 20-person sworn reserve remains unposted and unavailable for operational roster coverage.
- Of the 198 sworn NPCs currently labelled progression pool, 88 are assigned to the 48 Investigator and 40 mixed Safeguarding/Training/Custody posts after the four opening foundation credentials are defined and awarded; the remaining 110 stay unposted because their authorised posts require substantive rank above Constable.
- The 82 civilian appointments and 200 existing sworn appointments are preserved.
- The target opening result is 480 filled authorised unit posts, 20 unposted sworn reserves, no duplicate post occupancy, and no duplicate primary posting.
- Assignment is deterministic, reproducible, and based on the authorised post's actual eligibility requirements, not candidate sequence or personal attributes.

## 2. Opening substantive rank baseline

The established opening rule that all 418 sworn NPCs start at substantive Constable is preserved without exception. This opening baseline does not create any higher substantive ranks, acting ranks, command authority or promotions. Posts whose minimum rank exceeds Constable remain vacant at tick 0; the 110 such authorised posts are not filled by rank inflation or temporary acting appointments. The 20 reserves remain Constables and unposted. BP05/BP07 remain authoritative for all later rank progression and post eligibility.

## 3. Opening qualification baseline

Opening credentials are fictional prior-to-game-start training outcomes, not qualifications earned through gameplay. They must be defined and awarded through BP30/BP32 authority and published to BP06 using the existing controlled writers.

The opening qualification set is limited to requirements needed by the existing authorised posts:

The opening foundation set has eight versioned credentials:

1. **Patrol Operations — Foundation:** 150 Patrol officers; first response, patrol safety, public contact and task handover.
2. **Traffic Operations — Foundation:** 20 Traffic officers; road safety, traffic enforcement boundaries, collision response and scene preservation.
3. **Port Operations — Foundation:** 15 Port officers; port/facility safety, cargo-interface awareness, maritime boundaries and referral.
4. **Public Order — Foundation:** 15 Public Order officers; crowd safety, communication, de-escalation and supervised event support. It does not confer specialist tactical powers.
5. **Investigative Practice — Foundation (SWPS-QUAL-INVESTIGATIVE-PRACTICE):** 48 Investigator posts; lawful investigative practice, evidence continuity, interview planning, disclosure duties, case recording and supervisory referral; no forensic, covert, firearms or digital-forensics powers.
6. **Safeguarding Practice — Foundation:** 20 Safeguarding Officer posts; safeguarding referral, vulnerability-aware contact, risk escalation and referral boundaries.
7. **Training Delivery — Foundation:** 10 Training Officer posts; supervised instruction, lesson preparation, training records and referral to an authorised assessor; no independent assessor authority.
8. **Custody Practice — Foundation:** 10 Custody Officer posts; detainee welfare, custody record integrity, risk escalation and referral to an authorised custody decision-maker; no independent detention/release authority.

These eight credentials cover 288 opening sworn appointments: 200 operational entry posts plus 88 Investigator/Safeguarding/Training/Custody posts. Each definition requires a BP30 approval decision and named fictional issuer. Each award must carry an opening-baseline evidence reference, effective tick 0 and BP32 award publication to BP06. The four operational credentials also supply the unit capability-qualification references needed for initial deployment readiness. No broader qualification or legal power is inferred. The record must clearly identify its provenance as `opening_baseline`, not a gameplay assessment. If the current BP32 award writer prevents tick-zero awards before player activation, the bootstrap may use a separately controlled one-time opening-import path with the same BP30 approval, immutable ledger, recipient, scope and audit checks; it must not weaken ordinary gameplay award controls.

## 4. Opening command and roster

- BP05's existing authorised command posts and rank minima govern opening command assignments. Fill them using the opening rank baseline above; do not create additional command posts or infer authority from seniority.
- BP08 must publish the opening roster from the existing BP37 temporal configuration, BP05 authority, BP06/BP07 eligibility, BP32 opening credentials and BP33 availability.
- Use three 8-hour shifts only for functions whose approved mandate requires continuous 24-hour cover. Other functions receive explicit non-continuous schedules.
- Roster coverage must be realistic against the 480 authorised posts and the 20 unposted reserve constraint. A post may be occupied while its incumbent is off duty; shift staffing must still satisfy the configured shift minimums.
- A shift that cannot meet its approved minimum is published as a visible shortfall, not silently treated as fully staffed.

## 5. Opening geographic responsibility

- BP02's canonical opening geography v1 is the sole source of area identities and boundaries. No new districts, neighbourhoods, streets or geometry are invented in BP08.
- During opening initialisation, assign each operational area exactly one primary accountable unit. Use the existing unit mandates and canonical BP02 area types: Patrol owns ordinary neighbourhood coverage; Port owns port/facility areas within its mandate; Traffic receives road-network responsibility where BP02 identifies road segments; Public Order is a citywide secondary/support capability unless an explicitly authorised area-specific primary remit exists.
- Other units receive typed secondary/support coverage only where their mandate requires it.
- All assignments carry the exact BP02 boundary version, effective tick 0, approving BP05 authority and immutable source references.
- If an area has no suitable unit or a BP02 identity is unresolved, record a named coverage exception and do not fabricate a canonical area ID. No area is represented as covered merely because a unit is citywide.

## 6. Deployment acceptance

The opening baseline is considered usable only after disposable PostgreSQL acceptance proves:

- positive-path qualified-crew deployment passes personnel, rank, BP32 qualification, command, duty and BP09 resource readiness;
- positive-path case support references an active, allocated, owned BP15 case;
- emergency redeployment references a current BP12 incident, risk/mitigation, displaced-task reassignment and timed review;
- active deployment remains historically valid across a BP02 boundary-version revision and is revalidated or handed over before further tasking;
- unit suspension drains or stands down active deployments;
- unit dissolution succeeds after all deployments, attachments, coverage, filled posts and published rosters are resolved;
- opening staffing reconciles to 370 filled unit posts (288 sworn, including the 88 credentialed foundation appointments, plus 82 civilian), 110 higher-rank vacancies and 20 unposted sworn reserves; all 500 people remain accounted for;
- opening roster and geographic responsibility assignments are complete, versioned, authorised and reproducible.

## 7. Authority and limits

This is an explicit player-approved fictional simulation baseline. It is not a claim about real-world qualifications, real people, legal police powers or historical training. BP05, BP06, BP07, BP09, BP12, BP15, BP30, BP32, BP33 and BP37 retain their domain ownership. Normal gameplay qualification, promotion, command, attendance and deployment controls remain unchanged after tick 0.

**Production boundary:** This decision authorises repository design, deterministic seed data and disposable PostgreSQL tests only. It does not authorise uploading, importing, migrating or writing any data to production Neon.

## Corrective clarification

This decision does **not** override the canonical rule that all 418 sworn NPCs begin as Constables. The opening personnel ledger's 198 progression-pool disposition is refined into 88 qualification-gated opening appointments and 110 rank-gated vacancies. The 110 higher-rank posts remain vacant. No rank is assigned above Constable at tick 0. The 40 mixed posts are split into 20 Safeguarding, 10 Training and 10 Custody posts, each with its own narrowly scoped foundation qualification. This correction is authoritative over the initial draft wording above.


## 8. Explicit approval — temporary opening command delegation

The player subsequently gave explicit approval for the NPC Director to select initial Constables for **temporary, opening-only command delegation**, without changing substantive Constable rank or creating promotions. This approval is limited to the minimum authority required to establish tick-zero opening rosters and assign BP02 geographic responsibilities. The NPC Director selects the eligible NPCs; selection is not a substantive rank appointment.

Implementation constraints:

- Preserve every existing BP05 substantive rank minimum and all 418 Constable ranks.
- Record the delegator, delegate, exact unit/scope, authority codes, effective tick 0, expiry/termination condition, reason and immutable source/idempotency references.
- The delegation must be derived from the valid Chief of Police authority and must not be treated as an ordinary substantive or acting appointment.
- It may authorise only opening roster publication and opening geographic responsibility assignment; it does not authorise ordinary unit command, promotion, discipline, arrest/custody decisions, or operational deployment approval beyond the existing controlled writers.
- The one-time baseline delegation must be explicitly represented in the command-role/authority readers used by the existing BP08 writers, with negative tests proving it cannot be reused outside its scope or after expiry.
- This is a design/repository/disposable-test authorisation only. Production Neon remains untouched.

This approval supersedes the earlier sentence in section 2 that prohibited all tick-zero temporary command delegation, but does not alter the prohibition on substantive rank inflation or higher-rank post occupancy.

## 9. Explicit approval — initial NPC Chief selection and opening service facts

The player explicitly authorised the NPC Director to establish the initial Police Chief using the existing BP05 selection rules and fictional opening service-history facts, while preserving substantive Constable rank for every sworn NPC.

Implementation constraints:

- Select only from the 418 actual opening sworn personnel after BP03 identity, BP06 service engagement, BP07 substantive rank and BP37 temporal records are available and mutually consistent.
- Use each officer's authoritative BP06 service commencement tick as the opening service-history fact. Do not invent pre-opening service, service-credit adjustments, age, date of birth or retirement history. The BP07 service-year projection must use the active BP37 calendar; unresolved or conflicting records fail closed.
- Preserve all 418 substantive Constable ranks. Appointment to the Chief position is a BP05 position appointment and does not itself promote the appointee or change substantive rank. The Chief post's existing BP05 minimum rank remains authoritative.
- Apply the existing BP05 cohort/shortlist/interview rules exactly. If no officer qualifies for the 30–35 service-year interview cohorts, use the existing below-30 fallback; do not fabricate interview scores. Stable personnel identity remains the final deterministic tie-breaker.
- Create the initial Chief appointment and five-year term through a narrowly scoped, attributable, idempotent BP05 opening-initialisation writer. Do not misuse the outgoing-term succession-cycle writer for initial appointment.
- Derive the previously approved tick-zero temporary unit delegations from the resulting valid Chief authority. Delegations remain limited to roster submit/authorise/publish and BP02 geographic responsibility assignment, with exact unit scope and expiry at completion of opening initialisation.
- This authorisation covers repository implementation and disposable PostgreSQL acceptance only. Production Neon remains untouched.
