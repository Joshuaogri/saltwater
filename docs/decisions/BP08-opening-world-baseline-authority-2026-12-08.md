# BP08 opening-world baseline authority — 2026-12-08

**Status:** Approved fictional opening baseline, by the player's explicit instruction in the Saltwater project conversation: “create the missing initial conditions rather than leave the simulation permanently blocked” and “then do and complete”.

**Scope:** This decision supersedes the earlier BP08 policy decision's explicit non-action that no opening rank allocations, qualification definitions/awards, roster or geographic assignments may be created. It authorises those items as *fictional opening-state facts* for the one-time world initialisation only. It does not authorise a Neon production write or change the 500-person population, 480-post establishment, or one-city jurisdiction.

## 1. Opening personnel allocation

The opening police cohort remains exactly 500 NPCs: 418 sworn and 82 civilian.

- The 20-person sworn reserve remains unposted and unavailable for operational roster coverage.
- The other 198 sworn NPCs currently labelled progression pool are to be allocated to the 198 currently vacant authorised unit posts during opening initialisation.
- The 82 civilian appointments and 200 existing sworn appointments are preserved.
- The target opening result is 480 filled authorised unit posts, 20 unposted sworn reserves, no duplicate post occupancy, and no duplicate primary posting.
- Assignment is deterministic, reproducible, and based on the authorised post's actual eligibility requirements, not candidate sequence or personal attributes.

## 2. Opening substantive rank baseline

The earlier “all 418 sworn start as Constable” rule is superseded for opening initialisation. It is replaced by the following rule:

- Each sworn NPC receives the lowest substantive rank that satisfies the minimum rank requirement of the authorised opening post to which that NPC is allocated.
- The rank is effective at opening tick 0 and is recorded as an initial substantive appointment, not a promotion, career progression event, or reward earned during play.
- Where several candidates can fill a post, use the existing deterministic allocation lottery and stable candidate references.
- No NPC receives a rank higher than the post requires merely for prestige or to fill an executive vacancy.
- The 20 reserve officers remain at Constable unless an approved reserve post requires otherwise; no reserve is silently treated as command cover.
- BP05 remains authoritative for rank catalogue, post eligibility, command authority and substantive appointment records. The opening seed must use BP05/BP07 writers and must fail if the post/rank catalogue cannot support the proposed assignment.

## 3. Opening qualification baseline

Opening credentials are fictional prior-to-game-start training outcomes, not qualifications earned through gameplay. They must be defined and awarded through BP30/BP32 authority and published to BP06 using the existing controlled writers.

The opening qualification set is limited to requirements needed by the existing authorised posts:

1. **Investigative Practice — Foundation (SWPS-QUAL-INVESTIGATIVE-PRACTICE):** initial credential for the 48 authorised Investigator posts. It covers lawful investigative practice, evidence continuity, interview planning, disclosure duties, case recording and supervisory referral. It does not grant specialist forensic, covert, firearms, digital-forensics or other unlisted powers.
2. **Safeguarding and Custody Practice — Foundation:** initial credential for the 40 existing mixed Safeguarding/Training/Custody posts. It covers safeguarding referral, detainee welfare, custody record integrity, risk escalation, and training-support boundaries. It does not itself grant custody authorisation or trainer assessor authority where BP05/BP32 specifies an additional requirement.
3. Any further qualification requirement already explicitly defined by an authorised post must be satisfied only by its corresponding opening credential and only within its stated scope. No blanket qualification is inferred from unit membership or job title.

All 88 opening credentials must have a versioned definition, a BP30 approval decision, a named fictional issuer, an opening-baseline evidence reference, an effective tick of 0, and a BP32 award published to BP06. The record must clearly identify its provenance as `opening_baseline`, not a gameplay assessment. If the current BP32 award writer prevents tick-zero awards before player activation, the bootstrap may use a separately controlled one-time opening-import path with the same BP30 approval, immutable ledger, recipient, scope and audit checks; it must not weaken ordinary gameplay award controls.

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
- opening staffing reconciles to 480 authorised posts + 20 unposted reserves;
- opening roster and geographic responsibility assignments are complete, versioned, authorised and reproducible.

## 7. Authority and limits

This is an explicit player-approved fictional simulation baseline. It is not a claim about real-world qualifications, real people, legal police powers or historical training. BP05, BP06, BP07, BP09, BP12, BP15, BP30, BP32, BP33 and BP37 retain their domain ownership. Normal gameplay qualification, promotion, command, attendance and deployment controls remain unchanged after tick 0.

**Production boundary:** This decision authorises repository design, deterministic seed data and disposable PostgreSQL tests only. It does not authorise uploading, importing, migrating or writing any data to production Neon.