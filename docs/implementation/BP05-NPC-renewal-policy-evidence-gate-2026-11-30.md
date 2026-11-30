# BP05 — NPC Chief renewal policy evidence gate

**Date:** 2026-11-30  
**Branch:** `main`  
**Status:** Evidence audit complete; append-only evidence-ledger schema foundation implemented; controlled record writers and NPC policy remain outstanding.  
**Production Neon:** unchanged.

## Finding

The NPC Chief renewal decision path must not be implemented as unconditional acceptance, arbitrary rejection, random choice, or a fabricated performance score. The current database can record a valid NPC acceptance/rejection event, but it needs authoritative incumbent-review evidence and NPC career intention before a credible, repeatable policy can be implemented.

## Existing evidence

- `sw_police.chief_term` and `chief_term_event`: incumbent identity, term interval, renewal offer and lifecycle events.
- BP06 service engagement and event history: service category/state and history.
- BP07 career, rank, post and service-credit records: career state and service-credit adjudications.
- `chief_interview_assessment`: candidate interview evidence only; not retrospective incumbent performance.
- BP37 temporal configuration: canonical game-time interpretation.

## Missing authoritative inputs

1. Term-specific incumbent review with sourced evidence for command/leadership, operational delivery, integrity/conduct, decision quality, staff development/welfare, and strategic/administrative delivery.
2. BP31 final professional-standards findings distinguishable from allegations, open complaints, referrals and interim measures.
3. Persistent NPC career intention: willingness to continue, retirement intention or uncertainty.
4. A versioned deterministic policy with explicit handling for missing/conflicting evidence and precedence rules.

## Evidence-ledger foundation (2026-11-30)

Proposal `0082_bp05_chief_incumbent_review_and_npc_intention.sql` defines append-only review and NPC intention ledgers. Reviews use six separate evidence-backed dimensions; integrity/conduct is restricted to `insufficient_evidence` or `not_applicable` until BP31 final findings are authoritative. NPC intention records reuse canonical personnel identity, reject player-bound personnel, lock the personnel row to prevent concurrent overlapping inserts, and reject overlapping effective intervals. Safe read projections expose review completeness and intention effective at the current simulation tick. The BP05 disposable workflow applies the proposal and runs a schema/privilege acceptance contract.

This is the schema foundation only. Controlled record-writer functions and positive/negative row-level acceptance fixtures remain outstanding. No production Neon writes.

## Required policy behaviour

- Evaluate only the incumbent's own term and evidence available at the decision tick.
- Separate substantiated findings from allegations, unresolved matters and exculpatory evidence.
- Treat missing or conflicting evidence as unresolved, not as a guessed score.
- Apply mandatory-retirement precedence before voluntary renewal.
- Persist policy version, input references, outcome and rationale.
- Keep player-controlled decisions separate from NPC policy.
- Route decisions through the incumbent-bound lifecycle writer.

## Next implementation sequence

1. Add narrow, provenance-checked writer functions for the two evidence ledgers and test positive/negative writes.
2. Implement and test the versioned deterministic NPC decision evaluator.
3. Integrate NPC-only routing at the final-tick offer boundary.
4. Implement atomic lifecycle transactions for accepted renewal and rejection/ordinary selection.
5. Test mandatory-retirement precedence and the complete player/NPC lifecycle in disposable PostgreSQL.


## Controlled writers and NPC policy v1 (2026-11-30)

Proposal `0083_bp05_chief_review_writers_and_npc_renewal_policy.sql` adds provenance-backed SECURITY DEFINER writers for incumbent reviews and NPC intentions. Review submission requires exactly six dimensions and six existing evidence-event references; integrity/conduct remains unscored. Intention submission excludes player-bound personnel and relies on the locked personnel-row overlap guard. NPC policy v1 requires a complete review and a current intention; missing evidence holds the final tick. It renews only when the NPC wishes to continue and the five assessable dimensions meet a published threshold; otherwise it records rejection. The Chief offer handler invokes this policy automatically for unbound NPC incumbents, while player-bound incumbents retain player control.

**Still outstanding:** accepted NPC renewal must atomically create the next immutable post appointment and Chief term, bounded by the next five-year anniversary and mandatory retirement; a rejected/retiring incumbent must trigger service-year succession selection and appointment. End-to-end row-level positive/negative, replay, failure and concurrency tests for the new writers and lifecycle remain required. No production Neon writes.
