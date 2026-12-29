# BP03 current gameplay-readiness and repository closeout — 2026-12-29

**Repository:** `Joshuaogri/saltwater`  
**Branch:** `main`  
**Inspected commit:** `41bb1d92ff6df119dcd0f91f42e71e7b337d0f81`  
**Production target:** Neon `misty-breeze-20463094 / br-still-cloud-bdvaw8u4 / neondb`  
**Scope:** Repository, current migration lineage, two legacy BP03 workflows, owner interfaces and read-only production schema/count verification.  
**Writes:** No Neon writes, seeds, imports, Vercel operations or Render operations were performed.

## 1. Executive result

**BP03 opening identity, population accounting and residence data are installed and reconciled. BP03 is not fully gameplay-ready.**

The 9,500 canonical people and 9,000 resident dwelling assignments are present in production. The live BP03 schema does not contain household membership, person routine, or person movement tables. The repository still contains historical acceptance SQL and workflow definitions that reference a deleted `db/proposals/` migration tree. Those workflows were retired rather than silently redirected to unrelated current migrations.

This report separates four claims:
- **Production data:** directly verified by read-only Neon queries.
- **Repository implementation:** verified from current `main` files.
- **Disposable acceptance:** accepted only for the exact tests and runs described.
- **Live gameplay:** not claimed unless a running runtime integration was demonstrated.

## 2. Production state — read-only verification

| Check | Result |
|---|---:|
| Canonical person records | 9,500 |
| Usual residents | 9,000 |
| Active police-service people | 500 |
| Current residence rows | 9,000 |
| Distinct people with current residence | 9,000 |
| Distinct BP04 dwelling-unit references | 9,000 |
| Missing dwelling-unit references | 0 |
| Population counter | 9,500 |
| Global migration ledger maximum | 29 |
| BP03 domain migration ledger maximum | 5 |
| Runtime state | 0 (stopped) |
| Player present | false |
| Stored world tick | 0 |
| Bootstrap open | false |

The residence view contains complete BP02/BP04 source references, allocation manifest and property-world fingerprints. The production population counter has the nonnegative-only constraint; the former 10,000 ceiling constraint is absent.

The stored Neon tick is a database state value. It is not evidence that a separate live application clock is running or synchronized.

## 3. BP03 component assessment

| Component | Repository | Production | Gameplay conclusion |
|---|---|---|---|
| Canonical person identity | Implemented | 9,500 rows | Ready as identity foundation |
| Population qualifications/counter | Implemented | 9,500 reconciled | Ready as accounting foundation |
| Civilian opening cohort | Importer and source present | 9,000 residents | Materialised |
| Police identity cohort | Owner-specific seed/workflows | 500 active-service identities | Population link present; personnel/career/unit owners remain separate |
| Name reservations | Importer integrates SW-UNS | 9,000 opening reservations previously verified | Opening identity provenance present |
| BP02/BP04 residence linkage | Current migration and importer | 9,000 unique dwelling references | Ready as residence data |
| Household membership | Historical proposal/test references only; proposal SQL absent from current tree | No household tables | Not ready |
| Person routines | Historical proposal/test references only; proposal SQL absent from current tree | No routine tables | Not ready |
| Person movement events | Historical proposal/test references only; proposal SQL absent from current tree | No movement tables | Not ready |
| Individual detail promotion | BP03 domain migration 0002 | Investigative-detail promotion schema | Not a civilian life-profile or NPC activity system |
| Person knowledge | BP03 domain migration 0005 | Knowledge item/summary objects present | Data boundary exists; not a complete reasoning engine |
| NPC Director population reader | Runtime provider present | Not independently exercised against a running game in this audit | Interface present; end-to-end gameplay unverified |

### Important scope correction

The `person_detail_status` view describes investigative-detail promotion. BASIC status does not mean 9,500 civilian profiles are missing, and mass-promoting everyone would be the wrong fix.

BP33 owns civilian employment, employment evidence, contracts and weekly shift registers. BP03 must reference those records through canonical `person_id`; it must not create a duplicate HR or attendance system.

## 4. Cross-blueprint interface review

| Owner | Verified interface | Boundary / remaining proof |
|---|---|---|
| BP02 geography | BP03 residence migration references `sw_geo.bp02_address` and parcel; importer checks accepted address/parcel crosswalk and source fingerprints | 9,000 production residence links reconcile. Do not duplicate geography or infer entrances/traffic. |
| BP04 property | Residence rows carry unit, property, building, premises, address, source parcel and property-world hash references | 9,000 unique dwelling units verified. Household membership is not inferred from shared address. |
| BP33 employment | Production `sw_hr` contains employment, employment events, weekly shifts, attendance and policy records | NPC population reader reads active employment/role titles. BP03 does not own job contracts, attendance or rosters. |
| BP35 event foundation | Current migration 0008 supplies shared runtime/event foundation; BP03 person/residence migrations reference shared event records | BP03 must not own a second event queue or event history. |
| BP37 time/runtime | Runtime tick/state is a shared runtime authority; BP37 owns temporal configuration and tick/date policy | BP03 residence and lifecycle writers must read canonical tick; they must not advance it. This audit did not prove a running live clock. |
| NPC Director | `runtime/postgres_npc_action_population.py` reads canonical `sw_people.person` and `population_state`, active police identity and BP33 employment; excludes player-bound identity | Population discovery adapter exists. A complete live cycle from Director scheduling through handler, domain commit, replay and pause/resume was not demonstrated here. |

The approved shared-director architecture is documented in `docs/blueprint/decisions/SW-CANON-004-simulation-director.md`. It explicitly says the architecture decision is not proof that every Director integration is implemented.

## 5. Legacy workflow disposition

Two workflow files were not valid current-main acceptance workflows:

- `.github/workflows/bp03-individual-simulation-acceptance.yml`
- `.github/workflows/bp03-household-address-acceptance.yml`

They referenced `db/migrations/0001_foundation.sql` and multiple `db/proposals/*.sql` paths that do not exist in the current repository. Their old SQL tests also describe an earlier schema/proposal lineage. Simply replacing the missing bootstrap path would still leave further missing proposal dependencies.

**Disposition:** retire both as executable acceptance workflows. They are retained as manually dispatchable retirement notices and no longer run on pushes. Their historical test/evidence files remain for provenance but must not be represented as current-main acceptance.

A replacement current-lineage test suite must be built from the actual migrations under `db/migrations/` and `db/domain-migrations/`, with disposable PostgreSQL only. It must not revive missing proposal SQL or copy old cap assumptions.

## 6. Documentation reconciliation

The older `BP03-criterion-to-test-evidence-reconciliation-2026-12-07.md` records 51/51 criteria under an earlier evidence boundary and contains superseded population-cap history. It is historical criterion evidence, not a current gameplay-readiness certificate.

The current blueprint status now points to this report. The 51/51 result remains a statement about the bounded criteria evidenced in that historical reconciliation; it does not establish household/routine/movement installation or live NPC gameplay.

## 7. Readiness decision

| Readiness layer | Decision |
|---|---|
| Canonical population identity and accounting | **READY** |
| Opening resident and dwelling materialisation | **READY — production data verified** |
| BP02/BP04 residence source linkage | **READY** |
| BP33 employment ownership boundary | **INTERFACE PRESENT** |
| BP35/BP37 shared runtime/event boundaries | **FOUNDATIONS PRESENT** |
| Household gameplay | **NOT READY** |
| Civilian routine gameplay | **NOT READY** |
| Civilian movement gameplay | **NOT READY** |
| NPC Director end-to-end civilian gameplay | **NOT PROVEN** |
| Overall BP03 gameplay readiness | **NOT READY — partial foundation only** |

## 8. Required next implementation sequence

1. Create a current-lineage BP03 disposable acceptance workflow that applies the real migration chain and tests production-shaped population/residence contracts.
2. Decide explicitly whether household membership, routines and movement are still BP03 deliverables in the current approved scope; if yes, implement them as BP03-owned domain migrations with owner-boundary tests. Do not infer household membership from addresses.
3. Add an NPC Director end-to-end acceptance using the existing Director and BP35/BP37 mechanisms: population discovery, eligibility, one BP03/BP33-owned handler outcome, idempotent replay, and pause/resume.
4. Reconcile all evidence and only then issue a gameplay-ready declaration.

**No production migration, data change, tick change or import is authorised by this report.**
