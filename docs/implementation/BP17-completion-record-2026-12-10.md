# BP17 completion record — 2026-12-10

**Final disposition: COMPLETE — VERIFIED FOR THE COMPACT PLAYABLE SCOPE (refreshed 2026-12-26).**

BP17 — Victims and Witnesses is closed against its existing 12-criterion acceptance catalogue. All 12 criteria are recorded PASS in the [BP17 criterion evidence register](BP17-criterion-evidence-register-2026-12-10.md).

## Completion evidence

- Existing BP17 participant-role implementation retained and completed only within its existing catalogue; no new gameplay division or expanded criteria were added.
- Focused BP17 tests passed in fast-feedback run [48515224439](https://github.com/Joshuaogri/saltwater/actions/runs/48515224439).
- The BP16 specialist-bridge regression group passed, including BP17 role, needs, contact, safeguarding, referral and confidentiality progression.
- Disposable PostgreSQL run [48515892427](https://github.com/Joshuaogri/saltwater/actions/runs/48515892427) passed. Its **Verify BP16 end-to-end case-linked PostgreSQL persistence** step ran `tests.pkg001.test_bp16_postgres_integration`, including the BP17 typed owner-record save, restore, exact source-version and BP42 confidentiality checks.
- The existing BP02 geography package was restored; its rebuild step was skipped.
- BP17-AT-01 through BP17-AT-12 are recorded PASS in the evidence register.
- Role records now preserve explicit effective tick periods across activation, ending and reopening; initial and additional role records preserve the exact supplied source version.
- The BP16 specialist bridge forwards exact BP17 source versions for initial registration, additional roles and safeguarding concerns.
- Fresh disposable PostgreSQL run [52006732976](https://github.com/Joshuaogri/saltwater/actions/runs/52006732976) passed the BP17 typed owner persistence and workflow progression test, including idempotent replay and confidentiality-gated restore.
- Fast-feedback BP17 role/contact/needs/safeguarding/referral/confidentiality tests passed in run [52006571160](https://github.com/Joshuaogri/saltwater/actions/runs/52006571160).

## Ownership boundaries

BP03 retains canonical person identity, reconciliation and population count. BP04 retains provider/service records. BP15 retains case identity and lifecycle. BP16 retains investigation workflow. BP30 retains authority. BP38/BP39 retain canonical record persistence and recovery. BP40/BP41/BP42 retain shared interface, notification and permission enforcement. BP17 uses these existing owner references and gates; it does not recreate their systems.

## Change boundary

- Branch: `main`.
- Formal catalogue: 12 criteria; the old 125 VIC-AT rows remain traceability material, not additional release gates.
- No new features, acceptance criteria, services or approval layers.
- BP17 is installed in production Neon through BP16 migration 0002, which owns the shared typed BP17–BP27 specialist-owner snapshot tables. Read-only verification on 2026-12-26 confirmed both tables, the owner-scoped save function and its least-privilege grants; no separate BP17 migration is required.
- Production Neon remains untouched by this BP17 completion work: no participant records, test rows, migrations, seeds or imports were written.

**BP17 is logged COMPLETE. The next division in sequence is BP19.**
