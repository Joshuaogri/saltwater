# BP05 — NPC Chief renewal policy evidence gate

**Date:** 2026-11-30  
**Branch:** `main`  
**Status:** Evidence audit complete; NPC policy implementation blocked by missing authoritative inputs.  
**Production Neon:** unchanged.

## Finding

The NPC Chief renewal decision path must not be implemented as unconditional acceptance, arbitrary rejection, random choice, or a fabricated performance score. The current repository can record a valid NPC acceptance/rejection event, but it does not yet contain enough authoritative incumbent-review evidence to support a believable, repeatable decision policy.

## Existing evidence that can be used

- `sw_police.chief_term` and `chief_term_event`: incumbent identity, term interval, renewal offer and lifecycle events.
- BP06 `personnel_service_engagement` and `personnel_service_event`: service category/state and service-state history.
- BP07 `career_episode`, `career_event`, `career_rank_assignment` and `career_post_appointment`: career state and substantive/acting rank and post history.
- BP07 `service_credit_decision_current`: explicit service-credit adjudications, not a general performance rating.
- `chief_interview_assessment`: six interview dimensions scoped to a selection cycle. These are candidate interview assessments and must not be repurposed as retrospective incumbent performance reviews.
- BP37 temporal configuration: canonical game-time interpretation, including term and retirement boundaries.

These records can establish eligibility, service continuity and timing. They do not establish how the incumbent performed as Chief or whether the NPC wants another term.

## Missing authoritative inputs

1. **Incumbent term review:** a dated, immutable review tied to the Chief term, with sourced evidence and separately recorded dimensions for command/leadership, operational delivery, integrity/conduct, decision quality, staff development/welfare and strategic/administrative delivery.
2. **Professional-standards outcomes:** authoritative findings and final outcomes, distinguishable from allegations, open complaints, referrals and interim measures. BP31 currently exists as a design document marked `DESIGNED_DRAFT` / `PENDING`; there is no implemented BP31 matter/finding/outcome store in the repository. Do not treat an allegation as an adverse finding.
3. **NPC career intention:** an explicit, persistent NPC career preference or decision-state record that can represent willingness to continue, retirement intention, uncertainty and relevant career circumstances. No such Chief-specific NPC preference source was found.
4. **Versioned decision policy:** a deterministic, testable rule that explains how the above inputs combine, how missing/conflicting evidence is handled, and which facts override an ordinary renewal preference.

## Required policy behaviour once inputs exist

- Evaluate only the incumbent's own term and evidence available at the decision tick.
- Separate substantiated findings from allegations, unresolved matters and exculpatory evidence.
- Treat missing or conflicting evidence as an explicit unresolved state, not as a guessed score.
- Apply mandatory-retirement precedence before any voluntary renewal decision.
- Use a versioned deterministic policy and persist its input references, policy version, outcome and rationale.
- Route the result through the existing incumbent-bound `record_chief_term_event` writer. Never bypass actor binding or create a decision merely because an offer was scheduled.
- Keep player-controlled renewal decisions separate from NPC policy evaluation.

## Acceptance tests required

- Same evidence and policy version produce the same outcome.
- Missing review, unresolved integrity matter, and conflicting review evidence do not silently become acceptance or rejection.
- Allegations alone do not count as findings.
- A final adverse finding affects the decision only according to the versioned policy.
- A player-bound incumbent is never processed by the NPC policy.
- Mandatory retirement wins at the exact retirement boundary even if an offer/acceptance is otherwise present.
- NPC decision event replay is idempotent; changed evidence or policy version cannot reuse the same decision reference.
- No next-term appointment or vacancy is created until the separate atomic lifecycle writer is implemented and accepted.

## Next implementation sequence

1. Establish the minimal incumbent review and NPC career-intention records with provenance and immutable history.
2. Implement and test the versioned deterministic NPC decision evaluator.
3. Integrate NPC-only routing at the final-tick offer boundary.
4. Implement one atomic lifecycle transaction for accepted renewal and one for rejection/ordinary selection.
5. Test mandatory-retirement precedence and the complete player/NPC end-to-end lifecycle in disposable PostgreSQL.

This evidence gate is an implementation audit, not a new approval gate. It prevents the simulation from fabricating personnel evidence or NPC motivation.
