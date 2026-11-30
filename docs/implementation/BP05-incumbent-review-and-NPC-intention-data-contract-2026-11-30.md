# BP05 — incumbent review and NPC career-intention data contract

**Date:** 2026-11-30  
**Status:** Source audit and data contract defined; schema implementation is the next step.  
**Branch:** `main`  
**Production Neon:** unchanged.

## Existing-model reconciliation

The BP07 `career_episode` / `npc_career_episode` records establish NPC career identity and episode state. They do not represent a character's intention to continue in a particular office, retire, or defer a decision. BP06 service engagements and BP07 rank, post and service-credit histories remain authoritative for their own domains; they are not performance ratings.

BP05 `chief_term` is the canonical term anchor. `chief_term_event` records offers and supplied decisions, but it is not a review or motivation store. Candidate `chief_interview_assessment` remains selection-cycle evidence and is not reused for incumbent assessment.

Accordingly, the smallest non-duplicative foundation is two BP05-owned append-only ledgers, each linked to the canonical Chief term/personnel identity. No generic HR performance system or broad NPC personality framework is needed.

## 1. Incumbent term review ledger

A review is a dated assessment of one incumbent's one Chief term. It must not overwrite prior reviews. A corrected or superseding review is a new record with an explicit link to the prior review and a reason.

Required review-level fields:

- Stable review UUID and `term_id` foreign key.
- `personnel_id` copied only as a consistency-checked reference to the term incumbent.
- Review tick and covered interval, bounded by the Chief term.
- Review state: `draft`, `final`, or `superseded`; only a final review is eligible for a future policy evaluator.
- Reviewer/source identity, authority reference, reason, unique source reference, event ID and idempotency key.
- Optional superseded-review reference; no destructive update/delete.

Required dimension records, one per review:

1. command and leadership;
2. operational delivery;
3. integrity and conduct;
4. decision quality;
5. staff development and welfare;
6. strategic and administrative delivery.

Each dimension stores a qualitative evidence state, not a fabricated numeric score: `supported`, `concern`, `insufficient_evidence`, or `not_applicable`. Each assessment must carry one or more source-evidence references and a concise rationale. `insufficient_evidence` is not equivalent to poor performance. `not_applicable` requires a reason. A final review cannot silently omit a dimension.

Evidence references must preserve source type, stable source identifier, evidence classification and the source's effective/recorded tick. The initial implementation must accept only evidence sources that actually exist and are queryable in the disposable schema. It must not invent a BP31 finding table or infer a finding from an allegation. Until BP31 has an authoritative final-outcome store, integrity/conduct evidence may be marked insufficient or supported by already-existing final authoritative sources only; open complaints, allegations and interim measures remain explicitly non-findings.

Conflicting evidence is retained as conflicting source evidence and makes the affected dimension unresolved for policy purposes; the writer must not choose a preferred source silently.

## 2. NPC career-intention ledger

This is a BP05 office-intention record, not a second career episode and not a player-account preference.

Required fields:

- Stable intention UUID and canonical `personnel_id`.
- Optional `term_id` to scope the intention to a specific Chief term; a Chief renewal evaluation must require an exact matching term.
- Intention: `continue`, `retire`, or `undecided`.
- Effective tick and recorded tick, with an explicit validity interval where the intention is time-bounded.
- Provenance: source/event ID, source reference, actor/domain reference, rationale, policy/source version and idempotency key.
- Optional supersedes-intention reference for corrections or changed circumstances.

Only NPCs may have an NPC intention row. The writer must reject any person bound to a player identity. Player-controlled Chief renewal remains exclusively in the player command path. The intention ledger is append-only; current intention is a derived projection over effective records, not an updated mutable row. Overlapping active intentions for the same person/term are an explicit conflict, not resolved by arbitrary insertion order.

A character may change their mind over time. Each change is a new effective-dated event with provenance. Missing intention is `unknown`, not implicit willingness to renew.

## 3. Determinism and boundaries

- No random number, fabricated personality score, ungrounded performance threshold or unconditional default acceptance/rejection.
- Review and intention writers record evidence; they do not decide renewal.
- The later evaluator will consume a fixed decision-tick snapshot and a named policy version, and persist the exact review, intention and evidence references used.
- Mandatory retirement is evaluated before voluntary intention or performance-based renewal.
- A player-bound incumbent is never evaluated by the NPC policy.
- A missing review, missing intention, unresolved dimension, or contradictory source state must produce an explicit non-decision outcome.
- The evaluator must not create a successor term, appointment, vacancy or ordinary selection cycle. Those require separate atomic lifecycle writers.
- Every write is idempotent and append-only. Same key/same payload replays; same key/different payload fails.

## 4. Disposable acceptance requirements

The schema and writers must be exercised in the existing BP05 PostgreSQL 16 disposable workflow:

- review must belong to the exact Chief term incumbent; mismatched person/term and out-of-term intervals fail;
- all six dimensions are required for a final review;
- missing, unsupported and conflicting evidence states remain explicit;
- allegations/open complaints cannot be promoted to final findings;
- only source types that exist in the test schema can be referenced;
- superseding review preserves the earlier record;
- NPC intention rejects player-bound personnel and accepts an unbound NPC;
- intention is term/person scoped, effective-dated and conflict-detecting;
- changed intention appends history; overlapping conflicting states are not silently selected;
- update/delete is rejected for both ledgers;
- exact idempotent replay succeeds and conflicting replay fails;
- all tests run only in disposable PostgreSQL; no production Neon writes.

## Implementation order

1. Add the two append-only ledgers, controlled writers and current/history views as a BP05 proposal/migration pair.
2. Add focused SQL acceptance to `.github/workflows/bp05-architecture-disposable.yml` and verify the workflow.
3. Only after the records are proven, implement the versioned deterministic NPC renewal evaluator.
4. Integrate NPC-only decision routing and later atomic successor/vacancy lifecycle handling.

This contract intentionally avoids inventing missing BP31 infrastructure. It is a narrow data foundation for one gameplay decision, not a general personnel-performance subsystem.
