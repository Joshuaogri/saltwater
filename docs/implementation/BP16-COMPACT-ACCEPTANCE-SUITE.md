# BP16 compact acceptance suite

**Status:** Approved simplified active scope. The 120 original IDs remain as a historical crosswalk, while BP16's active completion gate is reduced to 30 integrated acceptance requirements. No original identifier is deleted or silently marked passed.

## Preservation rules

1. The 57 still-reproducible original baseline PASS criteria remain PASS. INV-AT-099 was reopened from its historical PASS because the BP39 checkpoint-binding SQL and its only durable handover evidence are absent from current `main`; later criterion-specific closures are recorded individually in BP43.
2. Current row-level disposition (2026-12-22): 110 PASS, 1 PARTIAL, 9 NOT APPLICABLE, 0 BLOCKED across the 120 historical IDs. The active gate contains 30 requirements; a grouped requirement passes only when every mapped criterion has current evidence.
3. Every INV-AT-001–120 identifier remains individually traceable to one compact suite and its own outcome.
4. Existing passing tests are reused. A suite adds only the missing assertions for its mapped criteria; it must not duplicate a passing test merely to give it a new name.
5. Integration suites use disposable PostgreSQL where persistence/transaction behaviour is involved. No production Neon writes are part of this work.
6. Hidden-truth protection, player agency, NPC knowledge boundaries, authority/access control, provenance, population limits, and recovery remain mandatory gates.

## Simplified suite catalogue (30 active requirements)

| Suite | Simplified integrated acceptance requirement | Active historical IDs |
|---|---|---|
| BP16-C01 | Investigations are linked to valid BP15 cases and preserve one clear owner and history. | 001–003 |
| BP16-C02 | Investigation status, closure, reopening and case changes preserve their history and owner boundaries. | 004–006 |
| BP16-C03 | Unresolved work, transfer and handover survive closure/reopen without losing ownership or source links. | 007–010 |
| BP16-C04 | Leads have stable references, honest uncertainty and no invented identities. | 011–015 |
| BP16-C05 | Leads retain exculpatory, contradictory and original-source information without becoming evidence by relabelling. | 016–020 |
| BP16-C06 | Source corrections and anonymous intelligence retain original versions, handling and limitations; the player can see a concise correction notice. | 021–024 |
| BP16-C07 | Competing hypotheses and their supporting/contrary sources remain distinct and historically retrievable. | 025–029 |
| BP16-C08 | Material decisions retain decision-maker, reason, authority and the source versions considered; NPC decisions require valid authority. | 030–035 |
| BP16-C09 | Each task has one accountable NPC owner at a time; reassignment preserves history. | 036–040 |
| BP16-C10 | Task dependencies, concurrent work, completion outcomes and retries behave consistently. | 041–045 |
| BP16-C11 | Specialist requests and responses are recorded honestly; unanswered, refused, partial and unavailable results are not false success. | 046–050 |
| BP16-C12 | Interview requests and interview records remain BP19-owned; BP16 only displays authorised owner responses. | 051–052 |
| BP16-C13 | Surveillance requests respect BP20 limits; lack of coverage is reported as unknown, not proof of absence. | 053–054 |
| BP16-C14 | Intelligence, scenes, exhibits and forensic results remain owned by BP21–BP24 and cannot be silently rewritten by BP16. | 055–060 |
| BP16-C15 | Legal referrals and court outcomes remain with BP25/BP28; BP16 records the referral and does not exercise legal powers. | 061, 063, 065 |
| BP16-C16 | NPC knowledge is limited to observed, received, derived or authorised information; team sharing requires a recorded handover. | 066–068 |
| BP16-C17 | The player receives neutral records and makes player-character decisions; NPC routines do not create unsolicited player instructions. | 069–070, 078 |
| BP16-C18 | Hidden truth is disclosed only by the exact player trigger; NPCs and output channels cannot bypass the reveal gate. | 071–075, 077 |
| BP16-C19 | Routine NPC work freezes when the simulation is paused or the player is outside the active simulation; resume does not catch up wall-clock time. | 079–082 |
| BP16-C20 | Investigation locations use Saltwater IDs or clearly labelled off-map context; person identity links remain BP03-owned. | 083–086 |
| BP16-C21 | Material actions and corrections retain actor, simulation time, reason, source links and audit history. | 090–091 |
| BP16-C22 | Restricted source reads and reviewer access use the same BP42 permission checks. | 092, 114 |
| BP16-C23 | Query, report, notification and export output use the common access/hidden-truth gate; inaccessible records are not confirmed by denial messages. | 093, 101 |
| BP16-C24 | Reports identify author, as-of time, scope, source material, limitations and whether content is original or derived. | 094–095 |
| BP16-C25 | Saves are atomic; retries are idempotent; restore preserves IDs, source links, chronology and handover. | 096–099 |
| BP16-C26 | Investigation registers are paginated and incomplete work is not labelled complete. | 100, 102 |
| BP16-C27 | Optional task deadlines use simulation ticks only and do not expire while paused. | 103 |
| BP16-C28 | Multi-case, shared-source and multi-scene records retain separate ownership and source links. | 106–108 |
| BP16-C29 | Conflicting times, source corrections, withdrawn sources, cumulative-query safeguards and generated-event causation remain traceable in a simple event/chronology record. | 109–111, 115–116 |
| BP16-C30 | Failed dependencies do not create false success; interrupted handovers can be retried; reopened leads retain history; BP43 evidence is reproducible. | 112–113, 118–120 |

## Execution model

- **Fast suite:** run deterministic in-memory/domain tests for lifecycle, lead/hypothesis/decision/task rules, player interface, NPC boundaries and output security.
- **Owner-integration suite:** run a small parameterised contract matrix against BP06/BP08, BP15, BP17–BP27, BP30, BP38, BP41 and BP42 adapters. Use shared fixtures and table-driven cases rather than one bespoke test harness per criterion.
- **Disposable PostgreSQL suite:** run a compact set of transaction, replay, handover, owner-record and recovery scenarios against a fresh temporary database.
- **Adversarial/scale suite:** use a small number of parameterised boundary tests for hidden-truth extraction, prompt-injection inputs, concurrent writes, large registers and the 10,000-person cap. Do not create a separate test file for each input variant.
- **Evidence reconciliation:** continue to retain all 120 criterion records in BP43. Each suite run records the exact criteria it exercised; criteria not exercised remain non-passing.

## Current evidence status — 2026-12-22

**Active gate: 29/30 PASS; 1/30 PARTIAL.** The multi-case/shared-source/multi-scene group C28 is now evidenced by disposable PostgreSQL run [51103489411](https://github.com/Joshuaogri/saltwater/actions/runs/51103489411). The 120-ID row-level disposition is 110 PASS, 1 PARTIAL and 9 NOT APPLICABLE. C24 now has reproducible report provenance evidence: every report source is explicitly typed ORIGINAL or SUMMARY, with untyped records rejected.

The only remaining partial group is **C09**. C18 now passes: NPC Director dialogue is limited to neutral templates, with free-text and insinuation rejected. C09 is blocked by missing production BP08 roster tables/ledger and BP08 roster reader, BP33 `sw_hr` employment/work-rest/leave/attendance foundation, BP42 player-binding reader, BP03 person-detail promotion v2 and BP42 reader v5. BP16 now fails closed with explicit missing-interface diagnostics for these upstream dependencies. BP16 now fails closed when required owner interfaces are absent. Task-specific asset reservations are implemented, but full-shift seeded acceptance must wait for authorized upstream owner migrations. C18's indirect-identity noninterference is now covered by a current-main disposable PostgreSQL test that exercises all seven neutral NPC dialogue templates against identity canaries and rejects free-text or extra metadata. C25 passes on current-main PostgreSQL snapshot restore: open tasks, unresolved leads, restrictions, exact source-version pins, recipient acknowledgement and idempotent replay survive a fresh read. BP39 world-checkpoint manifests remain a separate owner feature, not a prerequisite for this compact BP16 handover gate. C20 passes: the full BP02 identity package resolves all 100 source IDs, and BP03 promotion plus monotonic FULL status are verified. No production Neon writes are claimed.

## Completion gate

The simplified 30-item catalogue is considered complete only when:
- all 30 suites have executable test entry points and each represents one active acceptance requirement;
- every one of the 120 criteria maps to exactly one primary suite (additional cross-suite coverage may be declared explicitly);
- all 110 current PASS dispositions and their evidence links remain reproducible;
- the 1 remaining PARTIAL outcome remain open until simplified behaviour-level evidence exists; NOT APPLICABLE items are outside BP16 scope under the approved owner boundaries;
- fast and disposable-PostgreSQL workflows pass on the resulting commit.

**This document defines the reduced catalogue; it does not claim that all 30 suites are already implemented or that BP16 is complete.**
