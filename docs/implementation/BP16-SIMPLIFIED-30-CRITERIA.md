# BP16 simplified active acceptance — 30 requirements

**Approval:** User-directed scope reduction for Saltwater. The user is the sole player; all other people and roles are fictional NPCs managed by the NPC Director.

**Active gate:** 30 integrated requirements, maximum 40. The original INV-AT-001–120 IDs remain as a historical traceability crosswalk, not 120 separate player-facing workflows or separate release gates.

## Operating rule

- The player controls only the player character and decisions explicitly reserved to the player.
- The NPC Director handles routine NPC staffing, assignment, task creation, task execution, progress, specialist requests, handovers and routine reporting.
- NPCs do not need player approval for routine administration. The Director checks active status, relevant role/capability, authority, source access and whether simulation time is running.
- Existing owner blueprints remain authoritative. BP16 links to their records; it does not recreate their systems.
- Player-facing output is text-first, neutral and limited to what the player character is entitled to know.
- No hidden culprit/solution information is exposed before the exact player reveal trigger.
- No production Neon writes are included in acceptance.

## Active acceptance requirements

| ID | Simplified requirement | Historical IDs |
|---|---|---|
| BP16-S01 | Investigations are linked to valid BP15 cases and preserve one clear owner and history. | 001–003 |
| BP16-S02 | Investigation status, closure, reopening and case changes preserve their history and owner boundaries. | 004–006 |
| BP16-S03 | Unresolved work, transfer and handover survive closure/reopen without losing ownership or source links. | 007–010 |
| BP16-S04 | Leads have stable references, honest uncertainty and no invented identities. | 011–015 |
| BP16-S05 | Leads retain exculpatory, contradictory and original-source information without becoming evidence by relabelling. | 016–020 |
| BP16-S06 | Source corrections and anonymous intelligence retain original versions, handling and limitations; the player can see a concise correction notice. | 021–024 |
| BP16-S07 | Competing hypotheses and their supporting/contrary sources remain distinct and historically retrievable. | 025–029 |
| BP16-S08 | Material decisions retain decision-maker, reason, authority and the source versions considered; NPC decisions require valid authority. | 030–035 |
| BP16-S09 | Each task has one accountable NPC owner at a time; reassignment preserves history. | 036–040 |
| BP16-S10 | Task dependencies, concurrent work, completion outcomes and retries behave consistently. | 041–045 |
| BP16-S11 | Specialist requests and responses are recorded honestly; unanswered, refused, partial and unavailable results are not false success. | 046–050 |
| BP16-S12 | Interview requests and interview records remain BP19-owned; BP16 only displays authorised owner responses. | 051–052 |
| BP16-S13 | Surveillance requests respect BP20 limits; lack of coverage is reported as unknown, not proof of absence. | 053–054 |
| BP16-S14 | Intelligence, scenes, exhibits and forensic results remain owned by BP21–BP24 and cannot be silently rewritten by BP16. | 055–060 |
| BP16-S15 | Legal referrals and court outcomes remain with BP25/BP28; BP16 records the referral and does not exercise legal powers. | 061, 063, 065 |
| BP16-S16 | NPC knowledge is limited to observed, received, derived or authorised information; team sharing requires a recorded handover. | 066–068 |
| BP16-S17 | The player receives neutral records and makes player-character decisions; NPC routines do not create unsolicited player instructions. | 069–070, 078 |
| BP16-S18 | Hidden truth is disclosed only by the exact player trigger; NPCs and output channels cannot bypass the reveal gate. | 071–075, 077 |
| BP16-S19 | Routine NPC work freezes when the simulation is paused or the player is outside the active simulation; resume does not catch up wall-clock time. | 079–082 |
| BP16-S20 | Investigation locations use Saltwater IDs or clearly labelled off-map context; person identity links remain BP03-owned. | 083–086 |
| BP16-S21 | Material actions and corrections retain actor, simulation time, reason, source links and audit history. | 090–091 |
| BP16-S22 | Restricted source reads and reviewer access use the same BP42 permission checks. | 092, 114 |
| BP16-S23 | Query, report, notification and export output use the common access/hidden-truth gate; inaccessible records are not confirmed by denial messages. | 093, 101 |
| BP16-S24 | Reports identify author, as-of time, scope, source material, limitations and whether content is original or derived. | 094–095 |
| BP16-S25 | Saves are atomic; retries are idempotent; restore preserves IDs, source links, chronology and handover. | 096–099 |
| BP16-S26 | Investigation registers are paginated and incomplete work is not labelled complete. | 100, 102 |
| BP16-S27 | Optional task deadlines use simulation ticks only and do not expire while paused. | 103 |
| BP16-S28 | Multi-case, shared-source and multi-scene records retain separate ownership and source links. | 106–108 |
| BP16-S29 | Conflicting times, source corrections, withdrawn sources, cumulative-query safeguards and generated-event causation remain traceable in a simple event/chronology record. | 109–111, 115–116 |
| BP16-S30 | Failed dependencies do not create false success; interrupted handovers can be retried; reopened leads retain history; BP43 evidence is reproducible. | 112–113, 118–120 |

## Explicitly outside BP16 scope

These legacy criteria are retained for traceability but are not BP16 completion blockers:

- **INV-AT-062:** BP27 owns the prosecution package and exact handoff contract.
- **INV-AT-064:** BP38 owns civil/public registry provenance.
- **INV-AT-076:** AI-generated summaries are not part of the text-first investigation interface; human-authored neutral reports remain available.
- **INV-AT-087–089 and INV-AT-117:** BP03 owns population admission, police-personnel counting, duplicate identity prevention and population-cap enforcement.
- **INV-AT-104:** Optional visual outputs are not required; text is authoritative.
- **INV-AT-105:** Storage compaction is not required for the current simulation scale; history is retained rather than compacted.

## Typed specialist source references

For BP23 exhibits, `BP23:EXHIBIT-{exhibit_id}` resolves the exact suffix as the BP23-owned exhibit ID. BP16 stores only the typed reference and verified owner version; it does not duplicate or rename the owner record.

## Optional task deadlines

BP16 uses the existing `due_tick` field and a read-only `task_deadline_status` view, displayed in the player investigation view using the canonical game tick and lifecycle. Deadlines are measured only in simulation ticks; paused or absent-player sessions report `PAUSED`, overdue status does not mutate or cancel the task, and no wall-clock scheduler is introduced. The focused deadline regressions and full fast-feedback workflow passed in run 48423925016.

## BP20 surveillance coverage boundary

BP16 now requires both investigation-level and BP20 owner-record BP42 read permission before returning a surveillance coverage assessment. No available coverage and no recorded observation remain explicitly inconclusive; neither is reported as proof of absence. Fast-feedback run 48425386178 and durable PostgreSQL run 48426835038 passed the BP20 coverage and authorised progression regressions.

## BP19 interview display progress

The BP19 owner record is durable and versioned; the player-facing display shows the exact BP19 owner snapshot version, preserves original turns and linked corrections, and reads through BP42. INV-AT-052 and BP16-S12 are now verified PASS.

## Current evidence position

- **109** historical criteria have verified PASS evidence.
- **2** remain PARTIAL against the simplified scope and must not be described as complete.
- The active 30-criterion catalogue stands at **29 PASS and 1 PARTIAL**; BP16 is not release-complete.
- Newly closed groups include canonical BP02 geography and off-map handling (S20), BP03 person promotion and monotonic FULL status (S20), action/source chronology and corrections (S21), common BP42 output access and search non-disclosure (S23), durable handover restore (S25), conflicting/withdrawn-source handling and cumulative-query safeguards (S29), and source-to-decision/report provenance plus causal event replay (S30).
- BP43 reconciliation tests include current-main evidence for all 110 PASS dispositions; 9 historical IDs remain NOT APPLICABLE under the owner boundaries above.
- 0 criteria remain labelled BLOCKED.
- BP16-S27 (simulation-tick task deadlines) remains verified PASS with player-facing pause-safe status.
- BP16-S13 (BP20 authority and coverage limits) remains verified PASS with durable PostgreSQL, BP30 authority and BP42 read evidence.
- The only remaining partial group is C09. C18 passes through the neutral NPC dialogue template gate. C09 awaits an ordered BP08 roster owner schema/reader chain, the BP33 employment/work-rest/leave/attendance foundation required by BP08, production BP42 player-binding v5 and BP03 person-promotion v2 migrations. BP08's 47 recovered SQL proposals and BP33's 10 recovered proposals are source archives, not ordered production chains; the runtime fails closed until owner migrations are reconciled, validated and installed.


## Current evidence status — 2026-12-22

**29/30 integrated requirements PASS; 1/30 remains PARTIAL.** The 120-ID crosswalk currently records **110 PASS, 1 PARTIAL and 9 NOT APPLICABLE**. BP16-C20 passes with all-100 BP02 identity resolution and BP03 promotion integration; C21 and C30 pass with durable authority/source chronology and source-to-report provenance; C23, C25 and C29 pass with common access gating, handover restore and causal event replay. The only remaining partial group is C09 (production BP08/BP42/BP03 owner migrations and seeded full-shift acceptance). BP39 checkpoint persistence is a separate owner feature and not a compact BP16 blocker.

Current remaining partial group: C09 only. C18, C20, C21, C23, C25, C29 and C30 are PASS. C24 is PASS: every report source version is explicitly typed ORIGINAL or SUMMARY, summaries identify their original source, and untyped source versions fail closed. INV-AT-109 is also PASS with durable conflicting-time observations, separate time bases and uncertainty, and no selected winning time. INV-AT-111 is PASS with BP42/BP30-authorised source withdrawal, retained historical references and suppressed dependent lead details. Disposable PostgreSQL run [51105700451](https://github.com/Joshuaogri/saltwater/actions/runs/51105700451) passed the report acceptance tests. No production Neon writes are claimed.
