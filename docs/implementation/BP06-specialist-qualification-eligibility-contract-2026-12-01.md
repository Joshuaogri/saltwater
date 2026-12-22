# BP06 qualification-reference and role-eligibility interface

**Date:** 2026-12-01  
**Branch:** `main`  
**Status:** implemented and passed for the consolidated BP06 minimum gameplay scope  
**Purpose:** document the BP06/BP32 ownership boundary and the tested role-eligibility integration.

## 1. Ownership

BP06 owns personnel-facing qualification references and role-eligibility consumption. **BP32 remains authoritative for qualification standards, training, assessment and the verified outcome.** BP06 does not award qualifications, define an academy, operate courses or replace the training authority.

The consolidated BP01–BP15 scope retains only the minimum qualification-reference and eligibility behaviour needed for gameplay. Former BP32 remains a source/owner interface for verified outcomes, not a separate new division or a reason to expand BP06 into a training-management system.

## 2. Implemented minimum behaviour

Proposal `0098_bp06_qualification_reference_and_role_gate.sql` provides:

- append-only personnel qualification references with issuer, version, verification status and validity interval;
- a current qualification projection;
- effective-dated position qualification requirements;
- an Investigator position requirement for `SWPS-QUAL-INVESTIGATIVE-PRACTICE`;
- a controlled BP07 NPC appointment gate that rejects missing or unverified qualification references and also rejects suspended, revoked or expired references.

BP06 stores the reference and consumes the BP32-sourced verification outcome. It does not independently assess whether a person has completed training.

## 3. Tested acceptance

`tests/pkg001/bp06_qualification_eligibility_acceptance.sql` verifies:

1. An officer on leave cannot be appointed to an operational post.
2. An active officer with no required Investigator qualification is rejected.
3. An unverified BP32-sourced reference remains insufficient.
4. A verified BP32 outcome reference permits the Investigator appointment.
5. Exact replay returns the same qualification-reference record without duplication.

BP06-AT-02 passed in PKG-001 run [46638678346](https://github.com/Joshuaogri/saltwater/actions/runs/46638678346), step 12. BP06-AT-01 and BP06-AT-03 passed in the same run at steps 11 and 13. BP06 is therefore VERIFIED against all three consolidated minimum gameplay acceptance tests.

## 4. Explicit non-claims and boundaries

- This is not a qualification-award authority, academy, course-management or assessment subsystem.
- The tested minimum does not claim comprehensive equivalency, renewal, exception, appeal or full historical qualification-policy coverage.
- Do not invent qualification rules or additional records to satisfy unapproved legacy scope.
- BP07 remains the appointment writer and calls the BP06 eligibility boundary; BP05 remains the structural position/authority owner.
- All acceptance is disposable PostgreSQL. Production Neon remains unchanged.

This document supersedes the earlier draft of this contract, which incorrectly reassigned BP32's authoritative training/qualification ownership to BP06 and specified unapproved expansion beyond the consolidated minimum.
