# BP07 operations extensions

This folder is a separate additive ledger because production already has the
four-version BP07 foundation ledger. It does not rewrite or renumber that
history.

## 0001 controlled voluntary retirement

`0001_bp07_controlled_voluntary_retirement.sql` installs
`sw_police.retire_personnel_authorized(uuid,uuid,text,text,text)`.

The command requires all of the following:

1. A running, player-present simulation. The BP06 service-transition writer
   enforces the runtime/bootstrap gate and serializes the service transition.
2. A verified active BP42 player session with exactly one allow grant for
   action `career.retire`, resource `personnel:<personnel UUID>`, purpose
   `career_retirement`, and role `career_retirement_authorizer`; any matching
   deny grant blocks the action.
3. A BP30 approved governance decision for action `career.retire`, the exact
   personnel scope, the session principal as approver/recipient, and the
   current world tick.
4. An open career episode and current primary service engagement.

The operation atomically retires the BP06 service engagement, closes current
BP07 rank/post assignments, closes the career episode, and appends one
`retirement_recorded` career event. A stable source reference provides
idempotency. Wrong-scope governance decisions roll back the attempted service
transition. Game command receives EXECUTE on the function only; it receives no
direct table-write privilege. Read-only and PUBLIC cannot execute it.

This is voluntary retirement only. It does not invent an age threshold,
calendar date, mandatory retirement rule, or eligibility policy. BP37's
calendar remains the owner of date-based rules.

## Cross-owner grants required

The BP07 career owner must have only these read/execute capabilities:

- BP42: USAGE on `sw_auth` and EXECUTE on
  `sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)`.
- BP30: USAGE on `sw_governance` and EXECUTE on
  `sw_governance.decision_authorises(text,text,text,text,text,bigint)`.

The migration runner refuses to apply unless both are present. They are
currently absent in production. The disposable workflow grants them only in
its isolated test database. BP30 and BP42 owners must add their own owner-scoped
grant migrations before production application.

## Not yet implemented / gated

- Promotion: requires BP31 eligibility findings, BP32 qualifications, and
  BP30/BP42 decision interfaces.
- Unit transfer: requires BP08 unit membership and roster lifecycle.
- Command succession: requires BP05 chief-term and selection lifecycle.
- Mandatory/date-based retirement: requires an approved policy and BP37
  active temporal configuration.

No production data is seeded by this migration. The operations ledger is
`sw_police.bp07_operations_schema_migration`; use
`scripts/migrate_bp07_operations.py`, read-only by default.
