# BP05 — Police Chief candidate data integration audit

**Date:** 2026-11-28  
**Branch:** `main`  
**Status:** Integration contract and source audit recorded; authoritative database adapter remains blocked by missing/undefined upstream contracts.

## Purpose

The BP05 selector in `runtime/police_chief_selection.py` is a deterministic decision function. This audit maps its required inputs against the existing BP06 and BP07 proposal schemas before any database integration is attempted.

## Verified source fields

### BP06 — personnel and service

Proposal `db/proposals/0024_bp06_personnel_service_records.sql` defines:

- `sw_police.personnel_service_engagement`: `personnel_id`, `personnel_category`, `service_state`, `is_primary`, `effective_from_tick`, and `effective_to_tick`.
- `sw_police.personnel_service_event`: append-only service lifecycle events with `effective_tick` and provenance.
- `sw_police.service_number_history`: service number and the tick at which it was issued, changed or retired.

The proposal therefore supplies authoritative personnel identity, sworn/civilian category, service state, service engagement start tick and service-number history. The reviewed schema does not itself expose a calculated service-year integer.

### BP07 — career and substantive rank

Proposal `db/proposals/0025_bp07_career_rank_and_post_history.sql` defines:

- `sw_police.career_rank_assignment`: `personnel_id`, `rank_code`, `assignment_type` (substantive or acting), and effective tick interval.
- `sw_police.career_current_rank`: current rank assignment view, including `rank_code` and `assignment_type`.

The Chief selector must use the current **substantive** rank, not an acting rank. A future query must explicitly constrain `assignment_type = 'substantive'`. The authoritative BP05 proposal `db/proposals/0023_bp05_police_architecture.sql` defines `sw_police.rank_definition.rank_order` as a unique integer from 1 through 9. This is the verified source for the selector's `rank_order`; no name/code inference is needed.

## Required selector inputs versus verified sources

| Selector input | Source audit result |
|---|---|
| Stable personnel ID | BP06 `personnel_id` |
| Service number | BP06 service-number history; current-number selection rule must be applied |
| Serving sworn-officer eligibility | BP06 personnel category and service state; final eligibility-state rule must be made explicit in the query |
| Service-year cohort (1–35) | Not directly supplied by the reviewed BP06/BP07 tables; BP07 must expose a tested service-year calculation |
| Current substantive rank | BP07 current-rank view, filtered to substantive assignment |
| Numeric rank order | BP05 `rank_definition.rank_order` is the unique 1–9 substantive-rank seniority ordering |
| Overall service-performance score | Not required by the approved selector; interview assessment average is the decision measure, with substantive rank and stable identity resolving ties |
| Six interview dimensions | Defined by BP05 policy, but no authoritative recorded interview-assessment table/source was identified in the reviewed proposals |
| Interview scores | Must be recorded for shortlisted NPC candidates; no interview-assessment persistence source was identified in the reviewed proposals |

## Canonical conflict found and corrected

The BP07 career blueprint previously contained a Police Chief retirement exception (up to ten years of Chief tenure) that contradicted the binding Saltwater rule recorded in BP05: every officer, including the Police Chief, retires on completing 35 years of police service with no exception. BP07 has now been corrected to remove that exception. The 35-year limit remains universal; succession planning must not delay retirement.


### Rank/position distinction — source semantics verified

The BP05 proposal explicitly inserts `CHIEF_OF_POLICE` into `sw_police.rank_definition` as rank order 9, the highest substantive rank. It separately defines the `Chief of Police` position and authorised post, whose eligible substantive-rank range is 1–9. This is not an inference from the shared title: both records are explicit and independently typed in the schema. The selection shortlist therefore uses the officer's current substantive rank assignment joined to `rank_definition.rank_order`; it does not infer rank from the occupied position, and it does not exclude rank 9. Appointment to the Chief position does not itself change substantive rank; service-wide command authority derives from the position. The first non-empty service-year cohort is shortlisted strictly by the three highest substantive rank orders; performance scores cannot displace a higher-ranked officer.

## Integration rules

1. Do not calculate service years from ticks until the simulation's tick-to-calendar/service-year contract and any authorised service-credit adjustments are confirmed. A tick is not a year by assumption.
2. Do not treat acting rank as substantive rank.
3. Do not use performance scores to determine shortlist membership; shortlist by the three highest substantive ranks. Do not invent interview scores, rank order or candidate identities.
4. Do not include civilian personnel or non-serving personnel in the sworn-officer candidate set.
5. Keep selection separate from appointment. The selector returns a decision; a later BP05/BP07 command must persist the appointment against the existing Chief of Police post and preserve effective-dated history.
6. The selection remains autonomous NPC activity; it must not introduce a player approval gate.

## Next implementation dependencies

- BP07: authoritative service-year calculation, including the exact 35-year retirement boundary and any service-credit adjustments.
- Rank definitions: expose/verify a stable numeric seniority ordering for substantive ranks.
- Interview system: identify or implement authoritative six-dimension interview assessments and their provenance.
- BP05/BP07: implement a read-only candidate snapshot query and a separately controlled Chief-post appointment command.
- Acceptance: disposable PostgreSQL integration tests proving cohort selection from real joined records, substantive-rank filtering, retirement boundary behaviour, missing-assessment fail-closed behaviour, and appointment history.

## Verification and database impact

This is a source-level audit of the named GitHub files. It is not a claim that the proposed migrations have been applied or that live personnel records exist. No production Neon query, migration, seed or write was performed. Neon upload/write volume for this step: **0 MB**.


## Gemini review routing

The repository's active-blueprint Gemini reviewer now includes a BP05-specific evidence pack covering the police architecture, Chief service rules, rank/post schema, BP06/BP07 service records, BP37 clock dependency, selector runtime, tests and CI. Push-triggered review scope is selected from changed BP05 files; changes to the BP05 reviewer evidence mapping also select BP05. The workflow is read-only and does not mutate Neon. A BP05 review is not considered complete until its workflow run succeeds and its report is available.


## BP07-backed cohort bridge update — 2026-11-29

Implemented `runtime/chief_selection_integration.py`. It consumes canonical personnel identity, service number and substantive rank order alongside a BP07 `ServiceYearReading`; computes the BP05 cohort from `completed_service_years + 1`; excludes known non-serving states and candidates already at the retirement boundary; and refuses to select if a potentially serving officer has unresolved service history. It delegates the exact first-nonempty-cohort, top-three substantive-rank shortlist and six-dimension interview winner logic to the existing BP05 selector.

The bridge does not yet fetch the candidate snapshot from PostgreSQL. Added `sw_police.chief_interview_assessment` in proposal `0052` and migration source `0058`: one append-only record per candidate per selection-cycle UUID, with exactly the six existing BP05 interview dimensions, numeric scores from 0–100, assessment tick, assessor reference and unique source reference. A database validator rejects missing/extra dimensions, non-numeric values and out-of-range scores; an immutable trigger protects the stored assessment. The BP05 disposable PostgreSQL workflow now applies the proposal and tests the metric validator and immutable trigger. Added `runtime/chief_selection_store.py`, `PostgresChiefSelectionStore`, and application wiring at `PostgresPlayerApplication.chief_selection`. The adapter reads only current substantive rank assignments, primary sworn engagements, the latest non-retired service number and assessments for the supplied selection-cycle UUID, all bounded by the committed world tick. It obtains BP07 service-year readings at that same tick and delegates to the existing BP05 bridge; shortlist order remains the three highest substantive ranks in the first available service-year cohort. Unit tests cover the adapter's tick parameters, cycle scope, missing shortlisted assessments and duplicate identities. The disposable BP05 PostgreSQL workflow passed, including the interview schema acceptance step, in [run 46264999154](https://github.com/Joshuaogri/saltwater/actions/runs/46264999154). The database-backed adapter's Python regression is running separately. Production Neon remains untouched and migration 0058 has not been deployed.


## BP05 authoritative Chief appointment writer — 2026-11-29

Added `runtime/chief_appointment.py` with `PostgresChiefAppointmentService`, wired into the trusted player application. It invokes the database-backed selector for a supplied selection-cycle UUID, rechecks the winner's BP07 service-year/retirement reading, locks and verifies the committed runtime tick, confirms the BP06 sworn-service state inside the transaction, checks the active career and substantive rank against the Chief position's rank range, and locks the single canonical Chief post (`SWPS-POS-CHIEF`, `SWPS-DIV-EXEC`, slot 1). It then writes the selection outcome to the existing simulation-event ledger and inserts the substantive `career_post_appointment`; the existing BP07 trigger records the career event and authorised-post occupancy. The operation is atomic and idempotent per selection-cycle UUID. It fails closed on stale ticks, changed service status, invalid rank, missing/duplicated post and occupied/frozen/abolished post. It does not overwrite an incumbent: an occupied post must first complete the existing BP05 organisational handover and BP07 sequential-vacancy path. Dedicated unit tests and a Python CI step passed in [run 46265632371](https://github.com/Joshuaogri/saltwater/actions/runs/46265632371). No production Neon write or migration deployment has occurred.


## BP07 retirement integration update — 2026-11-29

The BP07 mandatory-retirement service and coordinated BP06/BP07 writer have now been implemented in `runtime/bp07_retirement.py`, proposal `0053`, and migration source `0059`. The runtime adapter requires a resolved BP37/BP06 reading and executes only at the exact 35th-anniversary tick; the database writer verifies the committed tick and active temporal-configuration ID/version, transitions the BP06 engagement to retired, ends the BP07 career episode, records the simulation/career events, and vacates pre-scheduled post appointments. Chief appointments now schedule post expiry at the tick immediately before mandatory retirement. Python regression passed in [run 46266266260](https://github.com/Joshuaogri/saltwater/actions/runs/46266266260). The corrected BP05 disposable SQL workflow passed in [run 46266360258](https://github.com/Joshuaogri/saltwater/actions/runs/46266360258); a live positive-path retirement fixture and unresolved service-credit policies remain open. Production Neon remains untouched.


## BP07 automatic NPC retirement scheduling — 2026-11-29

Added BP37-backed persistent scheduling for mandatory retirement. Active primary sworn NPCs without an existing pending retirement schedule are discovered before each coordinated game-tick advance and assigned a one-shot schedule for their exact BP37-resolved 35-year anniversary. The handler rechecks BP06 history and BP37 configuration at the due tick, replaces stale calendar schedules, and refuses to retire unresolved histories. The coordinated application tick path dispatches due retirements before returning control and holds the clock on execution failure for same-tick retry. This uses existing BP37 schedule persistence and does not require a new migration. The game host must advance time through `PostgresPlayerApplication.advance_one_tick()` rather than calling the kernel directly. Tests and CI coverage passed in [Python regression run 46267541308](https://github.com/Joshuaogri/saltwater/actions/runs/46267541308).


### BP07 post-occupancy correction — 2026-11-29

 The retirement writer now uses the immutable BP07 `career_ended` event as the effective end boundary for every authorised-post appointment in the retiring career. This preserves the append-only `career_post_appointment` history while making the existing occupancy-at-tick function resolve those posts as vacant at the retirement tick; the transaction then records the post-vacancy events. Officers no longer need every existing post appointment to have been pre-populated with an end tick. The disposable SQL acceptance has been expanded to assert this contract.


**Verification:** Final verification: the Python regression passed in [run 46267858448](https://github.com/Joshuaogri/saltwater/actions/runs/46267858448), and the disposable PostgreSQL BP05/BP07 schema acceptance passed in [run 46267858475](https://github.com/Joshuaogri/saltwater/actions/runs/46267858475).
