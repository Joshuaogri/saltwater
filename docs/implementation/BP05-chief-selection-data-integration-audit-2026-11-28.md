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
| Overall service-performance score | No authoritative assessment source was identified in the reviewed BP06/BP07 proposals; it is only a tie-break after equal interview results |
| Six interview dimensions | Defined by BP05 policy, but no authoritative recorded interview-assessment table/source was identified in the reviewed proposals |
| Interview scores | Must be recorded for shortlisted NPC candidates; no interview-assessment persistence source was identified in the reviewed proposals |

## Canonical conflict found and corrected

The BP07 career blueprint previously contained a Police Chief retirement exception (up to ten years of Chief tenure) that contradicted the binding Saltwater rule recorded in BP05: every officer, including the Police Chief, retires on completing 35 years of police service with no exception. BP07 has now been corrected to remove that exception. The 35-year limit remains universal; succession planning must not delay retirement.


### Rank-order semantics requiring one final check

The BP05 proposal seeds nine rank rows and sets `CHIEF_OF_POLICE` to `rank_order = 9`. It also separately defines the `Chief of Police` organisational position/post. BP05's conceptual model says rank and position are distinct. The numeric ordering itself is now verified, but the shared Chief label creates a semantic question: whether `CHIEF_OF_POLICE` is intended as a substantive rank or whether the office should be represented only by the position appointment. The Chief post is now explicitly open to substantive ranks 1–9. Selection is a position appointment and does not automatically promote or otherwise alter the selected officer's substantive rank; the post itself supplies its defined service-wide command authority. The first non-empty service-year cohort is shortlisted strictly by the three highest substantive rank orders; performance scores cannot displace a higher-ranked officer. The candidate adapter must read the officer's actual substantive rank.

## Integration rules

1. Do not calculate service years from ticks until the simulation's tick-to-calendar/service-year contract and any authorised service-credit adjustments are confirmed. A tick is not a year by assumption.
2. Do not treat acting rank as substantive rank.
3. Do not use performance scores to determine shortlist membership; shortlist by the three highest substantive ranks. Do not invent performance scores, interview scores, rank order or candidate identities.
4. Do not include civilian personnel or non-serving personnel in the sworn-officer candidate set.
5. Keep selection separate from appointment. The selector returns a decision; a later BP05/BP07 command must persist the appointment against the existing Chief of Police post and preserve effective-dated history.
6. The selection remains autonomous NPC activity; it must not introduce a player approval gate.

## Next implementation dependencies

- BP07: authoritative service-year calculation, including the exact 35-year retirement boundary and any service-credit adjustments.
- Rank definitions: expose/verify a stable numeric seniority ordering for substantive ranks.
- Performance/interview system: identify or implement authoritative six-dimension interview assessments and their provenance. Overall service-performance data is needed only as an interview-tie-break source.
- BP05/BP07: implement a read-only candidate snapshot query and a separately controlled Chief-post appointment command.
- Acceptance: disposable PostgreSQL integration tests proving cohort selection from real joined records, substantive-rank filtering, retirement boundary behaviour, missing-assessment fail-closed behaviour, and appointment history.

## Verification and database impact

This is a source-level audit of the named GitHub files. It is not a claim that the proposed migrations have been applied or that live personnel records exist. No production Neon query, migration, seed or write was performed. Neon upload/write volume for this step: **0 MB**.
