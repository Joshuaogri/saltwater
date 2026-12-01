# BP06 specialist qualification eligibility contract

**Date:** 2026-12-01  
**Branch:** `main`  
**Status:** implementation contract; no qualification policy or production migration is claimed  
**Purpose:** close the consolidated BP06 ownership gap exposed by BP05 criterion AC-C06 without creating a separate legacy BP32 subsystem.

## 1. Ownership and boundary

The active BP01–BP15 scope assigns essential training, qualifications and personnel capability to **BP06 — Police Personnel and Careers**. BP07 owns unit/post deployment and consumes BP06 eligibility. BP05 owns the institutional position and authority architecture and consumes the result; it must not own or duplicate qualification awards.

Former BP32 requirements are merged into BP06. References to BP32 in legacy BP05 material are historical ownership labels and must be interpreted through the consolidated ownership map.

## 2. Required behaviour

A substantive appointment to a position that declares one or more mandatory specialist qualifications must be rejected unless the person has valid, authoritative qualification evidence at the appointment's effective simulation tick.

The check must be temporal and fail closed:

- qualification requirement is attached to the position/role, not inferred from its title;
- qualification award is linked to the canonical BP06 personnel identity;
- award status, effective start and end, and any scope/discipline limitation are evaluated at the requested effective tick;
- expired, suspended, revoked, not-yet-effective, mismatched-scope or otherwise invalid awards do not satisfy a requirement;
- all mandatory requirements must be met; optional qualifications do not block appointment;
- an exception can satisfy a requirement only if an explicit, valid, authorised exception record exists for that person, requirement and effective interval;
- no implicit grandfathering, acting-rank substitution, narrative assertion or automatic qualification is permitted.

The policy owner must define the actual qualification catalogue, equivalencies, validity periods, renewal rules, suspension/revocation semantics and exception authorities. This contract deliberately does not invent those policy values.

## 3. Minimal owner interface

BP06 must expose a stable, read-only eligibility interface that accepts:

- canonical personnel identifier;
- position identifier (or its resolved required-qualification set);
- effective simulation tick.

It returns a deterministic decision with:

- eligible / ineligible;
- each required qualification code;
- evidence record reference for each satisfied requirement;
- missing, invalid or out-of-period requirements;
- any exception reference relied upon;
- evaluation tick and policy/catalogue version.

The interface must not disclose unrelated personnel information. BP07 appointment writers call this interface before committing a substantive appointment. BP05 acceptance consumes the same result through the BP07 appointment path; it must not implement a second qualification evaluator.

## 4. Persistence and integrity requirements

When implemented, qualification awards and exceptions must be attributable, effective-dated and auditable. Corrections, suspension, revocation and reversal must preserve prior decisions rather than silently rewriting history. Writes must be transactional and idempotent where commands can be retried. Read interfaces must use fixed search paths, least-privilege grants and a deterministic effective-tick resolver.

Do not add production Neon tables or write production data as part of this contract. Build and validate against disposable PostgreSQL first.

## 5. Required acceptance scenario

One disposable PostgreSQL acceptance scenario must demonstrate:

1. A position with a mandatory specialist qualification accepts an officer whose award is valid at the appointment tick.
2. The same position rejects an officer with no award.
3. It rejects an award that starts after the appointment tick, has expired before that tick, is suspended/revoked at that tick, or has incompatible scope.
4. A valid, explicitly authorised exception is accepted only within its own effective interval and scope; an expired or unrelated exception is rejected.
5. The appointment rejection leaves no appointment event, appointment row or BP08 unit-membership side effect.
6. A subsequent award/renewal/exception change affects eligibility only at its effective tick; historical queries remain unchanged.
7. The BP07 appointment writer invokes the BP06 owner interface, and the BP05 criterion fixture verifies both eligible and ineligible paths.
8. Exact retries are idempotent; conflicting provenance and concurrent duplicate awards/appointments are rejected or resolved deterministically.

The test must run in the existing disposable PostgreSQL workflow and record its source commit and successful workflow run. A green unrelated BP05 run is not evidence for qualification enforcement.

## 6. Completion gate

AC-C06 may be marked Verified only after the BP06 owner model, BP07 appointment integration and negative/positive effective-time acceptance all pass. Until then it remains Partial: rank-range eligibility is verified, specialist qualification enforcement is outstanding.

**Production Neon:** unchanged. No production migration or import is authorised by this document.
