# BP37 — Legacy AT traceability and implementation subtest map

**Blueprint:** BP-37 Time and Scheduling  
**Catalogue version:** 1.0  
**Effective:** 2026-12-09  
**Implementation subtest groups:** 28 (maximum permitted formal criteria per blueprint: 40)  
**Formal sign-off denominator:** 12 criteria, governed by the canonical [BP17–BP44 Streamlined Acceptance Catalogue](../blueprint/BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md). These 28 groups are implementation-level traceability/test groupings, not additional formal sign-off criteria. **Traceability:** Preserves every original BP37 AT-001–AT-130 identifier exactly once. No requirement is deleted, weakened or silently promoted to PASS.  
**Execution rule:** A suite is PASS only when all mapped requirements have reproducible evidence. Existing unit/SQL coverage of only part of a suite is recorded as PARTIAL.

## Implementation subtest groups

| Suite | Integrated acceptance scope | Original IDs | Current evidence |
|---|---|---|---|
| BP37-S01 | One canonical clock, one committed instant, stable advancement sequence and watermark reconciliation | AT-001–AT-002, AT-010, AT-024 | PARTIAL — kernel and runtime persistence tests cover the single tick authority and sequence; full cross-domain reconciliation is not evidenced. |
| BP37-S02 | Explicit versioned calendar/timezone, deterministic civil-time conversion, historical interpretation and no device-time inference | AT-003–AT-009 | PARTIAL — Gregorian/UTC configuration, date-at-tick reader and synthetic leap/calendar tests exist; full historical configuration-change matrix remains outstanding. |
| BP37-S03 | Player absence, pause/resume, repeated lifecycle commands and no offline catch-up | AT-011–AT-018 | PARTIAL — kernel/scheduler freeze tests pass; every domain subsystem is not yet covered by one integrated pause/resume acceptance. |
| BP37-S04 | Validated, bounded, monotonic clock advancement; zero-duration, negative, concurrent and failed-advance behaviour | AT-019–AT-023, AT-025–AT-026 | PARTIAL — runtime kernel guards and transactional tick tests exist; the full concurrency/boundary matrix is not evidenced. |
| BP37-S05 | Atomic advancement, interruption rollback, exact checkpoint watermark, drift evidence and safe-halt preservation | AT-027–AT-030, AT-129 | PARTIAL — BP39 checkpoint/recovery and runtime tests exist; full disaster-recovery and drift acceptance remains outstanding. |
| BP37-S06 | Stable schedule identity, authoritative owner, canonical subject references, type validation and no duplicate person identity | AT-031–AT-034, AT-090 | PARTIAL — schedule IDs, owner and subject references are persisted; canonical-reference validation across every domain is not complete. |
| BP37-S07 | One-off versus recurring definitions, immutable versions, provenance and generated-occurrence source-version identity | AT-035–AT-038, AT-050 | PARTIAL — one-off/interval definitions and idempotent registration exist; full version, actor/authority/reason and occurrence lineage are not evidenced. |
| BP37-S08 | Cancellation, skip, reschedule, completed-occurrence preservation, correction lineage and historical query | AT-039, AT-047–AT-048, AT-117–AT-118 | NOT EVIDENCED — the compact scheduler does not yet implement the full audited cancellation/exception/version-history lifecycle. |
| BP37-S09 | Bounded recurrence, month-end/leap/civil-time rules and storage horizon | AT-041–AT-044, AT-049, AT-125 | PARTIAL — bounded tick-interval recurrence exists; calendar-aware recurrence and configurable expansion horizons remain outstanding. |
| BP37-S10 | Scoped schedule exceptions, auditable skipped/rescheduled occurrences and recurrence provenance | AT-045–AT-046 | NOT EVIDENCED — full exception and occurrence-version model remains outstanding. |
| BP37-S11 | No early execution, simulation-tick eligibility, deterministic equal-time ordering and priority constraints | AT-051–AT-054, AT-058 | PARTIAL — due-tick eligibility and stable due/priority/ID ordering are tested; causal-prerequisite priority enforcement is not complete. |
| BP37-S12 | Explicit dependencies, unavailable-dependency handling, expiry policy and deterministic queue rebuild without duplicate actions | AT-055–AT-057, AT-059–AT-060 | PARTIAL — expiry exists; dependency graph and full rebuild/replay acceptance are not evidenced. |
| BP37-S13 | Eligibility versus execution separation, BP35 coordination, owner revalidation and idempotent action handoff | AT-040, AT-061–AT-064, AT-100 | PARTIAL — scheduler delegates to registered owner handlers and Simulation Director; universal owner integration and side-effect idempotency are not evidenced. |
| BP37-S14 | Bounded retry, no retry around owner denial, truthful outcomes, owner compensation and attributable failure | AT-065–AT-070 | PARTIAL — retryable failure and handler error states exist; all outcome categories, compensation and universal audit evidence remain outstanding. |
| BP37-S15 | Pause-safe deadlines, authorised extensions/suspensions, actual completion time and cancellation authority | AT-071–AT-074 | PARTIAL — canonical time freeze is tested; domain-specific deadline/extension/cancellation policies remain owned by their divisions and are not fully integrated. |
| BP37-S16 | Distinct occurred/effective/observed/recorded/committed/source times, provenance, precision and uncertainty | AT-075–AT-080 | NOT EVIDENCED — complete typed temporal-fact and uncertainty contract is not demonstrated across domains. |
| BP37-S17 | Schedule is not proof of appointment attendance, physical presence or availability; conflict resolution remains owner-controlled | AT-081–AT-085 | NOT EVIDENCED — complete attendance/presence conflict acceptance is outstanding. |
| BP37-S18 | Employment, police, custody and court schedule ownership; canonical person references; business opening-hour ownership | AT-086–AT-089, AT-091–AT-092 | PARTIAL — BP08 roster/attachment and BP32 calendar consumers exist; BP33, BP26, BP27/BP28 and BP04 owner contracts are not comprehensively verified. |
| BP37-S19 | Delivery receipt, resource availability and travel feasibility remain authoritative domain/spatial decisions | AT-093–AT-095 | NOT EVIDENCED — no complete cross-domain acceptance demonstrates these boundaries. |
| BP37-S20 | Weather, healthcare, public services, sentence progression, NPC routines and owner authority all freeze correctly | AT-096–AT-099 | NOT EVIDENCED — broad world-activity freeze across these domains is not demonstrated. |
| BP37-S21 | NPC knowledge limits, no omniscience/guilt inference, hidden-truth protection, exact bingo gate and player agency | AT-101–AT-108 | PARTIAL — global hidden-truth and player-agency controls exist; schedule-specific adversarial acceptance is outstanding. |
| BP37-S22 | Permanent promotion and preservation of case-relevant people/facts under temporal compaction | AT-109–AT-110 | PARTIAL — BP03/BP16 person and case-record controls exist; schedule/temporal compaction acceptance is not complete. |
| BP37-S23 | BP42 purpose-based access, protected-location confidentiality, sensitive schedule restrictions, audit and safe export | AT-111–AT-116 | PARTIAL — BP42 controls exist in other domains; a complete schedule-specific read/change/export matrix is not evidenced. |
| BP37-S24 | BP38 schema integrity and BP39 durable clock/schedule/checkpoint recovery | AT-119–AT-120 | PARTIAL — schedule persistence and BP39 checkpoint manifest integration exist; universal owner restore gates and full schedule occurrence recovery remain outstanding. |
| BP37-S25 | Bounded, relevance-based person/business scheduling without continuous polling or loss of case-relevant events | AT-121–AT-124 | PARTIAL — compact schedule records and a measured 1,001-row fixture exist; population/business scale and relevance-based activation benchmarks remain outstanding. |
| BP37-S26 | Due-time/owner/status/priority indexes and operational queue/clock monitoring | AT-126–AT-127 | PARTIAL — due/owner indexes exist; full monitoring/alert coverage is not evidenced. |
| BP37-S27 | Diagnostics distinguish blocked, deferred, rejected and failed work | AT-128 | NOT EVIDENCED — the complete diagnostic taxonomy is not implemented across the scheduler. |
| BP37-S28 | Specification does not authorise a production Neon write | AT-130 | VERIFIED AS A GOVERNANCE RESTRICTION — this work uses disposable PostgreSQL only; no production Neon write is authorised. |

## Formal sign-off criteria mapping

The canonical formal denominator remains the 12 criteria in the BP17–BP44 catalogue. The implementation subtest groups below provide supporting traceability only.

| Formal criterion | Formal outcome | Supporting implementation groups |
|---|---|---|
| BP37-AT-01 | One versioned authoritative clock, calendar and timezone | S01, S02 |
| BP37-AT-02 | Explicit, bounded simulation-time advancement with no wall-clock progression | S01, S03, S04, S05 |
| BP37-AT-03 | Pause freezes all world activity; resume uses the exact committed watermark | S03, S05, S20, S28 |
| BP37-AT-04 | Calendar/timezone conversion is explicit and deterministic | S02, S09, S16 |
| BP37-AT-05 | Schedules have stable identity, owner, version and action authority | S06, S07, S13, S18 |
| BP37-AT-06 | Recurrence and exceptions are bounded, versioned and preserve history | S07, S08, S09, S10 |
| BP37-AT-07 | Equal-time ordering is deterministic and respects causal prerequisites | S11, S12 |
| BP37-AT-08 | BP37 makes work due; BP35 coordinates owner validation and commit | S12, S13, S14, S21, S27 |
| BP37-AT-09 | Deadlines, overdue status and availability derive only from simulation time | S15, S17, S18, S19, S20, S25 |
| BP37-AT-10 | Concurrent operations and retries do not duplicate advancement or actions | S01, S04, S05, S07, S12, S13, S14, S24 |
| BP37-AT-11 | Temporal fact distinctions and historical corrections preserve chronology | S05, S08, S15, S16, S24 |
| BP37-AT-12 | Clock, schedule state and evidence survive persistence/recovery with security and scale controls | S05, S08, S21, S22, S23, S24, S25, S26, S27, S28 |

A supporting group may map to more than one formal criterion because it exercises a shared invariant. This does not increase the formal criterion count or imply that any mapped criterion has passed.

## Traceability reconciliation

- Legacy source catalogue: 130 individual design criteria.
- Implementation subtest groups: 28.
- Original IDs retained: AT-001 through AT-130, each mapped once.
- Formal criteria added beyond the canonical 12: 0.
- Requirements removed: 0.
- Requirements marked PASS solely because a design or adapter exists: 0.
- Remaining full-suite status: not complete. PARTIAL means only a subset of mapped requirements has current evidence; NOT EVIDENCED means no sufficient integrated evidence is recorded.

## Immediate implementation evidence

The BP37-02 pause-boundary correction adds a specific guard within BP37-S03, BP37-S12 and BP37-S24:
- A claim acquired but not yet handed to its owner is released back to pending if the runtime pauses.
- The due tick, retry tick, event watermark and attempt count are preserved/restored.
- A claim is not released after owner handoff, because the side effect may have committed; BP39 owner reconciliation remains mandatory.
- Disposable PostgreSQL acceptance passed in PKG-001 run `48351891847`; pause-after-claim and post-owner-handoff fast-feedback tests passed in run `48352945893` on commit `146d579e`.

## Explicit non-completion

BP37 remains PARTIAL. This mapping does not create formal criteria beyond the canonical 12, does not declare the 28 implementation groups passed, does not approve a production database write, and does not transfer domain policy or action authority from BP04/BP08/BP26–BP29/BP33/BP35/BP39/BP42.
