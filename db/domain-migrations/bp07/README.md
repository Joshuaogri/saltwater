# BP07 Police Career Progression and Workforce Management

## Release 1 — career foundation

The first BP07 release is deliberately compatible with the installed BP05/BP06 production contracts. It creates:

- one career episode per BP06 personnel dossier;
- append-only career event history;
- append-only rank assignment history, constrained to BP05 rank definitions;
- append-only post appointment history, constrained to BP05 authorised posts;
- deterministic, idempotent opening-career materialisation.

Opening materialisation requires exactly 500 BP06 personnel and 500 active primary engagements. It creates 500 episodes and 500 opening events. The career track is derived only from BP06 category: sworn officer, reserve, or civilian. No rank or post is assigned, and no promotion, transfer, retirement, or succession decision is invented.

The opening event is BP07-owned audit history and intentionally does not insert into `sw_core.simulation_event`: current runtime bootstrap guards do not permit a BP07 event at tick zero. Runtime event integration must be supplied by the correct core/runtime owner.

## Workflow enablement boundary

Promotion and acting-rank decisions require BP30 authority and BP42 identity/session/permission interfaces. Unit transfer and post-vacating require BP08 unit interfaces. Retirement boundary calculations require BP37 temporal configuration and BP06 current-service projections. Command succession requires BP05 chief-term lifecycle records. Those interfaces are absent from the audited production baseline and are not replaced with placeholder grants or text-only authority strings.

This release supplies the career history foundation only. It must not be described as complete for the user's requested production workflows until those owner interfaces are integrated, validated, and enabled.

## Ownership and execution

- Schema: existing `sw_police`, owned by BP05's `sw_police_owner`.
- BP07 objects: `sw_police_career_owner`.
- BP07 ledger: `sw_police.bp07_schema_migration`.
- BP07 migrations are independent of BP06's ledger and do not replay historical global migrations.
- Read-only audit is the default. Production application must use an exact-target, checksum-verified, storage-capped guarded workflow.
