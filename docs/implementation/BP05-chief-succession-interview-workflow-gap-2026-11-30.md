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

## Additional lifecycle finding — scheduled post vacancy and accepted renewal (2026-11-30)

Further inspection of proposals `0047_bp07_sequential_post_occupancy.sql`, `0053_bp07_exact_boundary_retirement.sql`, `0025_bp07_career_rank_and_post_history.sql`, and `runtime/chief_appointment.py` establishes:

- A Chief appointment already has an immutable effective end tick. The appointment writer schedules it to end at the earlier of the five-year term boundary or the exact BP07 35-year retirement tick, minus one.
- `authorised_post_occupancy_at_tick` resolves the post as vacant at the following tick. The retirement writer also records the career-ended event and reconciles post status at the exact mandatory-retirement tick.
- The sequential-occupancy trigger rejects overlapping appointments and records a post-vacated event when a successor appointment begins after a prior appointment has ended. No new appointment-termination table or manual vacancy writer is required.
- The current `PostgresChiefAppointmentService` is a successor-selection writer: it requires the selected officer's appointment to begin at the current committed tick, selects a new person, and writes a term with `renewal_of_term_id = NULL`. It cannot be reused unchanged for a same-incumbent renewal decided on the prior term's final tick, because that renewal appointment must be scheduled to begin at the next term boundary.
- A dedicated accepted-renewal writer must schedule the same incumbent's new appointment and linked Chief term at `prior.ends_at_tick_exclusive`, while evaluating mandatory retirement first. It must cap the new term at the earlier of the next five-year anniversary and the incumbent's verified 35-year retirement tick, and set `renewal_of_term_id` to the prior term.
- A rejected renewal needs no separate vacancy write: the existing appointment's scheduled end makes the Chief post vacant at the boundary. The successor selection cycle can be opened for that boundary, but appointment must wait for a complete fresh interview set.

This narrows the remaining lifecycle implementation and avoids duplicating BP07's established sequential-post and retirement controls.


## Implementation update — 2026-11-30

The cycle/interview workflow and core lifecycle transitions described as gaps above have now been implemented:

- Proposal 0084 provides the persistent cycle ledger, foreign key and controlled cycle/interview writers.
- The runtime freezes the first eligible 35-to-30 service-year cohort and top three substantive ranks, with the highest substantive rank below 30 years as fallback.
- Player commands provide selection review, six-dimension interviews and appointment.
- Rejected renewal opens the cycle at the next term's exclusive boundary, after the outgoing post appointment has ended.
- Accepted renewal creates the same incumbent's next appointment/term at the boundary and sets renewal_of_term_id.
- Mandatory retirement suppresses a renewal offer at the 35-year boundary and opens succession at the exact retirement boundary.
- The tick coordinator re-runs idempotent registrars after NPC decisions, allowing accepted/rejected NPC outcomes to schedule their boundary work before advancing time.

Python regression [46466735740](https://github.com/Joshuaogri/saltwater/actions/runs/46466735740) and disposable BP05 PostgreSQL acceptance [46465130952](https://github.com/Joshuaogri/saltwater/actions/runs/46465130952) passed. The remaining acceptance requirements are direct row-level SQL positive/negative/replay/concurrency tests for the new cycle and interview writers, and integrated end-to-end tests covering player/NPC acceptance, rejection-to-successor appointment, and mandatory retirement. BP05 remains PARTIAL until those checks and the wider cross-blueprint matrix pass. Production Neon remains unchanged.


### Row-level SQL writer acceptance — 2026-11-30

The disposable positive-path fixture now executes the controlled selection-cycle and interview SQL writers with real temporary records. Positive creation, idempotent replay, conflicting source replay, non-shortlisted candidate rejection, changed-score replay rejection, out-of-range score rejection and append-only update protection all passed in BP05 disposable PostgreSQL workflow [46468745964](https://github.com/Joshuaogri/saltwater/actions/runs/46468745964). Full Python regression [46468746092](https://github.com/Joshuaogri/saltwater/actions/runs/46468746092) also passed.

Still outstanding: separate-session concurrency tests for the cycle/interview writers and integrated player/NPC end-to-end lifecycle coverage across accepted renewal, rejected succession and mandatory retirement. BP05 remains PARTIAL.


### Concurrent writer acceptance — 2026-11-30

The disposable BP05 workflow now prepares an independent Chief term/cycle fixture and runs two simultaneous PostgreSQL sessions against the same selection-cycle writer request and the same interview-assessment writer request. Both sessions must return the same canonical IDs, with one cycle row, one assessment row and one source event per operation. The test passed in [BP05 workflow 46469914346](https://github.com/Joshuaogri/saltwater/actions/runs/46469914346). Full Python regression [46469914248](https://github.com/Joshuaogri/saltwater/actions/runs/46469914248) also passed.

The remaining work is an integrated end-to-end player/NPC lifecycle acceptance covering accepted renewal appointment, rejected renewal to successor appointment, and mandatory-retirement succession, plus the remaining cross-blueprint operational matrix. BP05 remains PARTIAL until those are complete.


### Player/NPC boundary integration — 2026-11-30

The composed Python integration test now exercises the real tick coordinator, both BP05 boundary registrars and both boundary handlers for player and NPC acceptance/rejection. All four scenarios passed in full Python regression [46470506032](https://github.com/Joshuaogri/saltwater/actions/runs/46470506032). Concurrent SQL writer acceptance also passed in [46469914346](https://github.com/Joshuaogri/saltwater/actions/runs/46469914346).

Remaining: transaction-level end-to-end acceptance through actual database appointment creation and successor selection/interview/appointment, including mandatory-retirement handover, and the wider cross-blueprint completion matrix.


### Successor appointment and renewal lineage — 2026-11-30

The disposable positive-path acceptance now follows a rejected outgoing Chief term through cycle creation and interview assessment, creates the shortlisted successor's appointment and term, records an accepted renewal for that same incumbent, and creates the next appointment/term linked through renewal_of_term_id. This real-record database path passed in [BP05 workflow 46471230292](https://github.com/Joshuaogri/saltwater/actions/runs/46471230292). The full Python regression [46471230447](https://github.com/Joshuaogri/saltwater/actions/runs/46471230447) also passed, including player/NPC boundary routing integration and all targeted BP05 tests.

Remaining: one authenticated runtime-to-database end-to-end lifecycle test, including mandatory retirement through successor appointment, and the wider cross-blueprint acceptance matrix. BP05 remains PARTIAL.


### Mandatory-retirement runtime/database successor path — 2026-11-30

A new disposable end-to-end path extends the existing BP07 exact-boundary retirement fixture. After the incumbent Chief is retired and the canonical post is vacant at the exclusive boundary, the fixture records the BP05 terminal-term event, creates an eligible serving successor, opens the controlled selection cycle, and records fresh interview evidence. The authenticated runtime then reads the persisted frozen shortlist and appoints the successor through the production appointment service, checking the new term and canonical post occupancy. The workflow also isolates subsequent concurrency fixtures beyond the new term's end boundary. This closes the previously identified mandatory-retirement-to-successor runtime/database coverage only after the disposable workflow passes; no production Neon writes.
