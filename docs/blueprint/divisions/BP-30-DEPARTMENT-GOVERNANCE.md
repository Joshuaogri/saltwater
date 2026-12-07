# BP-30 — Department Governance

**Project:** Saltwater — fictional, text-first police simulation  
**Implementation:** COMPACT_EXECUTABLE_BASELINE  
**Automated verification:** PENDING

## Simple operating model

BP30 records institutional decisions that grant, approve, suspend or revoke governance direction. It does not run a second government simulator. The player is the only human player; the NPC Director controls all NPC officeholders and institutional actors.

## Ownership

- BP01 owns sovereign canon.
- BP04 owns canonical organisations and premises.
- BP05–BP08 own police organisation, personnel, appointments and staffing.
- BP12 owns operational incident command.
- BP31 owns complaints, misconduct investigations and discipline.
- BP34 owns financial transactions.
- BP37 owns simulation time.
- BP38/BP39 own future durable records and persistence.
- BP42 enforces access permissions.

## Compact workflow

1. Record a decision with a type, scope, authority reference, status and effective in-game tick.
2. Supported initial outcomes: APPROVED, APPROVED_WITH_CONDITIONS, REFUSED or DEFERRED.
3. An authorised later action may suspend, reactivate or revoke an eligible decision.
4. Operational divisions consume the decision reference and perform their own work.

## Rules

- A governance approval is not proof that an operational task was completed.
- BP30 never edits personnel, incidents, cases, discipline or financial ledgers.
- Refused, deferred, suspended and revoked decisions are not active.
- Revoked decisions cannot be reactivated.
- All actions preserve event history, NPC/player attribution and monotonic simulation ticks.
- No hidden-truth access, off-screen progression, real-world identity checks or media.
- Existing BP30 authority-grant and institutional-agreement database proposals remain reference designs only; this work performs no migration or Neon write.
- No Neon writes or database persistence in this compact runtime baseline.
