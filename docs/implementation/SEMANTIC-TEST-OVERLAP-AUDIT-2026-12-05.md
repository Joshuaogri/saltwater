# Semantic Test Overlap Audit — 2026-12-05

Status: first semantic review completed; no acceptance tests retired and no test assertions changed.

## Scope reviewed

The following executable test modules were inspected on `main`:

- `tests/pkg001/test_bp06_personnel_reference.py`
- `tests/pkg001/test_bp07_service_year.py`
- `tests/pkg001/test_bp07_retirement.py`
- `tests/pkg001/test_bp07_retirement_scheduler.py`
- `tests/pkg001/test_bp08_roster_scheduler.py`
- `tests/pkg001/test_scheduling.py`
- `tests/pkg001/test_temporal.py`
- `tests/pkg001/test_authorization.py`
- `tests/pkg001/test_redaction.py`
- `tests/pkg001/test_event_engine.py`
- `tests/pkg001/test_recovery.py`

This is a semantic sample of the initial overlap candidates, not a complete audit of all 295 inventoried Python/SQL assets and not a count of unique acceptance criteria.

## Findings: keep distinct outcomes

### BP07 service-year projection vs mandatory retirement vs retirement scheduling

These layers are related but not duplicate acceptance coverage:

- `test_bp07_service_year.py` verifies calendar-based completed-service-year projection, exact-anniversary boundaries, unresolved calendar dates, and BP06 event provenance/history.
- `test_bp07_retirement.py` verifies the command boundary: no early retirement, no late/backdated retirement, fail-closed unresolved or suspended service, atomic writer invocation, and idempotent retrieval of an existing retirement.
- `test_bp07_retirement_scheduler.py` verifies workforce schedule registration, exact-tick handler coordination, succession-cycle effects, idempotent registration, registrar ordering, and same-tick retry when retirement fails.

Do not merge these into one opaque test or remove one layer. The projection, controlled write, and scheduler integration can fail independently.

### BP37 scheduler vs event engine vs BP08 roster scheduler

The modules share the runtime lifecycle concept, but exercise separate execution contracts:

- `test_scheduling.py`: schedule registration, due-tick timing, deterministic priority, recurring expiry, retry, and concurrent schedule claims.
- `test_event_engine.py`: event intake contracts, handler/schema ownership, idempotent event submission, causal prerequisites, receipts, permission quarantine, retry limits, stale claim tokens, and concurrent event claims.
- `test_bp08_roster_scheduler.py`: BP08-specific controlled NPC roster progression, authority/command-holder constraints, vacancy and eligibility safeguards, and use of the shared BP37 scheduler.

The paused/recovering lifecycle assertions overlap conceptually, but retaining a dispatcher-level guard in both the schedule and event paths is justified: either path could accidentally bypass the runtime gate independently. BP08 assertions are domain outcomes and must remain.

### Authorization, redaction, and personnel-reference verification

These are separate security boundaries:

- `test_authorization.py` tests session/principal/grant decisions, default deny, explicit deny, expiry/revocation, player-only hidden-truth access, and audit failure.
- `test_redaction.py` tests per-field disclosure, purpose, safe resource suffixes, defensive copying, omission of unknown fields, and audited denials.
- `test_bp06_personnel_reference.py` tests database-backed identity-to-active-sworn-personnel reference matching, invalid inputs before DB access, and fail-closed database errors.

Do not collapse them into one generic authorization test. A valid session is not proof that every field may be disclosed, and neither is proof that a personnel reference is valid.

### Recovery

`test_recovery.py` tests checkpoint provenance/isolation, committed-effect outcome references, reconciliation state validity, owner-authoritative database calls, quarantine resolution, and checkpoint identity. These are distinct recovery invariants; no safe duplicate was identified in this sample.

## Safe efficiency opportunities

1. Reuse a small, explicitly named test fixture/helper only where identical setup is repeated verbatim and the helper does not hide domain-specific state.
2. Keep assertion bodies and test identities local to their owning domain.
3. Do not introduce a broad shared fake cursor/connection abstraction across unrelated SQL contracts: query routing, result sequencing, and expected failure semantics differ between modules.
4. Keep fast-feedback tests database-free. Do not move PostgreSQL integration coverage into the fast lane merely to make the workflow appear comprehensive.
5. Any future retirement of a test must cite its replacement test(s) and map the old test's positive, negative, boundary, concurrency, replay, security, persistence, and cross-domain outcomes to passing replacements.

## First-pass decision

- Verified duplicate acceptance tests safe to delete: **none**.
- Assertions weakened or removed: **none**.
- Production Neon changes: **none**.
- Best next audit slice: inspect SQL acceptance scripts and their requirement/acceptance-ID mappings, where repeated setup scripts can be distinguished from genuinely repeated outcomes more reliably than by filename.

## Verification

The inventory commit `867ef000c0c209b6a57c9368a21584de25c6bb38` passed Saltwater fast-feedback workflow run `47571187132` (run #458). This verifies the fast workflow for that commit; it does not verify the entire SQL/integration acceptance suite.

## SQL acceptance review — second slice

Six SQL acceptance assets were inspected:

- `bp07_retirement_contract_acceptance.sql` (35 lines)
- `bp07_retirement_positive_path_acceptance.sql` (935 lines)
- `bp05_chief_selection_cycle_acceptance.sql` (53 lines)
- `bp05_command_succession_positive_path_acceptance.sql` (1,468 lines)
- `bp08_bp33_roster_availability_acceptance.sql` (32 lines)
- `bp08_bp33_roster_attendance_evidence_acceptance.sql` (40 lines)

### Findings

- BP07's short contract test inspects required writer, temporal registry, event type, exact-anniversary guard and post-occupancy closure. The 935-line positive-path test exercises synthetic end-to-end personnel, calendar, chief-term, NPC/player decision, rejection and replay paths. They are complementary contract-vs-behaviour coverage, not duplicates.
- BP05's short selection-cycle test inspects table/constraint/trigger/writer/privilege contracts. The 1,468-line command-succession test exercises multi-officer fixtures, appointment rejection, rank history, candidate ordering and cross-domain staffing/readiness. They are not substitutes for one another.
- The two BP08 reader tests share some guard assertions (reader presence, opening fixture does not invent assignments, negative tick rejection). Their distinguishing assertions are separate: availability-state integration versus attendance-evidence state, canonical employment/planned-shift join and effective-tick guard. Do not remove either test. A future small shared SQL assertion helper is only justified if the harness can execute it once while preserving independent diagnostics for both contracts.
- No acceptance ID or canonical requirement mapping was available in these six SQL files sufficient to prove any test could be retired.

### SQL-slice decision

- Verified duplicate SQL acceptance files safe to delete: **none**.
- Candidate for a later harness-level de-duplication: shared BP08 reader precondition/negative-tick assertions, but only after proving both domain-specific checks still execute independently.
- No SQL acceptance logic changed; no production database touched.
