# BP03 lightweight source acceptance — passed

**Date:** 2026-11-28  
**Blueprint:** BP03 — Population and Individual Simulation  
**Workflow:** [BP03 Lightweight Source Acceptance](https://github.com/Joshuaogri/saltwater/actions/runs/46172452301)  
**Result:** PASS  
**Branch:** `main`  
**Source commit:** `8bdaa56ee2529c2c07a7fcbb62d8ed6d47df6978`  
**Runtime:** GitHub Actions, CPython 3.12

## Fast acceptance results

All **23 tests passed** across four existing test suites:

| Test suite | Tests | Result |
|---|---:|---|
| Opening police-person candidate seed | 5 | PASS |
| Opening civilian resident candidate seed | 5 | PASS |
| Resident-to-dwelling allocation | 7 | PASS |
| SW-DB-001 opening-world source contract | 6 | PASS |
| **Total** | **23** | **PASS** |

The checks establish:

- Exactly 500 police-subset candidate identities and 9,000 civilian resident candidate identities.
- Stable candidate/source references, unique normalised names, and no resident/police name overlap.
- Deterministic seed generation and valid manifest checksums.
- Opening arithmetic of 9,000 residents + 500 police people = 9,500 distinct people, against the shared 10,000-person cap, leaving 500 unused places.
- A deterministic one-to-one plan assigning 9,000 resident candidates to 9,000 unique active dwelling units, from 55,558 eligible dwellings.
- BP02/BP04 address provenance and source-dataset hash reconciliation.
- No fabricated demographics or residence facts, and no canonical people, residences, households or production records created by the candidate/allocation source tests.

## Existing integrated evidence retained

This lightweight source pass complements, rather than replaces, the existing disposable PostgreSQL evidence:

- [Integrated opening-world acceptance](https://github.com/Joshuaogri/saltwater/actions/runs/46041993980): 9,500 canonical people at opening, 9,000 usual residents and 500 police-subset people; 10,000-person boundary and related world checks passed.
- [10,000-person concurrency acceptance](https://github.com/Joshuaogri/saltwater/actions/runs/46042030165): competing admissions at the final slot produced exactly one success and one rejection.
- [Opening identity registry acceptance](https://github.com/Joshuaogri/saltwater/actions/runs/46076437297): 9,000 civilian and 500 police candidate names passed SW-UNS reservation checks.
- Focused BP03 individual-simulation, residence and household acceptance is recorded in the BP03 division specification.

## Completion boundary

BP03 design and source acceptance are **COMPLETE**. The 9,000-row candidate-to-dwelling plan is accepted as the opening residence plan. A full relational materialisation, replay/tamper exercise and production Neon seed are separate operational activities; they are not prerequisites for BP03 design/source completion. No production Neon write was performed or authorised.
