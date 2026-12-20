# BP03 production Neon materialisation — 2026-12-20

**Blueprint:** BP03 — Population and Individual Simulation  
**Environment:** Production Neon; read-only verification after guarded import  
**Project:** `misty-breeze-20463094`  
**Branch:** `br-still-cloud-bdvaw8u4` (`production`)  
**Database:** `neondb`  
**Import workflow:** [BP03 guarded production civilian import, run 50636916991](https://github.com/Joshuaogri/saltwater/actions/runs/50636916991)  
**Job:** 156248119171 — SUCCESS  
**Commit:** `1620ff006d90065cdcb7ceffadfeea867c0a4a3c`

## Authorised scope

Exactly 9,000 civilian canonical identities, their population-state rows, active canonical PERSON name reservations, and current permanent BP04 dwelling assignments. The 500-person police cohort was explicitly excluded from this production import.

The workflow passed the read-only preflight, reviewed plan/database baseline guards, atomic import, result recording and evidence upload. The preflight cross-checked 9,000 source candidates and 9,000 BP04 allocation rows against approved BP02 geography. The expected allocation manifest was:

`22fe2c5a90d87f831ce75f04ac196c6c5fdb03e475c9da12fa86a526cd7506f1`

## Independent production database verification

The following counts were queried directly from the target production Neon database after the workflow completed:

| Check | Result |
|---|---:|
| Canonical person rows | 9,000 |
| Distinct canonical person IDs | 9,000 |
| Population-state rows | 9,000 |
| Usual residents | 9,000 |
| Active police-service identities | 0 |
| Residence records | 9,000 |
| Distinct people represented in residence records | 9,000 |
| Distinct BP04 dwelling-unit source IDs | 9,000 |
| Residence records effective at tick 0 | 9,000 |
| Active PERSON name reservations | 9,000 |
| People with no residence record | 0 |
| Duplicate person-residence groups | 0 |
| Duplicate BP04 dwelling-unit groups | 0 |
| Missing BP04 dwelling-unit source IDs | 0 |
| Missing BP02 parcel source IDs | 0 |

All population-state rows have `effective_tick=0`, living/included state, `usual_resident=true`, `physically_present=false` and `active_police_service=false`. The 9,000 residence records use one approved BP03 allocation manifest and one BP04 property-world fingerprint:

- Allocation manifest SHA-256: `22fe2c5a90d87f831ce75f04ac196c6c5fdb03e475c9da12fa86a526cd7506f1`
- BP04 property-world SHA-256: `426e62cbf112f2d5db8b7e3d67d4faf3e85a61e6d8695dc9a83484aa184c1d49`

Production migration ledger reports versions 1 through 11 applied.

## Completion boundary and remaining opening-world work

**Verified complete:** the authorised 9,000-civilian production materialisation and BP04 residence assignment.

**Not claimed:** full 9,500 opening population. The separate 500 police identities remain unimported. The production population currently reconciles to 9,000; the remaining 500-person opening-world cohort must be handled only through its own approved owner workflow and explicit authorisation. No police identities were included in this import.

This evidence does not change BP03's original criterion denominator: 51/51 criteria remain PASS. It adds a production deployment/materialisation evidence boundary distinct from the original criterion acceptance and the 2026-12-15 disposable PostgreSQL proof.
