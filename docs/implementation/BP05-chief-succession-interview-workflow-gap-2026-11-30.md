# BP05 — Chief succession interview workflow gap (2026-11-30)

## Scope

This audit follows the implementation of Chief term reviews, NPC career intentions, deterministic NPC renewal decisions, and player-controlled renewal responses. It examines the next lifecycle step: after a renewal is rejected or the incumbent reaches mandatory retirement, how a successor selection cycle is created and supplied with fresh interview evidence.

## Verified existing behaviour

- `runtime/police_chief_selection.py` selects the first available service-year cohort in the configured fallback order.
- Within that cohort, the shortlist is the three highest substantive-ranked serving officers; acting rank is not used.
- Interview metrics decide the winner among the shortlisted candidates, with substantive rank and stable personnel identity as tie-breakers.
- `runtime/chief_selection_store.py` reads assessments from `sw_police.chief_interview_assessment` using a caller-supplied `selection_cycle_id`.
- `runtime/chief_appointment.py` requires a valid selection cycle and fresh assessment rows for the shortlisted candidates, then atomically creates the substantive post appointment and immutable Chief term.
- `db/proposals/0047_bp07_sequential_post_occupancy.sql` already permits non-overlapping successive appointments. The outgoing appointment ends at its inclusive final tick; the successor can begin at the next tick.
- `db/proposals/0055_bp05_chief_term_ledger.sql` already has `renewal_of_term_id` and enforces that a same-incumbent renewal immediately follows the prior term. A successor term leaves this field null.

## Confirmed gap

The interview assessment table is append-only and cycle-scoped, but the current source has no authoritative selection-cycle ledger or controlled interview-assessment writer. The table's `selection_cycle_id` is an unconstrained UUID, not a foreign key to a persistent selection-cycle record. Repository search found no cycle-creation service, interview command, interview writer, or NPC interview-assessment generator.

Consequently, a rejected renewal cannot safely trigger automatic successor selection yet. Calling the current selector with an invented UUID or fabricating six-dimensional interview scores would bypass the missing game interaction and produce unsupported selection evidence.

## Smallest safe next implementation

1. Add a minimal immutable Chief selection-cycle record tied to the outgoing Chief term (or mandatory-retirement event), the opening tick, and the canonical Chief post.
2. Add one controlled append-only interview-assessment writer. It must bind each assessment to an active cycle, one shortlisted candidate, an assessor/decision source, the committed tick, and exactly the six existing metrics.
3. Expose a minimal player interview interaction for the three shortlisted candidates. NPC assessment automation must remain disabled until a grounded deterministic interview-response model exists; do not synthesize interview scores from rank or incumbent-review dimensions.
4. Require exactly the three eligible shortlisted candidates to have one fresh assessment in that cycle before selection can appoint a successor.
5. Add an idempotent lifecycle coordinator: accepted renewal creates the same incumbent's next term with `renewal_of_term_id`; rejected renewal/retirement opens a successor cycle and waits for its three interviews; appointment starts only after selection succeeds.
6. Ensure mandatory retirement has precedence over renewal acceptance and that all handover, term, post and lifecycle writes are atomic.

## Acceptance tests required before BP05 completion

- New cycle creation is idempotent and cannot be reused for another outgoing term.
- Only the top three substantive-ranked officers in the first eligible cohort are interviewable.
- Acting rank never changes the shortlist.
- Assessment writer rejects non-shortlisted candidates, stale cycles, duplicate candidates, malformed metrics, invalid assessors and conflicting replay.
- Selection refuses missing or partial interview sets and uses only current-cycle assessments.
- Accepted renewal creates one immediately contiguous same-incumbent term and appointment, with the prior term linked through `renewal_of_term_id`.
- Rejected renewal and mandatory retirement create a successor cycle without creating a vacancy/appointment prematurely.
- Successor appointment uses the existing vacancy and overlap guards; no two Chief appointments overlap.
- Mandatory retirement overrides a renewal acceptance when both become due at the same boundary.
- Injected failure rolls back the entire lifecycle transition; concurrent retries are idempotent.
- Player-bound incumbent decisions remain player-controlled; NPC policy cannot decide for a player-bound character.

## Status

This is an evidence audit and implementation boundary, not a claim that the succession workflow is complete. No production Neon writes were made. BP05 remains PARTIAL until the cycle/interview workflow, accepted-renewal and successor lifecycle integration, and full row-level end-to-end tests pass.
