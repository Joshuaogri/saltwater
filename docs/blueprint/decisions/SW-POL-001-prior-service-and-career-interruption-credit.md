# SW-POL-001 — Prior Police Service and Career-Interruption Credit

**Project:** Saltwater  
**Owner:** BP-07 Career System  
**Related owners:** BP-06 Personnel, BP-30 Governance, BP-37 Simulation Time, BP-38/BP-39 Records and Persistence, BP-44 Change Control  
**Status:** APPROVED POLICY BASELINE — user-confirmed 2026-12-08  
**Effective use:** Disposable QA and future in-world adjudications; no production Neon change.

## Decision

Prior police service is creditable only when independently verified and formally approved by a competent authority. Unverified service and career-break/interruption intervals receive no automatic credit.

## Rules

1. **Proof before credit.** The source must be an authoritative personnel/service record from the former employing authority. It must identify the person, sworn-police status, employer, exact start/end interval and any full-time-equivalent basis needed by the governing calculation.
2. **Independent verification.** The verifier must be separate from the applicant/NPC and from the person who supplied the evidence. A competent adjudicator must separately approve the credit under an identified policy version.
3. **No evidence, no credit.** Incomplete, disputed, conflicting or unverified periods remain unresolved and contribute zero until adjudicated. NPC claims, prior rank, service number or narrative are not sufficient proof.
4. **Breaks are not service.** Career gaps and break intervals receive zero automatic credit. Periods before and after a break may be considered separately; the break itself is excluded. Leave, suspension, secondment or other interruption may receive a different treatment only under a separately approved, explicit rule for that interval.
5. **No double counting.** A service tick/day may be credited once only. Overlapping service periods and duplicate submissions must be rejected or held for reconciliation.
6. **Immutable decisions.** Credits, exclusions, unresolved outcomes and reversals use the existing append-only service-credit decision ledger. Corrections append a linked reversal/replacement with provenance; they never rewrite history.
7. **Retirement integrity.** The 35-year mandatory retirement threshold is unchanged. If an unresolved/conflicting decision could affect the boundary, the service-year projection must hold rather than infer a result.
8. **NPC administration.** The NPC Director may assemble records and route cases, but cannot self-verify or self-authorise a credit. All institutional actors remain NPCs; the user remains the sole player.

## Existing implementation reused

- db/proposals/0054_bp07_service_credit_decision_ledger.sql supplies append-only credit/exclude/unresolved/reversal records, provenance fields, idempotency and conflict detection.
- tests/pkg001/bp06_service_career_continuity_acceptance.sql already proves a re-entry episode receives no automatic prior-service credit and does not inherit rank or post.
- runtime/bp07_service_year.py and tests/pkg001/test_bp07_service_year.py provide the existing calculation path and regression surface.

## Acceptance boundary

The policy decision is approved. The database ledger and re-entry no-auto-credit boundary exist. This record does not claim that independent verifier identity and BP30 delegation are enforced by the current service-credit writer, or that every credit/conflict/overlap path has a dedicated end-to-end acceptance test. Those remain implementation/QA gates before BP07 can be declared fully release-ready.

## Production boundary

No production Neon migration, import, upload or write is authorised or performed by this decision.
