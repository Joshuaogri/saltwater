# BP03 disposable 9,000-resident materialisation proof — 2026-12-15

**Blueprint:** BP03 — Population and Individual Simulation  
**Branch:** `main`  
**Workflow:** [BP03 isolated 9,000-resident materialisation, run 49616857229](https://github.com/Joshuaogri/saltwater/actions/runs/49616857229)  
**Commit tested:** `36cb469d5d461d0e87227fa6ae7717c0f798861b`  
**Job:** Disposable PostgreSQL BP03 proof — SUCCESS  
**Environment:** GitHub Actions disposable PostgreSQL 16 database named `saltwater_test`; no production database connection.

## Verified results

All substantive workflow steps passed, including the verified BP02 package download, package/manifest integrity checks, disposable BP02 geography import, BP04 property foundation/fixture, deterministic opening-world fixture, materialisation, idempotent replay and final SQL reconciliation.

| Reconciliation | Verified result |
|---|---:|
| Candidate person identity matches | 9,000 |
| Canonical name reservations active | 9,000 |
| Distinct people / residents | 9,000 |
| Current permanent residences | 9,000 |
| Distinct dwelling units | 9,000 |
| Usual-resident flags | 9,000 |
| Population counter, including 500 police | 9,500 |

The existing materialiser also reported `already_materialised_idempotently` on its second invocation, with the same 9,000 residents, residences and unique dwelling units; no duplicate growth occurred.

The tampered dwelling-allocation replay was correctly rejected and rolled back. The final PostgreSQL assertion reported:

`BP03 FULL RESIDENCE PASS: 9000 residents, current permanent residences, assignments, unique units and usual-resident states; population counter 9500`.

## Completion boundary

This is additional direct evidence for the existing BP03 completion record (51/51 original criteria PASS). It proves that the existing 9,000-resident materialiser can create and reconcile the opening resident/residence dataset in an isolated disposable PostgreSQL environment.

It does **not** authorise or claim production Neon population import, production migration, seed, upload or write. The temporary database was destroyed during workflow cleanup. No Vercel build, deployment or operation was performed.

The 51/51 criterion status remains unchanged; this run strengthens the separate materialisation evidence and does not create a new criterion denominator.
