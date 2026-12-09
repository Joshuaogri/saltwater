# BP16 compact acceptance suite

**Status:** Approved simplified active scope. The 120 original IDs remain as a historical crosswalk, while BP16's active completion gate is reduced to 30 integrated acceptance requirements. No original identifier is deleted or silently marked passed.

## Preservation rules

1. The original 58 baseline PASS criteria remain PASS with their existing evidence references; later criterion-specific closures are recorded individually in BP43.
2. Historical disposition after scope reduction: 78 PASS, 33 PARTIAL, 9 NOT APPLICABLE, 0 BLOCKED. The active gate contains 30 requirements; a grouped requirement passes only when its simplified behaviour has evidence.
3. Every INV-AT-001–120 identifier remains individually traceable to one compact suite and its own outcome.
4. Existing passing tests are reused. A suite adds only the missing assertions for its mapped criteria; it must not duplicate a passing test merely to give it a new name.
5. Integration suites use disposable PostgreSQL where persistence/transaction behaviour is involved. No production Neon writes are part of this work.
6. Hidden-truth protection, player agency, NPC knowledge boundaries, authority/access control, provenance, population limits, and recovery remain mandatory gates.

## Compact suite catalogue (30 suites)

| Suite | Integrated acceptance scenario | Original criteria mapped |
|---|---|---|
| BP16-C01 | Case linkage, investigation lifecycle, BP15 ownership and case reopen/close behaviour | 001–010 |
| BP16-C02 | Lead identity, status, contradiction, duplication, uncertainty and unidentified subjects | 011–020 |
| BP16-C03 | Source correction, anonymous handling, and one source supporting/contradicting multiple leads | 021–024 |
| BP16-C04 | Competing hypotheses, supporting/contrary material, confidence limits and supersession history | 025–029 |
| BP16-C05 | Decision records, authority, review, exculpatory material and properly labelled conclusions | 030–035 |
| BP16-C06 | Accountable task assignment, NPC availability, competence and readiness | 036–039 |
| BP16-C07 | Task dependencies, cycles, concurrency, idempotency and conflicting edits | 040–044 |
| BP16-C08 | Task outcomes, retries, specialist response completion and team membership history | 045–048 |
| BP16-C09 | Cross-case work boundaries and authorised priority changes | 049–050 |
| BP16-C10 | Specialist request creation, typed owner responses, source versions and intelligence boundaries | 051–056 |
| BP16-C11 | Scene ownership, exhibit continuity, forensic methods/results and separate interpretation | 057–061 |
| BP16-C12 | Warrant/referral boundaries, prosecution package, court outcomes and civil/public registry provenance | 062–065 |
| BP16-C13 | NPC hidden-truth denial, knowledge provenance, team briefing and player-led investigation | 066–070 |
| BP16-C14 | Exact player reveal trigger, output-channel firewall, access-denial neutrality and injection/insinuation resistance | 071–078 |
| BP16-C15 | Simulation pause, NPC action freeze, deadline freeze and exact resume state | 079–082 |
| BP16-C16 | Canonical location references, off-map context, person promotion and population-cap accounting | 083–089 |
| BP16-C17 | Action audit envelope, correction history, restricted-source retrieval and common access enforcement | 090–093 |
| BP16-C18 | Neutral report metadata, source-vs-summary distinction and report traceability | 094–095 |
| BP16-C19 | Atomic persistence, replay, checkpoint restore and complete case handover state | 096–099 |
| BP16-C20 | Register pagination, protected search behaviour and incomplete-work status | 100–102 |
| BP16-C21 | Canonical in-world task deadlines and pause-safe scheduling | 103 |
| BP16-C22 | Optional visual provenance and meaning-preserving storage compaction | 104–105 |
| BP16-C23 | Multi-investigation scale, shared source identity and multi-scene ownership | 106–108 |
| BP16-C24 | Conflicting time sources, source correction notification and withdrawn/restricted source policy | 109–111 |
| BP16-C25 | Dependency-failure safety and durable interrupted-handover retry | 112–113 |
| BP16-C26 | Reviewer access boundaries and cumulative-query protection | 114–115 |
| BP16-C27 | Causation/correlation metadata and deterministic event replay | 116 |
| BP16-C28 | Population-cap rejection without damage to existing investigation/source records | 117 |
| BP16-C29 | Lead reopening with prior disposition and decision history | 118 |
| BP16-C30 | End-to-end source-to-action-to-decision-to-summary provenance and BP43 evidence discipline | 119–120 |

## Execution model

- **Fast suite:** run deterministic in-memory/domain tests for lifecycle, lead/hypothesis/decision/task rules, player interface, NPC boundaries and output security.
- **Owner-integration suite:** run a small parameterised contract matrix against BP06/BP08, BP15, BP17–BP27, BP30, BP38, BP41 and BP42 adapters. Use shared fixtures and table-driven cases rather than one bespoke test harness per criterion.
- **Disposable PostgreSQL suite:** run a compact set of transaction, replay, handover, owner-record and recovery scenarios against a fresh temporary database.
- **Adversarial/scale suite:** use a small number of parameterised boundary tests for hidden-truth extraction, prompt-injection inputs, concurrent writes, large registers and the 10,000-person cap. Do not create a separate test file for each input variant.
- **Evidence reconciliation:** continue to retain all 120 criterion records in BP43. Each suite run records the exact criteria it exercised; criteria not exercised remain non-passing.

## Completion gate

The simplified 30-item catalogue is considered complete only when:
- all 30 suites have executable test entry points and each represents one active acceptance requirement;
- every one of the 120 criteria maps to exactly one primary suite (additional cross-suite coverage may be declared explicitly);
- all 78 evidenced PASS dispositions and their evidence links are unchanged;
- all PARTIAL outcomes remain open until simplified behaviour-level evidence exists; NOT APPLICABLE items are outside BP16 scope under the approved owner boundaries;
- fast and disposable-PostgreSQL workflows pass on the resulting commit.

**This document defines the reduced catalogue; it does not claim that all 30 suites are already implemented or that BP16 is complete.**
