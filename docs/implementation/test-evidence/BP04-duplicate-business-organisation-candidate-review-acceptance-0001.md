# BP04 duplicate business and organisation candidate review acceptance

**Date:** 2026-11-28  
**Criterion:** AC-G01  
**Status:** PASS  
**Branch:** `main`

## Scope

The duplicate-candidate detectors flag exact normalized-name matches and high-similarity name pairs for review. They do not merge records, alter source records, or suppress candidate identities.

## Implemented coverage

- Business registered/trading-name candidate detection.
- Organisation display/registered/trading-name candidate detection.
- Stable business and organisation identity validation.
- Exact normalized-name and configurable similarity matching.
- Candidate output includes the two stable IDs, matched name fields, match reason, similarity and explicit review requirement.
- Candidate output explicitly reports `auto_merge=false`, zero records merged, no automatic merge, and no source records changed.
- Invalid similarity thresholds are rejected.

## Validation evidence

- Organisation-focused audit tests: [GitHub Actions run 46177834734](https://github.com/Joshuaogri/saltwater/actions/runs/46177834734) — passed.
- Full Python regression suite, retry attempt 2: [GitHub Actions run 46177830734](https://github.com/Joshuaogri/saltwater/actions/runs/46177830734) — passed.
- Implementation: `runtime/bp04_business_registry_audit.py`.
- Tests: `tests/pkg001/test_bp04_business_registry_audit.py`.

## Acceptance boundary

AC-G01 is accepted for business and organisation duplicate-candidate review without unsafe automatic merges. Broader cross-register relationship and drift reconciliation remains tracked separately under AC-G02. This acceptance does not claim that every canonical namespace has been persistently reserved; that remains AC-A04.

No production Neon writes were made.
